import { Compare } from "@/components/sections/Compare";
import { Compose } from "@/components/sections/Compose";
import { Download } from "@/components/sections/Download";
import { Files } from "@/components/sections/Files";
import { Hero } from "@/components/sections/Hero";
import { Kernels } from "@/components/sections/Kernels";
import { Logs } from "@/components/sections/Logs";
import { Migration } from "@/components/sections/Migration";
import { Questions } from "@/components/sections/Questions";
import { Restart } from "@/components/sections/Restart";
import { Screens } from "@/components/sections/Screens";
import { StructuredData } from "@/components/StructuredData";
import { YardStage } from "@/components/yard/YardStage";

export default function Home() {
  return (
    <>
      <StructuredData />
      <YardStage>
        <Hero />
        <Compose />
        <Kernels />
        <Files />
        <Restart />
        <Migration />
      </YardStage>
      <Screens />
      <Logs />
      <Compare />
      <Questions />
      <Download />
    </>
  );
}
