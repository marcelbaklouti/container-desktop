"use client";

import { Mark } from "@/components/Mark";
import { compose, site } from "@/lib/content";
import { services, startOrder } from "@/lib/stack";
import { composeState, type ServiceState } from "@/lib/story";
import { useYard } from "@/lib/yard";
import { ChapterFrame } from "./ChapterFrame";

const stateColors: Record<ServiceState, string> = {
  Waiting: "text-night-soft",
  Starting: "text-[#ffb84a]",
  Running: "text-[#5fdc82]",
};

function ServiceLines({ id }: { id: (typeof startOrder)[number] }) {
  const state = useYard<ServiceState>((yard) => composeState(id, yard.progress.compose), "Waiting");
  const service = services.find((candidate) => candidate.id === id);
  const waits = id === "meilisearch";
  return (
    <div className={`step border-l-2 pl-3 transition-[opacity,border-color] ${state === "Waiting" ? "border-transparent opacity-85 still:opacity-100" : "opacity-100"}`} style={state === "Waiting" ? undefined : { borderColor: service?.paint }}>
      <div className="flex justify-between gap-4">
        <span className="whitespace-pre">  {id}:</span>
        <span className={`font-sans text-sm font-medium still:hidden ${stateColors[state]}`}>{state}</span>
      </div>
      <div className="whitespace-pre text-night-soft">    image: {service?.image}</div>
      {waits && <div className="whitespace-pre text-night-soft">{"    depends_on:\n      postgres:\n        condition: service_healthy"}</div>}
    </div>
  );
}

/** The same states in little room. */
function ServiceChip({ id }: { id: (typeof startOrder)[number] }) {
  const state = useYard<ServiceState>((yard) => composeState(id, yard.progress.compose), "Waiting");
  return (
    <li className="flex items-center gap-2 text-sm">
      <Mark id={id} className={`size-6 transition-[filter] duration-200 ${state === "Waiting" ? "grayscale" : ""}`} />
      <span className="font-medium">{id}</span>
      <span className="ml-auto text-soft">{state}</span>
    </li>
  );
}

export function Compose() {
  return (
    <ChapterFrame chapter="compose" alt="Six containers in two columns, connected by cables on the ground">
      <h2>{compose.title}</h2>
      <p className="mt-2.5 text-[0.9375rem] leading-[1.42] text-soft lg:mt-5 lg:text-lg lg:leading-normal">{compose.body}</p>
      <ul className="mt-4 grid grid-cols-2 gap-x-6 gap-y-1.5 lg:hidden still:hidden">
        {startOrder.map((id) => (
          <ServiceChip key={id} id={id} />
        ))}
      </ul>
      <div className="mt-6 hidden rounded-[8px] bg-night px-4 py-4 font-mono text-[0.8125rem] leading-[1.55] text-white lg:block still:block still:overflow-x-auto">
        <div>services:</div>
        {startOrder.map((id) => (
          <ServiceLines key={id} id={id} />
        ))}
      </div>
      <p className="mt-5 hidden text-[0.9375rem] text-soft lg:[@media(height>=50rem)]:block still:block">
        {compose.keys}{" "}
        <a href={site.composeFile} className="underlined text-ink">
          See the whole Compose file
        </a>
      </p>
    </ChapterFrame>
  );
}
