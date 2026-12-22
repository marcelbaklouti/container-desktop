"use client";

import { useRef } from "react";
import { MiniContainer } from "@/components/MiniContainer";
import { services } from "@/lib/stack";
import { useEnter } from "@/lib/useEnter";
import { toggleService, useYard } from "@/lib/yard";

const none: ReadonlySet<string> = new Set();

/** The stack rolls in at the end of the page, in the state it was left in at the top. */
export function ParkedStack() {
  const row = useRef<HTMLUListElement>(null);
  const stopped = useYard<ReadonlySet<string>>((yard) => yard.stopped, none);
  useEnter(row, 1.05, 0.62);
  return (
    <ul ref={row} className="parked grid grid-cols-3 items-end gap-x-2 gap-y-1.5 sm:grid-cols-6 lg:gap-x-4">
      {services.map((service) => {
        const isOn = !stopped.has(service.id);
        return (
          <li key={service.id}>
            <button type="button" onClick={() => toggleService(service.id)} className="lift block w-full rounded-[4px]">
              <MiniContainer id={service.id} isOn={isOn} />
              <span className="sr-only">
                {service.id} {isOn ? "is running. Stop" : "is stopped. Start"}
              </span>
            </button>
          </li>
        );
      })}
    </ul>
  );
}
