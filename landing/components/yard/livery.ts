import * as THREE from "three";
import { marks } from "@/lib/marks";
import type { Service } from "@/lib/stack";

function canvas(width: number, height: number) {
  const element = document.createElement("canvas");
  element.width = width;
  element.height = height;
  const context = element.getContext("2d");
  if (!context) throw new Error("A 2D canvas is not available.");
  return { element, context };
}

function texture(element: HTMLCanvasElement) {
  const result = new THREE.CanvasTexture(element);
  result.anisotropy = 8;
  return result;
}

function fit(context: CanvasRenderingContext2D, text: string, font: (size: number) => string, size: number, width: number) {
  let current = size;
  context.font = font(current);
  while (context.measureText(text).width > width && current > 12) {
    current -= 2;
    context.font = font(current);
  }
}

/** White on black: the shader paints the wall white wherever this is bright. */
export function liveryTexture(service: Service, display: string, mono: string) {
  const { element, context: c } = canvas(1024, 440);
  c.fillStyle = "#000";
  c.fillRect(0, 0, 1024, 440);
  c.fillStyle = "#fff";

  c.save();
  c.translate(50, 44);
  c.scale(5.8, 5.8);
  c.fill(new Path2D(marks[service.id]), "evenodd");
  c.restore();

  c.textBaseline = "alphabetic";
  c.textAlign = "right";
  c.font = `700 96px ${display}`;
  c.fillText(service.port, 846, 136);

  c.textAlign = "left";
  c.fontStretch = "expanded";
  fit(c, service.id, (size) => `800 ${size}px ${display}`, 166, 924);
  c.fillText(service.id, 46, 326);
  c.fontStretch = "normal";
  fit(c, service.image, (size) => `600 ${size}px ${mono}`, 46, 924);
  c.fillText(service.image, 50, 396);
  return texture(element);
}

export function labelTexture(text: string, font: string, aspect: number) {
  const height = 96;
  const { element, context: c } = canvas(Math.round(height * aspect), height);
  c.fillStyle = "#fff";
  c.font = `650 58px ${font}`;
  c.textBaseline = "middle";
  c.fillText(text, 26, height / 2 + 3);
  const result = texture(element);
  result.colorSpace = THREE.SRGBColorSpace;
  return result;
}

const paper = { width: 720, height: 560 };

/** A page of the config file, with the new line as far as it is typed. */
export class PaperTexture {
  readonly texture: THREE.CanvasTexture;
  private readonly surface = canvas(paper.width, paper.height);
  private drawn = "";

  constructor(private readonly display: string, private readonly mono: string) {
    this.texture = texture(this.surface.element);
    this.texture.colorSpace = THREE.SRGBColorSpace;
  }

  draw(name: string, lines: string[], added: string, isSaved: boolean) {
    const key = `${added}|${isSaved}`;
    if (key === this.drawn) return;
    this.drawn = key;
    const c = this.surface.context;
    c.fillStyle = "#fbfbf8";
    c.fillRect(0, 0, paper.width, paper.height);
    c.fillStyle = "#e4e7e6";
    c.fillRect(0, 0, paper.width, 84);
    c.fillStyle = "#14181b";
    c.font = `700 38px ${this.display}`;
    c.textBaseline = "middle";
    c.fillText(name, 36, 44);
    if (isSaved) {
      c.fillStyle = "#ef8a17";
      c.beginPath();
      c.arc(paper.width - 48, 43, 15, 0, Math.PI * 2);
      c.fill();
    }
    c.font = `500 35px ${this.mono}`;
    const line = (index: number) => 142 + index * 66;
    lines.forEach((text, index) => {
      c.fillStyle = text.startsWith("#") ? "#7a8488" : "#14181b";
      c.fillText(text, 36, line(index));
    });
    if (added) {
      const y = line(lines.length);
      c.fillStyle = "#ffe48a";
      c.fillRect(24, y - 30, paper.width - 48, 58);
      c.fillStyle = "#14181b";
      c.fillText(added, 36, y);
      if (!isSaved) c.fillRect(40 + c.measureText(added).width, y - 24, 4, 46);
    }
    this.texture.needsUpdate = true;
  }
}

export function tagTexture(text: string, font: string) {
  const { element, context: c } = canvas(512, 128);
  c.fillStyle = "#0b3f66";
  c.font = `700 64px ${font}`;
  c.textBaseline = "middle";
  c.textAlign = "center";
  c.fillText(text, 256, 68, 480);
  const result = texture(element);
  result.colorSpace = THREE.SRGBColorSpace;
  return result;
}

export function glowTexture() {
  const { element, context: c } = canvas(128, 128);
  const light = c.createRadialGradient(64, 64, 0, 64, 64, 64);
  light.addColorStop(0, "rgb(255 255 255 / 0.9)");
  light.addColorStop(0.2, "rgb(255 255 255 / 0.35)");
  light.addColorStop(1, "rgb(255 255 255 / 0)");
  c.fillStyle = light;
  c.fillRect(0, 0, 128, 128);
  return texture(element);
}
