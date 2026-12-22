import { useSyncExternalStore } from "react";
import type { ServiceId } from "./stack";

export const chapters = ["hero", "compose", "kernels", "files", "restart", "migration"] as const;
export type Chapter = (typeof chapters)[number];

/** The free part of the screen, in pixels, that a chapter leaves for the scene. */
export type Room = { x: number; y: number; width: number; height: number };

function each<T>(value: T) {
  return Object.fromEntries(chapters.map((chapter) => [chapter, value])) as Record<Chapter, T>;
}

/**
 * What the page and the 3D scene share. The scene reads it every frame; the page subscribes
 * to single values, so scrolling re-renders nothing until such a value changes.
 */
type Yard = {
  /** Which chapter fills the screen, with the way into the next one as a fraction. */
  position: number;
  /** How far each chapter has been read, from 0 to 1. */
  progress: Record<Chapter, number>;
  rooms: Record<Chapter, Room | null>;
  stopped: ReadonlySet<ServiceId>;
  hovered: ServiceId | null;
};

export const yard: Yard = {
  position: 0,
  progress: each(0),
  rooms: each<Room | null>(null),
  stopped: new Set(),
  hovered: null,
};

const listeners = new Set<() => void>();

export function subscribe(listener: () => void) {
  listeners.add(listener);
  return () => {
    listeners.delete(listener);
  };
}

export function updateYard(change: Partial<Yard>) {
  Object.assign(yard, change);
  listeners.forEach((listener) => listener());
}

export function toggleService(id: ServiceId) {
  const stopped = new Set(yard.stopped);
  if (!stopped.delete(id)) stopped.add(id);
  updateYard({ stopped });
}

/** The selected value must be a primitive or keep its identity while nothing changed. */
export function useYard<T>(select: (yard: Yard) => T, initial: T): T {
  return useSyncExternalStore(subscribe, () => select(yard), () => initial);
}
