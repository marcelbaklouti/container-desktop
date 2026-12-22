import { ImageResponse } from "next/og";
import { readFile } from "node:fs/promises";
import { join } from "node:path";
import { hero, site } from "@/lib/content";

export const alt = `${site.name}: ${site.tagline}`;
export const size = { width: 1200, height: 630 };
export const contentType = "image/png";

async function picture(path: string) {
  const data = await readFile(join(process.cwd(), path));
  return `data:image/png;base64,${data.toString("base64")}`;
}

export default async function OpengraphImage() {
  const [icon, scene] = await Promise.all([picture("app/icon.png"), picture("app/share-scene.png")]);

  return new ImageResponse(
    (
      <div style={{ width: "100%", height: "100%", display: "flex", alignItems: "center", background: "#e8eae6", color: "#14181b" }}>
        <div style={{ display: "flex", flexDirection: "column", width: 560, paddingLeft: 64 }}>
          <div style={{ display: "flex", alignItems: "center", gap: 18, fontSize: 32, fontWeight: 700 }}>
            { }
            <img src={icon} width={72} height={72} alt="" />
            {site.name}
          </div>
          <div style={{ marginTop: 40, fontSize: 64, fontWeight: 700, lineHeight: 1.04, letterSpacing: -2.5 }}>{hero.title}</div>
          <div style={{ marginTop: 32, fontSize: 28, color: "#4d565b" }}>Free and open source</div>
        </div>
        { }
        <img src={scene} width={600} alt="" style={{ marginLeft: 16 }} />
      </div>
    ),
    { ...size },
  );
}
