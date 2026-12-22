import { getImageProps } from "next/image";
import type { ReactNode } from "react";
import type { Chapter } from "@/lib/yard";

/** The scene as a picture, shown with Reduce Motion on and where WebGL is off. */
function Still({ chapter, alt }: { chapter: Chapter; alt: string }) {
  const common = { alt, width: 1500, height: 1200, sizes: "(min-width: 1024px) 50vw, 100vw" };
  const { props: dark } = getImageProps({ ...common, src: `/yard/${chapter}-dark.webp` });
  const { props: light } = getImageProps({ ...common, src: `/yard/${chapter}.webp`, loading: chapter === "hero" ? "eager" : "lazy" });
  return (
    <picture className="chapter-still">
      <source media="(prefers-color-scheme: dark)" srcSet={dark.srcSet} sizes={dark.sizes} />
      <img {...light} alt={alt} className="w-full" />
    </picture>
  );
}

/** The part of a chapter that stays free. The scene fits itself into it. */
export function Room({ chapter, alt, className = "" }: { chapter: Chapter; alt: string; className?: string }) {
  return (
    <div data-room className={`pointer-events-none min-h-56 grow ${className}`}>
      <Still chapter={chapter} alt={alt} />
    </div>
  );
}

/** Words on the left, the scene on the right. On a phone the scene takes what the words leave. */
export function ChapterFrame({ chapter, alt, children }: { chapter: Chapter; alt: string; children: ReactNode }) {
  return (
    <section data-chapter={chapter} id={chapter} className="chapter">
      <div className="chapter-text wrap flex flex-col still:static still:h-auto still:py-12 lg:still:min-h-svh">
        <div className="flex flex-col pt-21 lg:h-full lg:w-[43%] lg:max-w-[33rem] lg:justify-center lg:pt-16 still:pt-8">{children}</div>
        <Room chapter={chapter} alt={alt} className="lg:absolute lg:inset-y-20 lg:left-[46%] lg:right-0 lg:still:flex lg:still:items-center" />
      </div>
    </section>
  );
}
