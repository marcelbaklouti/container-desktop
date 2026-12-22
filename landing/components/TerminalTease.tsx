"use client";

import { useEffect, useRef, useState } from "react";
import { useInView } from "motion/react";
import { hero } from "@/lib/content";
import { useMediaQuery } from "@/lib/useMediaQuery";

export function TerminalTease() {
  const reduce = useMediaQuery("(prefers-reduced-motion: reduce)");
  const ref = useRef<HTMLDivElement>(null);
  const inView = useInView(ref, { once: true, amount: 0.6 });
  const command = hero.terminal.command;
  const [typedSoFar, setTyped] = useState("");
  const [isTypedOut, setDone] = useState(false);
  const typed = reduce ? command : typedSoFar;
  const done = reduce || isTypedOut;

  useEffect(() => {
    if (reduce || !inView) return;
    let index = 0;
    const interval = setInterval(() => {
      index += 1;
      setTyped(command.slice(0, index));
      if (index >= command.length) {
        clearInterval(interval);
        setTimeout(() => setDone(true), 350);
      }
    }, 22);
    return () => clearInterval(interval);
  }, [reduce, inView, command]);

  return (
    <div ref={ref} className="mx-auto mt-10 w-full max-w-xl">
      <div className="bezel text-left">
        <div className="bezel-core">
          <div className="flex items-center gap-1.5 border-b border-border px-4 py-2.5">
            <span className="h-2.5 w-2.5 rounded-full bg-[#ff5f57]" aria-hidden />
            <span className="h-2.5 w-2.5 rounded-full bg-[#febc2e]" aria-hidden />
            <span className="h-2.5 w-2.5 rounded-full bg-[#28c840]" aria-hidden />
            <span className="ml-2 text-xs text-fg-faint">zsh</span>
          </div>
          <div className="px-4 py-3.5 font-mono text-[13px] leading-relaxed">
            <span className="text-accent-soft">$ </span>
            <span className="text-fg">{typed}</span>
            {!done && (
              <span className="relative" aria-hidden>
                <span className="terminal-caret absolute left-0 text-fg">▍</span>
              </span>
            )}
            {/* Holds the space of what is still to be typed, so that a second line doesn't push the page down. */}
            <span className="opacity-0">{command.slice(typed.length)}</span>
          </div>
        </div>
      </div>
      <p
        className={`mt-3 text-center text-sm text-fg-muted transition-[opacity,translate] duration-500 ease-apple ${
          done ? "opacity-100" : "translate-y-1 opacity-0"
        }`}
      >
        {hero.terminal.punchline}
      </p>
    </div>
  );
}
