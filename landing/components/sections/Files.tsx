"use client";

import { files } from "@/lib/content";
import { configFile, filesSteps, typedLetters } from "@/lib/story";
import { useYard } from "@/lib/yard";
import { ChapterFrame } from "./ChapterFrame";

function FolderIcon() {
  return (
    <svg viewBox="0 0 20 16" aria-hidden className="h-4 w-5 shrink-0 fill-[#6cc4f7]">
      <path d="M1.800 1h5.400l1.800 2h9.200A1.300 1.300 0 0 1 19.500 4.300v9.400a1.300 1.300 0 0 1-1.300 1.300H1.800A1.300 1.300 0 0 1 .5 13.700V2.300A1.300 1.300 0 0 1 1.800 1z" />
    </svg>
  );
}

function PageIcon() {
  return (
    <svg viewBox="0 0 20 16" aria-hidden className="h-4 w-5 shrink-0">
      <path d="M5 .5h7l3.500 3.500v11.500H5z" className="fill-white" />
      <path d="M7 6h6.500M7 8.500h6.500M7 11h4.500" className="stroke-[#8b9498]" />
    </svg>
  );
}

/** The list of the Files tab and an editor below it, in step with the scene. */
function FileBrowser() {
  const unfolded = useYard((yard) => yard.progress.files >= filesSteps.unfold, false);
  const reading = useYard((yard) => yard.progress.files >= filesSteps.read, false);
  const saved = useYard((yard) => yard.progress.files >= filesSteps.save, false);
  const typed = useYard((yard) => typedLetters(yard.progress.files), 0);
  const size = saved ? configFile.size + configFile.added.length + 1 : configFile.size;
  const row = "flex h-8 items-center gap-2 px-3 lg:h-9";

  return (
    <div className="mt-4 overflow-hidden rounded-[8px] bg-night text-sm text-white lg:mt-6" aria-label="The files of the RabbitMQ container" role="group">
      <p className={`${row} border-b border-night-line text-night-soft`}>/etc/rabbitmq</p>
      <ul>
        <li className={row}>
          <svg viewBox="0 0 8 8" aria-hidden className={`size-2.5 fill-none stroke-night-soft stroke-[1.500] transition-transform duration-200 ${unfolded ? "rotate-90" : ""}`}>
            <path d="M2.500 1 5.500 4 2.500 7" />
          </svg>
          <FolderIcon />
          {configFile.folder}
          {saved && <Dot />}
        </li>
        <li className={`${row} step pl-10 ${reading ? "bg-[#343e46]" : ""} ${unfolded ? "opacity-100" : "opacity-0 still:opacity-100"}`}>
          <PageIcon />
          <span className="truncate">{configFile.name}</span>
          {saved && <Dot />}
          <span className="ml-auto tabular-nums text-night-soft">{size} bytes</span>
        </li>
        <li className={`${row} pl-7.5`}>
          <PageIcon />
          enabled_plugins
          <span className="ml-auto tabular-nums text-night-soft">43 bytes</span>
        </li>
      </ul>
      <div className="hidden border-t border-night-line bg-[#101417] px-3 py-3 font-mono text-[0.8125rem] leading-6 lg:block">
        {configFile.lines.map((line, index) => (
          <div key={index} className={`min-h-6 whitespace-pre ${line.startsWith("#") ? "text-night-soft" : ""}`}>
            {line}
          </div>
        ))}
        <div className="min-h-6 whitespace-pre text-[#ffe07a]">{configFile.added.slice(0, typed)}</div>
      </div>
    </div>
  );
}

function Dot() {
  return (
    <span className="size-2 shrink-0 rounded-full bg-[#f39a2b]">
      <span className="sr-only">Changed since the image was built</span>
    </span>
  );
}

export function Files() {
  return (
    <ChapterFrame chapter="files" alt="An orange container with its long wall open. A config file has come out of a folder inside and shows a new line">
      <h2>{files.title}</h2>
      <p className="mt-2.5 text-[0.9375rem] leading-[1.42] text-soft lg:mt-5 lg:text-lg lg:leading-normal">{files.body}</p>
      <FileBrowser />
      <p className="mt-5 hidden text-[0.9375rem] text-soft lg:block still:block">{files.more}</p>
    </ChapterFrame>
  );
}
