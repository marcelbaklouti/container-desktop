"use client";

import { migration } from "@/lib/content";
import { migrationStep } from "@/lib/story";
import { useYard } from "@/lib/yard";
import { ChapterFrame } from "./ChapterFrame";
import { Steps } from "./Steps";

export function Migration() {
  const current = useYard((yard) => migrationStep(yard.progress.migration), -1);
  return (
    <ChapterFrame chapter="migration" alt="Three stopped containers in Docker on the left, and their running copies on Apple’s runtime on the right">
      <h2>{migration.title}</h2>
      <Steps steps={migration.steps} current={current} />
      <p className="mt-3 border-t border-line pt-3 text-sm text-soft lg:mt-8 lg:pt-5 lg:text-base">{migration.note}</p>
    </ChapterFrame>
  );
}
