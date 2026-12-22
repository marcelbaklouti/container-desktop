import { useEffect, type RefObject } from "react";

type Watched = { node: HTMLElement; from: number; to: number };
const watched = new Set<Watched>();
let queued = 0;

function read() {
  queued = 0;
  const height = window.innerHeight;
  for (const { node, from, to } of watched) {
    const { top, bottom } = node.getBoundingClientRect();
    if (bottom < -height || top > height * 2) continue;
    const progress = Math.min(1, Math.max(0, (from - top / height) / (from - to)));
    node.style.setProperty("--enter", progress.toFixed(4));
  }
}

function queue() {
  queued ||= requestAnimationFrame(read);
}

/**
 * Sets `--enter` from 0 to 1 while the element's top edge moves up the screen, from `from` to `to`
 * (1 is the bottom edge, 0 the top). Follows the finger in every browser, forward and back.
 */
export function useEnter(ref: RefObject<HTMLElement | null>, from = 1, to = 0.35) {
  useEffect(() => {
    const node = ref.current;
    if (!node || window.matchMedia("(prefers-reduced-motion: reduce)").matches) return;
    const entry = { node, from, to };
    if (watched.size === 0) {
      window.addEventListener("scroll", queue, { passive: true });
      window.addEventListener("resize", queue);
    }
    watched.add(entry);
    queue();
    return () => {
      watched.delete(entry);
      node.style.removeProperty("--enter");
      if (watched.size > 0) return;
      window.removeEventListener("scroll", queue);
      window.removeEventListener("resize", queue);
    };
  }, [ref, from, to]);
}
