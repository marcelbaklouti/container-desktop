"use client";

import { useState } from "react";
import { buttonShape, looks } from "@/components/Button";
import { site } from "@/lib/content";

/** A Mac app cannot be installed on a phone, so there the main button sends the page to the Mac. */
export function SendToMac({ look = "primary" }: { look?: keyof typeof looks }) {
  const [note, setNote] = useState("");

  const send = async () => {
    const page = { title: site.name, text: site.tagline, url: site.url };
    if (navigator.share) {
      await navigator.share(page).catch(() => undefined);
      return;
    }
    try {
      await navigator.clipboard.writeText(site.url);
      setNote("Link copied");
    } catch {
      setNote(new URL(site.url).host);
    }
  };

  return (
    <button type="button" onClick={send} className={`hidden max-lg:pointer-coarse:inline-flex ${buttonShape} ${looks[look]}`}>
      <span aria-live="polite">{note || "Send to your Mac"}</span>
    </button>
  );
}
