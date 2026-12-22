"use client";

import Image from "next/image";
import { useRef, type PointerEvent } from "react";
import logo from "@/public/logo.png";

/** The app icon leans toward the pointer, like an icon on a shelf. */
export function TiltedIcon() {
  const icon = useRef<HTMLDivElement>(null);

  const onPointerMove = (event: PointerEvent<HTMLDivElement>) => {
    const area = event.currentTarget.getBoundingClientRect();
    icon.current?.style.setProperty("--lean-x", String((event.clientX - area.left) / area.width - 0.5));
    icon.current?.style.setProperty("--lean-y", String((event.clientY - area.top) / area.height - 0.5));
  };
  const onPointerLeave = () => {
    icon.current?.style.setProperty("--lean-x", "0");
    icon.current?.style.setProperty("--lean-y", "0");
  };

  return (
    <div onPointerMove={onPointerMove} onPointerLeave={onPointerLeave} className="p-4 perspective-[700px]">
      <div ref={icon} className="tilted">
        <Image src={logo} alt="The Container Desktop icon: a white container standing on a clear glass one" width={176} height={176} className="size-28 drop-shadow-[0_30px_40px_rgb(0_0_0/0.45)] lg:size-44" />
      </div>
    </div>
  );
}
