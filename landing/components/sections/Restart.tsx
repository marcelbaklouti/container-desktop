"use client";

import { restart } from "@/lib/content";
import { restartStep } from "@/lib/story";
import { useYard } from "@/lib/yard";
import { ChapterFrame } from "./ChapterFrame";
import { Steps } from "./Steps";

export function Restart() {
  const current = useYard((yard) => restartStep(yard.progress.restart), -1);
  return (
    <ChapterFrame chapter="restart" alt="Three running containers with green lamps. The one in front has just come back after a crash">
      <h2>{restart.title}</h2>
      <p className="mt-2.5 text-[0.9375rem] leading-[1.42] text-soft lg:mt-5 lg:text-lg lg:leading-normal">{restart.body}</p>
      <Steps steps={restart.steps} current={current} />
      <p className="mt-8 hidden border-t border-line pt-5 text-soft lg:block still:block">{restart.note}</p>
    </ChapterFrame>
  );
}
