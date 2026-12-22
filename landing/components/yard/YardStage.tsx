"use client";

import { useEffect, useRef, useState, type ReactNode } from "react";
import { chapters, subscribe, toggleService, updateYard, yard, type Room } from "@/lib/yard";
import { clamp01, ramp } from "@/lib/story";
import { useMediaQuery } from "@/lib/useMediaQuery";
import type { YardWorld } from "./world";

/** Asked before three.js loads, which would download for nothing and log errors where WebGL is off. */
function canDraw() {
  const context = document.createElement("canvas").getContext("webgl2");
  context?.getExtension("WEBGL_lose_context")?.loseContext();
  return context !== null;
}

/** Turns the scroll position into the chapter in view and how far each one has been read. */
function readScroll(sections: HTMLElement[]) {
  const height = window.innerHeight;
  let position = 0;
  const progress = { ...yard.progress };
  const rooms = { ...yard.rooms };
  sections.forEach((section, index) => {
    const { top, height: length } = section.getBoundingClientRect();
    progress[chapters[index]] = clamp01(-top / Math.max(1, length - height));
    const room = section.querySelector("[data-room]")?.getBoundingClientRect();
    if (room) {
      // Chapters stick to the screen. Only a first screen taller than the window moves with the page.
      const scrolled = index > 0 ? 0 : Math.min(Math.max(0, -top), Math.max(0, length - height));
      const origin = index > 0 ? (section.firstElementChild?.getBoundingClientRect().top ?? 0) : top;
      rooms[chapters[index]] = { x: room.left, y: room.top - origin - scrolled, width: room.width, height: room.height } satisfies Room;
    }
    if (index > 0) position += ramp(-top / height, -0.8, -0.08);
  });
  updateYard({ position, progress, rooms });
}

/**
 * The first chapters of the page, with one 3D scene behind them. Without WebGL, with Reduce Motion on,
 * or if the scene fails, every chapter shows a still picture of it.
 */
export function YardStage({ children }: { children: ReactNode }) {
  const root = useRef<HTMLDivElement>(null);
  const canvas = useRef<HTMLCanvasElement>(null);
  const [state, setState] = useState<"still" | "live">("still");
  const reduce = useMediaQuery("(prefers-reduced-motion: reduce)");

  useEffect(() => {
    const stage = root.current;
    const surface = canvas.current;
    if (!stage || !surface) return;
    const sections = chapters.map((chapter) => stage.querySelector<HTMLElement>(`[data-chapter="${chapter}"]`)).filter((section) => section !== null);

    let world: YardWorld | null = null;
    let gone = false;
    let queued = 0;
    const read = () => {
      queued = 0;
      readScroll(sections);
    };
    const onScroll = () => {
      queued ||= requestAnimationFrame(read);
    };
    read();
    window.addEventListener("scroll", onScroll, { passive: true });
    window.addEventListener("resize", onScroll);
    const stop = () => {
      window.removeEventListener("scroll", onScroll);
      window.removeEventListener("resize", onScroll);
      cancelAnimationFrame(queued);
    };
    if (reduce || !canDraw()) return stop;

    const cleanups: (() => void)[] = [stop];
    const start = async () => {
      const styles = getComputedStyle(document.documentElement);
      const display = styles.getPropertyValue("--font-archivo").trim();
      const mono = styles.getPropertyValue("--font-jetbrains").trim();
      const [{ YardWorld: World }] = await Promise.all([
        import("./world"),
        document.fonts.load(`800 40px ${display}`),
        document.fonts.load(`500 20px ${mono}`),
      ]);
      if (gone) return;
      world = new World({ canvas: surface, display, mono, onReady: () => setState("live") });
      const made = world;

      const sizes = new ResizeObserver(() => made.resize(surface.clientWidth, surface.clientHeight));
      sizes.observe(surface);
      const views = new IntersectionObserver(([entry]) => made.setActive(entry.isIntersecting));
      views.observe(stage);
      const onLost = (event: Event) => {
        event.preventDefault();
        made.setActive(false);
        setState("still");
      };
      surface.addEventListener("webglcontextlost", onLost);

      const night = window.matchMedia("(prefers-color-scheme: dark)");
      const onTheme = () => made.setTheme(night.matches ? "dark" : "light");
      onTheme();
      night.addEventListener("change", onTheme);

      let grip: { x: number; moved: boolean } | null = null;
      const onControl = (event: Event) => event.target instanceof Element && event.target.closest("a, button") !== null;
      const onDown = (event: PointerEvent) => {
        if (event.button === 0 && !onControl(event)) grip = { x: event.clientX, moved: false };
      };
      const onUp = () => {
        if (grip?.moved) window.setTimeout(() => (grip = null));
        else grip = null;
        delete stage.dataset.turning;
      };
      const onPointer = (event: PointerEvent) => {
        if (grip) {
          const by = event.clientX - grip.x;
          if (grip.moved || Math.abs(by) > 6) {
            grip = { x: event.clientX, moved: true };
            stage.dataset.turning = "";
            made.turn(by * -0.006);
          }
          return;
        }
        if (event.pointerType === "touch") return;
        made.point(event.clientX, event.clientY);
        const free = !onControl(event);
        const hovered = free ? made.serviceAt(event.clientX, event.clientY) : null;
        const overControl = !free && yard.hovered !== null;
        if (!overControl && hovered !== yard.hovered) updateYard({ hovered });
        stage.style.cursor = hovered ? "pointer" : "";
      };
      const onClick = (event: MouseEvent) => {
        if (grip?.moved || onControl(event)) return;
        const service = made.serviceAt(event.clientX, event.clientY);
        if (service) toggleService(service);
      };
      stage.addEventListener("pointerdown", onDown);
      stage.addEventListener("pointermove", onPointer);
      window.addEventListener("pointerup", onUp);
      window.addEventListener("pointercancel", onUp);
      stage.addEventListener("click", onClick);
      const unsubscribe = subscribe(() => made.wake());

      cleanups.push(() => {
        sizes.disconnect();
        views.disconnect();
        surface.removeEventListener("webglcontextlost", onLost);
        night.removeEventListener("change", onTheme);
        stage.removeEventListener("pointerdown", onDown);
        stage.removeEventListener("pointermove", onPointer);
        window.removeEventListener("pointerup", onUp);
        window.removeEventListener("pointercancel", onUp);
        stage.removeEventListener("click", onClick);
        stage.style.cursor = "";
        unsubscribe();
        made.dispose();
      });
    };
    start().catch((error: unknown) => {
      console.warn("The 3D scene could not start, so the page shows pictures of it.", error);
      if (!gone) setState("still");
    });
    return () => {
      gone = true;
      cleanups.forEach((cleanup) => cleanup());
    };
  }, [reduce]);

  return (
    <div ref={root} className="relative" data-yard={reduce ? "still" : state}>
      <div aria-hidden className="yard-canvas pointer-events-none sticky top-0 -mb-[100svh] h-svh">
        <canvas ref={canvas} className="block size-full" />
      </div>
      {children}
    </div>
  );
}
