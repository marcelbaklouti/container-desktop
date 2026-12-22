"use client";

import dynamic from "next/dynamic";
import { Component, type ReactNode, useEffect, useRef, useState } from "react";
import { useMediaQuery } from "@/lib/useMediaQuery";

const HeroCanvas = dynamic(() => import("./HeroCanvas"), { ssr: false });

/** Asked before three.js loads, which would download for nothing and log errors where WebGL is off. */
function canDrawScene() {
  const context = document.createElement("canvas").getContext("webgl2");
  context?.getExtension("WEBGL_lose_context")?.loseContext();
  return context !== null;
}

/** The scene is decoration: if it fails to load or draw, the page shows without it. */
class SceneBoundary extends Component<{ children: ReactNode }, { failed: boolean }> {
  state = { failed: false };

  static getDerivedStateFromError() {
    return { failed: true };
  }

  render() {
    return this.state.failed ? null : this.props.children;
  }
}

export function HeroScene() {
  const reduce = useMediaQuery("(prefers-reduced-motion: reduce)");
  const ref = useRef<HTMLDivElement>(null);
  const [visible, setVisible] = useState(true);
  const [ready, setReady] = useState(false);
  const [drawn, setDrawn] = useState(false);
  const wide = useMediaQuery("(min-width: 768px)");

  useEffect(() => {
    const idle = window.requestAnimationFrame(() => setReady(canDrawScene()));
    return () => window.cancelAnimationFrame(idle);
  }, []);

  useEffect(() => {
    const node = ref.current;
    if (!node) return;
    const observer = new IntersectionObserver(
      ([entry]) => setVisible(entry.isIntersecting),
      { rootMargin: "120px" }
    );
    observer.observe(node);
    return () => observer.disconnect();
  }, []);

  if (reduce) return null;

  return (
    <div
      ref={ref}
      aria-hidden
      className={`hero-scene pointer-events-none absolute inset-0 -z-10 transition-opacity duration-1000 ease-apple ${
        drawn ? "opacity-80 md:opacity-100" : "opacity-0"
      }`}
    >
      {ready && (
        <SceneBoundary>
          <HeroCanvas active={visible} subdued={!wide} onReady={() => setDrawn(true)} />
        </SceneBoundary>
      )}
    </div>
  );
}
