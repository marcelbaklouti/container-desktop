"use client";

import { Mark } from "@/components/Mark";
import { services } from "@/lib/stack";
import { toggleService, updateYard, useYard } from "@/lib/yard";

const none: ReadonlySet<string> = new Set();

/** The stack in the scene above, with the same controls as in the app. */
export function StackControls() {
  const stopped = useYard<ReadonlySet<string>>((yard) => yard.stopped, none);
  const hovered = useYard<string | null>((yard) => yard.hovered, null);
  const running = services.filter((service) => !stopped.has(service.id));
  const memory = running.reduce((sum, service) => sum + service.memory, 0);
  const total = memory >= 1000 ? `${(memory / 1000).toFixed(2)} GB` : `${Math.round(memory)} MB`;

  return (
    <div>
      <p className="flex flex-wrap items-baseline gap-x-3 text-sm lg:text-[0.9375rem]">
        <span className="font-semibold">meridian</span>
        <span className="tabular-nums text-soft" aria-live="polite">
          {running.length} of {services.length} running, {total} of memory
        </span>
        <span className="ml-auto text-soft still:hidden max-sm:hidden">Stop a service, or drag the stack to turn it</span>
      </p>
      <ul className="mt-2 grid grid-cols-6 gap-px overflow-hidden rounded-[8px] border border-line bg-line lg:mt-3">
        {services.map((service) => {
          const isStopped = stopped.has(service.id);
          return (
            <li key={service.id}>
              <button
                type="button"
                onClick={() => toggleService(service.id)}
                onPointerEnter={() => updateYard({ hovered: service.id })}
                onPointerLeave={() => updateYard({ hovered: null })}
                onFocus={() => updateYard({ hovered: service.id })}
                onBlur={() => updateYard({ hovered: null })}
                className={`flex h-14 w-full items-center justify-center gap-3 text-left transition-colors duration-150 lg:h-auto lg:justify-start lg:p-3 ${hovered === service.id ? "bg-raised" : "bg-paper"}`}
              >
                <span className="relative">
                  <Mark id={service.id} className={`size-9 transition-[filter] duration-200 ${isStopped ? "grayscale" : ""}`} />
                  <span className={`absolute -bottom-1 -right-1 size-3 rounded-full border-2 border-paper lg:hidden ${isStopped ? "bg-[#8b9498]" : "bg-running"}`} />
                </span>
                <span className="min-w-0 grow leading-tight max-lg:sr-only">
                  <span className="block truncate font-semibold">{service.id}</span>
                  <span className="mt-0.5 flex items-center gap-1.5 text-sm text-soft">
                    <span className={`size-2 rounded-full transition-colors duration-200 ${isStopped ? "bg-[#8b9498]" : "bg-running"}`} />
                    {isStopped ? "Stopped" : "Running"}
                  </span>
                </span>
                <span className="sr-only">{isStopped ? "Start" : "Stop"}</span>
                <svg viewBox="0 0 12 12" aria-hidden className="size-3.5 shrink-0 fill-soft max-lg:hidden">
                  {isStopped ? <path d="M2.5 1.2 11 6l-8.500 4.800z" /> : <rect x="1.500" y="1.500" width="9" height="9" rx="1" />}
                </svg>
              </button>
            </li>
          );
        })}
      </ul>
    </div>
  );
}
