import type { ReactNode } from "react";

export const buttonShape = "press h-12 items-center justify-center whitespace-nowrap rounded-[6px] px-3.5 text-[0.9375rem] font-semibold sm:px-6 sm:text-base";

export const looks = {
  primary: "bg-action text-on-action hover:bg-action-hover",
  secondary: "bg-paper text-ink hover:bg-raised",
  onColor: "bg-white text-[#14181b] hover:bg-[#ffd84d]",
};

export function Button({ href, look = "primary", className = "inline-flex", children }: { href: string; look?: keyof typeof looks; className?: string; children: ReactNode }) {
  return (
    <a href={href} className={`${className} ${buttonShape} ${looks[look]}`}>
      {children}
    </a>
  );
}
