import { Button } from "@/components/Button";
import { SendToMac } from "@/components/SendToMac";
import { hero, site } from "@/lib/content";
import { Room } from "./ChapterFrame";
import { StackControls } from "./StackControls";

export function Hero() {
  return (
    <section data-chapter="hero" className="chapter">
      <div className="wrap relative flex min-h-svh flex-col pb-4 pt-20 lg:pb-6 lg:pt-32">
        <div className="lg:max-w-[39rem] lg:grow">
          <h1>{hero.title}</h1>
          <p className="mt-3 max-w-[33rem] leading-[1.42] text-soft lg:mt-7 lg:text-xl lg:leading-normal">{hero.lead}</p>
          <div className="mt-4 flex gap-2.5 lg:mt-8 lg:gap-3">
            <SendToMac />
            <Button href={site.releases} className="inline-flex max-lg:pointer-coarse:hidden">
              Download for macOS
            </Button>
            <Button href={site.repo} look="secondary">
              View the source
            </Button>
          </div>
          <p className="mt-3 max-w-[33rem] text-[0.8125rem] leading-snug text-soft lg:mt-5 lg:text-[0.9375rem]">{hero.facts}</p>
        </div>
        <Room
          chapter="hero"
          alt="Six painted shipping containers stacked in three layers, each with the logo, image name, and port of one service"
          className="lg:absolute lg:bottom-40 lg:left-[49%] lg:right-0 lg:top-20"
        />
        <StackControls />
      </div>
    </section>
  );
}
