import { Button } from "@/components/Button";
import { SendToMac } from "@/components/SendToMac";
import { Doors } from "@/components/yard/Doors";
import { TiltedIcon } from "@/components/TiltedIcon";
import { download, site } from "@/lib/content";

export function Download() {
  return (
    <Doors>
      <div className="wrap relative flex h-full flex-col items-center justify-center gap-6 pb-8 pt-24 text-center lg:gap-8">
        <TiltedIcon />
        <h2 className="max-w-[16ch] lg:text-[4rem]">{download.title}</h2>
        <div className="flex gap-3">
          <SendToMac look="onColor" />
          <Button href={site.releases} look="onColor" className="inline-flex max-lg:pointer-coarse:hidden">
            Download for macOS
          </Button>
        </div>
        <dl className="mt-2 grid w-full max-w-[64rem] gap-x-8 gap-y-3 text-left text-[0.9375rem] sm:grid-cols-2 lg:mt-6 lg:grid-cols-5">
          {download.facts.map(([name, value]) => (
            <div key={name} className="border-t border-white/25 pt-2.5 max-sm:grid max-sm:grid-cols-[5.5rem_1fr]">
              <dt className="text-white/70">{name}</dt>
              <dd className="leading-snug">{value}</dd>
            </div>
          ))}
        </dl>
      </div>
    </Doors>
  );
}
