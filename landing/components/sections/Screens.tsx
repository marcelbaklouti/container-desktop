"use client";

import Image from "next/image";
import { useId, useRef, useState, type KeyboardEvent } from "react";
import { screens, windowSize } from "@/lib/content";
import { useEnter } from "@/lib/useEnter";

const percent = (value: number, of: number) => `${(value / of) * 100}%`;

/** The app itself, as far as pictures go: its sidebar and tabs work, and the tabs below reach everything else. */
export function Screens() {
  const [selected, setSelected] = useState(screens[0].id);
  const [touched, setTouched] = useState(false);
  const base = useId();
  const tabs = useRef(new Map<string, HTMLButtonElement>());
  const stage = useRef<HTMLDivElement>(null);
  useEnter(stage, 1, 0.42);
  const [behind, setBehind] = useState(screens[0].window);
  const current = screens.find((screen) => screen.id === selected) ?? screens[0];

  const open = (id: string) => {
    setBehind(current.window);
    setSelected(id);
    setTouched(true);
    const tab = tabs.current.get(id);
    const list = tab?.parentElement;
    if (tab && list) list.scrollTo({ left: tab.offsetLeft - (list.clientWidth - tab.offsetWidth) / 2, behavior: "smooth" });
  };

  const onKeyDown = (event: KeyboardEvent) => {
    const step = { ArrowRight: 1, ArrowDown: 1, ArrowLeft: -1, ArrowUp: -1 }[event.key];
    if (!step) return;
    event.preventDefault();
    const index = screens.findIndex((screen) => screen.id === selected);
    const next = screens[(index + step + screens.length) % screens.length];
    open(next.id);
    tabs.current.get(next.id)?.focus({ preventScroll: true });
  };

  return (
    <section id="screens" className="relative z-10 overflow-clip bg-night pb-16 pt-20 text-white lg:pb-24 lg:pt-24">
      <div aria-hidden className="screens-light absolute inset-x-0 top-0 h-full" />
      <div className="wrap relative">
        <div className="grid gap-4 lg:grid-cols-2 lg:items-end lg:gap-10">
          <h2>Use the app right here</h2>
          <p key={current.id} className="screen-words min-h-[4.5em] max-w-[34rem] text-[0.9375rem] leading-normal text-night-soft lg:min-h-[3em] lg:text-lg">
            <span className="font-semibold text-white">{current.name}</span>
            {current.keys && <kbd className="ml-2 rounded-[4px] bg-night-raised px-1.5 py-0.5 font-sans text-sm text-night-soft">{current.keys}</kbd>}
            <br />
            {current.body}
          </p>
        </div>

        <div
          role="tablist"
          aria-label="Screens"
          onKeyDown={onKeyDown}
          className="no-scrollbar relative -mx-6 mt-5 flex gap-1.5 overflow-x-auto px-6 pb-1 lg:mx-0 lg:mt-6 lg:flex-wrap lg:px-0"
        >
          {screens.map((screen) => {
            const isCurrent = screen.id === current.id;
            return (
              <button
                key={screen.id}
                ref={(node) => {
                  if (node) tabs.current.set(screen.id, node);
                }}
                type="button"
                role="tab"
                id={`${base}-${screen.id}`}
                aria-selected={isCurrent}
                aria-controls={`${base}-panel`}
                tabIndex={isCurrent ? 0 : -1}
                onClick={() => open(screen.id)}
                className={`press h-11 shrink-0 rounded-[6px] px-3.5 text-[0.9375rem] font-medium lg:h-10 ${isCurrent ? "bg-white text-[#14181b]" : "bg-night-raised text-night-soft hover:text-white"}`}
              >
                {screen.name}
              </button>
            );
          })}
        </div>
      </div>

      <div ref={stage} className="stage relative mt-5 lg:mt-7">
        <div id={`${base}-panel`} role="tabpanel" aria-labelledby={`${base}-${current.id}`} className="no-scrollbar overflow-x-auto px-6 pb-10 lg:overflow-visible lg:px-0">
          <div className="window relative mx-auto w-[46rem] sm:w-full lg:w-[min(100%-3rem,82rem,max(56rem,(100svh-19rem)*1.773))]" style={{ aspectRatio: `${windowSize.width} / ${windowSize.height}` }}>
            {behind !== current.window && <Image src={behind} alt="" width={windowSize.width} height={windowSize.height} quality={90} sizes="(min-width: 1024px) 1312px, 736px" className="absolute inset-0 size-full" />}
            <Image
              key={current.window}
              src={current.window}
              alt={current.above ? "" : `The ${current.name} screen of Container Desktop`}
              width={windowSize.width}
              height={windowSize.height}
              quality={90}
              sizes="(min-width: 1024px) 1312px, 736px"
              className={`screen-picture absolute inset-0 size-full transition-[filter] duration-200 ${current.above ? "brightness-[0.45]" : ""}`}
            />
            {current.above && (
              <Image
                key={current.id}
                src={current.above.src}
                alt={`The ${current.name} screen of Container Desktop`}
                width={current.above.width}
                height={current.above.height}
                quality={90}
                sizes="(min-width: 1024px) 860px, 480px"
                className={`absolute drop-shadow-[0_24px_60px_rgb(0_0_0/0.6)] ${current.above.at === "center" ? "window-above left-[17%] top-[6%] w-[62%]" : "menu-above right-[4%] top-0 w-[30%]"}`}
              />
            )}
            {current.hotspots.map((spot) => (
              <button
                key={`${spot.to}-${spot.x}`}
                type="button"
                tabIndex={-1}
                aria-hidden
                onClick={() => open(spot.to)}
                className="hotspot absolute rounded-[6px]"
                data-hint={(!touched && spot.to === "stacks") || undefined}
                style={{ left: percent(spot.x, windowSize.width), top: percent(spot.y, windowSize.height), width: percent(spot.width, windowSize.width), height: percent(spot.height, windowSize.height) }}
              />
            ))}
          </div>
        </div>
      </div>
    </section>
  );
}
