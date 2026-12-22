import Image from "next/image";
import { ParkedStack } from "@/components/ParkedStack";
import { legal, nav, site } from "@/lib/content";
import logo from "@/public/logo.png";

const project = [
  { label: "Source on GitHub", href: site.repo },
  { label: "All downloads", href: site.releases },
  { label: "Changelog", href: site.changelog },
  { label: "Report a problem", href: site.issues },
  { label: "Example stack", href: site.composeFile },
  { label: "License", href: site.license },
];

function Links({ title, links }: { title: string; links: { label: string; href: string }[] }) {
  return (
    <div>
      <h3 className="text-night-soft">{title}</h3>
      <ul className="mt-1 lg:mt-2">
        {links.map((link) => (
          <li key={link.href}>
            <a href={link.href} className="underlined inline-flex min-h-11 items-center text-white decoration-transparent lg:min-h-9">
              {link.label}
            </a>
          </li>
        ))}
      </ul>
    </div>
  );
}

export function Footer() {
  return (
    <footer className="relative overflow-clip bg-[#0b0e10] pt-16 text-[0.9375rem] text-night-soft lg:pt-24">
      <div className="wrap">
        <ParkedStack />
      </div>
      <div className="border-t-[3px] border-[#2a3138] bg-night pb-10 pt-12 lg:pt-16">
        <div className="wrap grid gap-10 lg:grid-cols-[1.4fr_1fr_1fr] lg:gap-16">
          <div className="max-w-[26rem]">
            <p className="flex items-center gap-3 text-xl font-semibold tracking-[-0.02em] text-white">
              <Image src={logo} alt="" width={44} height={44} />
              {site.name}
            </p>
            <p className="mt-4">{site.tagline}. Free and open source, by Marcel Baklouti.</p>
          </div>
          <div className="grid grid-cols-2 gap-6 lg:contents">
            <Links title="On this page" links={nav} />
            <Links title="Project" links={project} />
          </div>
        </div>
        <div className="wrap mt-10 border-t border-night-line pt-6 text-sm lg:mt-14">
          <p className="max-w-[96ch]">{legal}</p>
          <p className="mt-3">© 2026 Marcel Baklouti</p>
        </div>
      </div>
    </footer>
  );
}
