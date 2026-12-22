"use client";

import { useEffect, useMemo, useRef, useState, type CSSProperties } from "react";
import { MiniContainer } from "@/components/MiniContainer";
import { logs } from "@/lib/content";
import { logLines } from "@/lib/logs";
import { services, type ServiceId } from "@/lib/stack";
import { useMediaQuery } from "@/lib/useMediaQuery";
import { useEnter } from "@/lib/useEnter";
import { useSeen } from "@/lib/useSeen";

const inks: Record<ServiceId, string> = {
  postgres: "#8fb0ff",
  valkey: "#ff8f82",
  rabbitmq: "#ffab66",
  meilisearch: "#ff9cc6",
  rustfs: "#5fd6bd",
  mailpit: "#7fd0f5",
};

const pace = 240;

function Highlighted({ text, query }: { text: string; query: string }) {
  const at = query ? text.toLowerCase().indexOf(query.toLowerCase()) : -1;
  if (at < 0) return text;
  return (
    <>
      {text.slice(0, at)}
      <mark className="bg-[#ffd84d] text-[#14181b]">{text.slice(at, at + query.length)}</mark>
      {text.slice(at + query.length)}
    </>
  );
}

/** From each container down into the log. A light runs along whenever its service writes a line. */
function Cables({ written, hidden, isNarrow }: { written: Map<ServiceId, number>; hidden: ReadonlySet<ServiceId>; isNarrow: boolean }) {
  return (
    <svg viewBox="0 0 1200 90" preserveAspectRatio="none" aria-hidden className={`w-full ${isNarrow ? "h-12 lg:hidden" : "hidden h-20 lg:block"}`}>
      {services.map((service, index) => {
        // Three containers share a row on a phone, so two cables leave below each column.
        const from = isNarrow ? 200 + (index % 3) * 400 + (index < 3 ? -60 : 60) : 100 + index * 200;
        const to = isNarrow ? 225 + index * 150 : 390 + index * 84;
        const path = `M${from} 0 C${from} 52 ${to} 34 ${to} 90`;
        const isOff = hidden.has(service.id);
        const count = written.get(service.id) ?? 0;
        return (
          <g key={service.id} fill="none" vectorEffect="non-scaling-stroke">
            <path d={path} stroke={service.paint} strokeWidth="3" vectorEffect="non-scaling-stroke" className="transition-opacity duration-300" opacity={isOff ? 0.18 : 0.6} />
            {count > 0 && !isOff && <path key={count} d={path} pathLength={100} stroke="#fff" strokeWidth="5" strokeLinecap="round" vectorEffect="non-scaling-stroke" className="cable-pulse" />}
          </g>
        );
      })}
    </svg>
  );
}

export function Logs() {
  const [count, setCount] = useState(0);
  const [hidden, setHidden] = useState<ReadonlySet<ServiceId>>(new Set());
  const [query, setQuery] = useState("");
  const list = useRef<HTMLOListElement>(null);
  const row = useRef<HTMLDivElement>(null);
  useEnter(row, 1, 0.5);
  const seen = useSeen(list, 0.2);
  const reduce = useMediaQuery("(prefers-reduced-motion: reduce)");
  const shownCount = reduce ? logLines.length : count;
  const isDone = shownCount >= logLines.length;

  useEffect(() => {
    if (!seen || reduce || isDone) return;
    const timer = window.setTimeout(() => setCount((current) => current + 1), pace);
    return () => window.clearTimeout(timer);
  }, [seen, reduce, isDone, count]);

  const written = useMemo(() => {
    const result = new Map<ServiceId, number>();
    if (!reduce) for (const [service] of logLines.slice(0, shownCount)) result.set(service, (result.get(service) ?? 0) + 1);
    return result;
  }, [shownCount, reduce]);

  const toggle = (id: ServiceId) => {
    const next = new Set(hidden);
    if (!next.delete(id)) next.add(id);
    setHidden(next);
  };
  const search = query.trim();
  const lines = logLines
    .slice(0, shownCount)
    .map(([service, text], index) => ({ service, text, index }))
    .filter((line) => !hidden.has(line.service) && line.text.toLowerCase().includes(search.toLowerCase()));

  return (
    <section id="logs" className="relative overflow-clip py-20 lg:py-28">
      <div className="wrap">
        <div className="grid gap-4 lg:grid-cols-2 lg:items-end lg:gap-10">
          <h2>{logs.title}</h2>
          <p className="max-w-[34rem] text-soft lg:text-lg">{logs.body}</p>
        </div>
        <div ref={row} className="landing-row mt-8 grid grid-cols-3 gap-2.5 lg:mt-14 lg:grid-cols-6 lg:gap-5 lg:px-2">
          {services.map((service, index) => {
            const isShown = !hidden.has(service.id);
            return (
              <button key={service.id} type="button" aria-pressed={isShown} aria-label={`${service.id} in the log`} onClick={() => toggle(service.id)} className="lift relative rounded-[4px]" style={{ "--place": index, "--lean": index % 2 ? "7deg" : "-9deg" } as CSSProperties}>
                <MiniContainer id={service.id} isOn={isShown} />
              </button>
            );
          })}
        </div>
        <Cables written={written} hidden={hidden} isNarrow={false} />
        <Cables written={written} hidden={hidden} isNarrow />
        <div className="overflow-hidden rounded-[10px] bg-night text-white">
          <div className="flex items-center gap-3 border-b border-night-line p-2.5 pl-4">
            <span className="text-sm tabular-nums text-night-soft max-sm:hidden" aria-live="off">
              {lines.length} {lines.length === 1 ? "line" : "lines"}
            </span>
            {isDone && !reduce && (
              <button type="button" onClick={() => setCount(0)} className="press h-11 rounded-[6px] bg-night-raised px-3 text-sm font-medium lg:h-9">
                Play again
              </button>
            )}
            <label className="ml-auto min-w-0 grow sm:max-w-64">
              <span className="sr-only">Search the log</span>
              <input
                type="search"
                value={query}
                onChange={(event) => setQuery(event.target.value)}
                placeholder="Search the log"
                className="h-11 w-full rounded-[6px] bg-night-raised px-3 text-base text-white placeholder:text-night-soft lg:h-9 lg:text-sm"
              />
            </label>
          </div>
          <ol ref={list} aria-label="Log lines" tabIndex={0} className="h-[30rem] overflow-y-auto py-3 font-mono text-xs leading-5 lg:h-[34.5rem] lg:text-[0.8125rem] lg:leading-6">
            {lines.map((line) => (
              <li key={line.index} className="log-line flex gap-3 whitespace-pre-wrap px-3 max-lg:py-0.5 lg:gap-4 lg:px-4">
                <span className="w-21 shrink-0 lg:w-24" style={{ color: inks[line.service] }}>
                  {line.service}
                </span>
                <span className="min-w-0 break-words">
                  <Highlighted text={line.text} query={search} />
                </span>
              </li>
            ))}
            {lines.length === 0 && isDone && <li className="px-4 font-sans text-base text-night-soft">No line matches. Clear the search or switch a container back on.</li>}
          </ol>
        </div>
      </div>
    </section>
  );
}
