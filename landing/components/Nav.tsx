"use client";

import Image from "next/image";
import { useRef } from "react";
import { nav, site } from "@/lib/content";
import logo from "@/public/logo.png";

export function Nav() {
  const menu = useRef<HTMLElement>(null);
  return (
    <header className="fixed inset-x-0 top-0 z-20 bg-ground shadow-[inset_0_-1px_0_var(--color-line)]">
      <div className="wrap flex h-16 items-center gap-3 lg:gap-8">
        <a href="#top" className="mr-auto flex items-center gap-2.5 font-semibold tracking-[-0.01em]">
          <Image src={logo} alt="" width={32} height={32} />
          {site.name}
        </a>
        <nav aria-label="Page" className="hidden gap-7 text-[0.9375rem] font-medium lg:flex">
          {nav.map((link) => (
            <a key={link.href} href={link.href} className="underlined decoration-transparent">
              {link.label}
            </a>
          ))}
        </nav>
        <button type="button" popoverTarget="menu" className="press h-11 rounded-[6px] bg-paper px-4 text-[0.9375rem] font-semibold lg:hidden">
          Menu
        </button>
        <a
          href={site.releases}
          className="press inline-flex h-11 items-center rounded-[6px] bg-action px-4 text-[0.9375rem] font-semibold text-on-action hover:bg-action-hover max-sm:hidden max-lg:pointer-coarse:hidden"
        >
          Download
        </a>
      </div>
      <nav ref={menu} id="menu" popover="auto" aria-label="Menu" className="menu inset-x-0 top-16 m-0 w-full max-w-none border-b border-line bg-ground pb-3 text-ink">
        <ul className="wrap">
          {[...nav, { label: "Source on GitHub", href: site.repo }, { label: "All downloads", href: site.releases }].map((link) => (
            <li key={link.href} className="border-b border-line last:border-0">
              <a href={link.href} onClick={() => menu.current?.hidePopover()} className="flex h-13 items-center text-lg font-medium">
                {link.label}
              </a>
            </li>
          ))}
        </ul>
      </nav>
    </header>
  );
}
