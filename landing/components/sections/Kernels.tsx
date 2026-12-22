"use client";

import { kernels } from "@/lib/content";
import { kernelSplit } from "@/lib/story";
import { useYard } from "@/lib/yard";
import { ChapterFrame } from "./ChapterFrame";

export function Kernels() {
  const split = useYard((yard) => kernelSplit(yard.progress.kernels) > 0.4, false);
  const sides = [
    { ...kernels.shared, current: !split },
    { ...kernels.own, current: split },
  ];
  return (
    <ChapterFrame chapter="kernels" alt="Six containers, each inside its own glass box on its own base labeled Its own Linux kernel">
      <h2>{kernels.title}</h2>
      <dl className="mt-4 space-y-2.5 lg:mt-9 lg:space-y-6">
        {sides.map((side) => (
          <div key={side.name} className={`step border-l-[3px] pl-3 lg:pl-4 still:border-line still:opacity-100 ${side.current ? "border-ink opacity-100" : "border-transparent opacity-90"}`}>
            <dt className="font-semibold lg:text-xl">{side.name}</dt>
            <dd className="text-[0.9375rem] leading-[1.42] text-soft lg:mt-1 lg:text-lg lg:leading-normal">{side.body}</dd>
          </div>
        ))}
      </dl>
      <p className="mt-9 hidden border-t border-line pt-5 text-soft lg:block still:block">{kernels.note}</p>
    </ChapterFrame>
  );
}
