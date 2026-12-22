"use client";

import { useEffect, useRef, type ReactNode } from "react";
import { site } from "@/lib/content";
import { clamp01, ramp } from "@/lib/story";

const vertex = "attribute vec2 place; void main() { gl_Position = vec4(place, 0.0, 1.0); }";

/** Two painted container doors that slide apart, lit by a lamp that follows the pointer. */
const fragment = `
  precision highp float;
  uniform vec2 uSize; uniform vec2 uLight; uniform float uScale; uniform float uOpen; uniform sampler2D uLettering;
  float hash(vec2 p) { return fract(sin(dot(p, vec2(41.3, 289.1))) * 43758.5453); }
  void main() {
    vec2 screen = vec2(gl_FragCoord.x, uSize.y - gl_FragCoord.y) / uScale;
    vec2 size = uSize / uScale;
    float middle = size.x * 0.5;
    float side = screen.x < middle ? -1.0 : 1.0;
    vec2 p = vec2(screen.x - side * uOpen * middle * 1.02, screen.y);
    float fromSeam = (p.x - middle) * side;
    if (fromSeam < 0.0) { gl_FragColor = vec4(0.0); return; }

    float pitch = clamp(size.x / 13.0, 58.0, 112.0);
    float t = fract((p.x - middle) / pitch + 0.2);
    float soft = 0.014;
    float falling = smoothstep(0.40 - soft, 0.40 + soft, t) - smoothstep(0.52 - soft, 0.52 + soft, t);
    float rising = smoothstep(0.88 - soft, 0.88 + soft, t) - smoothstep(1.0 - soft, 1.0, t);
    float groove = clamp((t - 0.40) / 0.12, 0.0, 1.0) - clamp((t - 0.88) / 0.12, 0.0, 1.0);
    float rail = 30.0;
    float edge = min(min(p.y, size.y - p.y), fromSeam + 6.0);
    float onWall = step(rail, edge);
    float slope = (falling - rising) * 1.15 * onWall;
    vec3 normal = normalize(vec3(slope, 0.0, 1.0));
    vec3 paint = vec3(0.012, 0.07, 0.47);
    float ink = texture2D(uLettering, vec2(p.x / size.x, p.y / size.y)).r * onWall;
    paint = mix(paint, vec3(0.86, 0.9, 0.96), ink * 0.94);
    float gloss = 60.0;

    float first = clamp(size.x * 0.045, 26.0, 62.0);
    float rod = min(abs(fromSeam - first), abs(fromSeam - first * 2.7));
    float turned = (abs(fromSeam - first) < abs(fromSeam - first * 2.7) ? fromSeam - first : fromSeam - first * 2.7) * side;
    float radius = clamp(size.x * 0.006, 4.0, 8.0);
    float isRod = 1.0 - smoothstep(radius - 0.7, radius + 0.7, rod);
    float handle = step(abs(p.y - size.y * 0.56), radius * 1.1) * step(first, fromSeam) * step(fromSeam, first * 2.7);
    float clampBar = step(abs(abs(p.y - size.y * 0.5) - size.y * 0.33), radius * 1.6) * step(rod, radius * 2.4);
    float isSteel = max(isRod, max(handle, clampBar));
    float dropped = exp(-max(0.0, abs(turned + radius * 0.8) - radius) / 7.0) * (1.0 - isSteel);
    if (isSteel > 0.5) {
      float bend = isRod > 0.5 ? clamp(turned / radius, -0.96, 0.96) : 0.0;
      normal = normalize(vec3(bend, 0.0, sqrt(1.0 - bend * bend)));
      paint = vec3(0.30, 0.34, 0.40);
      gloss = 26.0;
    }

    vec3 lamp = vec3(uLight * size, 300.0) - vec3(screen, -groove * 22.0);
    float reach = length(lamp);
    vec3 toLamp = lamp / reach;
    vec3 sky = normalize(vec3(-0.6, -0.55, 0.62));
    float fall = 1.0 / (1.0 + pow(reach / 560.0, 2.0));
    float glint = pow(max(dot(normal, normalize(toLamp + vec3(0.0, 0.0, 1.0))), 0.0), gloss);
    vec3 color = paint * (0.4 + 0.75 * max(dot(normal, sky), 0.0) + 1.15 * fall * max(dot(normal, toLamp), 0.0));
    color += vec3(0.45, 0.62, 1.0) * glint * fall * (isSteel > 0.5 ? 0.35 : 0.16);
    color *= 1.0 - 0.2 * groove * onWall * (1.0 - isSteel);
    color *= 1.0 - 0.45 * dropped;
    color *= 1.0 - 0.6 * exp(-abs(edge - rail) / 7.0) * onWall * (1.0 - isSteel);
    color *= 1.0 - 0.75 * exp(-fromSeam / 5.0);
    color *= 1.0 + 0.012 * (hash(gl_FragCoord.xy) - 0.5);
    gl_FragColor = vec4(pow(color, vec3(1.0 / 2.2)), 1.0);
  }`;

function build(gl: WebGLRenderingContext) {
  const program = gl.createProgram();
  for (const [type, source] of [[gl.VERTEX_SHADER, vertex], [gl.FRAGMENT_SHADER, fragment]] as const) {
    const shader = gl.createShader(type);
    if (!shader) return null;
    gl.shaderSource(shader, source);
    gl.compileShader(shader);
    gl.attachShader(program, shader);
  }
  gl.linkProgram(program);
  return gl.getProgramParameter(program, gl.LINK_STATUS) ? program : null;
}

/** One word on each door, as large as it fits. */
function lettering(width: number, height: number, font: string) {
  const canvas = document.createElement("canvas");
  canvas.width = width;
  canvas.height = height;
  const c = canvas.getContext("2d");
  if (!c) return canvas;
  c.fillStyle = "#000";
  c.fillRect(0, 0, width, height);
  c.fillStyle = "#fff";
  c.textAlign = "center";
  c.fontStretch = "expanded";
  const [first, second] = site.name.split(" ");
  c.font = `800 100px ${font}`;
  if (height > width * 1.1) {
    // A narrow door carries its word upright, as containers do.
    const tall = Math.min((100 * height * 0.52) / c.measureText(first).width, width * 0.17);
    c.font = `800 ${tall}px ${font}`;
    c.textBaseline = "middle";
    for (const [word, at] of [[first, 0.15], [second, 0.85]] as const) {
      c.save();
      c.translate(width * at, height * 0.53);
      c.rotate(-Math.PI / 2);
      c.fillText(word, 0, 0);
      c.restore();
    }
    return canvas;
  }
  const size = (100 * width * 0.25) / Math.max(c.measureText(first).width, c.measureText(second).width);
  c.font = `800 ${size}px ${font}`;
  c.fillText(first, width * 0.19, height * 0.5);
  c.fillText(second, width * 0.81, height * 0.5);
  c.font = `700 ${size * 0.32}px ${font}`;
  c.fillText(site.version, width * 0.81, height * 0.5 + size * 0.62);
  return canvas;
}

/** The download lies behind the doors. Without WebGL or with Reduce Motion on, they stand open. */
export function Doors({ children }: { children: ReactNode }) {
  const section = useRef<HTMLElement>(null);
  const canvas = useRef<HTMLCanvasElement>(null);

  useEffect(() => {
    const root = section.current;
    const surface = canvas.current;
    if (!root || !surface || window.matchMedia("(prefers-reduced-motion: reduce)").matches) return;
    const gl = surface.getContext("webgl", { antialias: false, premultipliedAlpha: true });
    const program = gl && build(gl);
    if (!gl || !program) return;
    gl.useProgram(program);
    gl.bindBuffer(gl.ARRAY_BUFFER, gl.createBuffer());
    gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 3, -1, -1, 3]), gl.STATIC_DRAW);
    const place = gl.getAttribLocation(program, "place");
    gl.enableVertexAttribArray(place);
    gl.vertexAttribPointer(place, 2, gl.FLOAT, false, 0, 0);
    gl.bindTexture(gl.TEXTURE_2D, gl.createTexture());
    for (const [name, value] of [[gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE], [gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE], [gl.TEXTURE_MIN_FILTER, gl.LINEAR]] as const) gl.texParameteri(gl.TEXTURE_2D, name, value);
    const uniform = (name: string) => gl.getUniformLocation(program, name);
    const [uSize, uLight, uScale, uOpen] = [uniform("uSize"), uniform("uLight"), uniform("uScale"), uniform("uOpen")];

    const now = { x: 0.3, y: 0.3, open: 0 };
    const aim = { x: 0.3, y: 0.3, open: 0 };
    let frame = 0;
    let isNear = false;
    let isGone = false;
    const draw = () => {
      frame = 0;
      for (const key of ["x", "y", "open"] as const) now[key] += (aim[key] - now[key]) * (key === "open" ? 0.22 : 0.12);
      gl.uniform2f(uLight, now.x, now.y);
      gl.uniform1f(uOpen, now.open);
      gl.drawArrays(gl.TRIANGLES, 0, 3);
      root.style.setProperty("--open", now.open.toFixed(4));
      if (Math.abs(aim.x - now.x) + Math.abs(aim.y - now.y) + Math.abs(aim.open - now.open) > 0.0008) wake();
    };
    const wake = () => {
      if (isNear) frame ||= requestAnimationFrame(draw);
    };
    const onScroll = () => {
      if (!isNear) return;
      const { top, height } = root.getBoundingClientRect();
      const progress = clamp01(-top / Math.max(1, height - window.innerHeight));
      aim.open = ramp(progress, 0.1, 0.82);
      if (window.matchMedia("(pointer: coarse)").matches) aim.x = 0.15 + progress * 0.7;
      wake();
    };
    const font = getComputedStyle(document.documentElement).getPropertyValue("--font-archivo").trim();
    const resize = () => {
      const scale = Math.min(window.devicePixelRatio, 1.5);
      surface.width = Math.round(surface.clientWidth * scale);
      surface.height = Math.round(surface.clientHeight * scale);
      gl.viewport(0, 0, surface.width, surface.height);
      gl.uniform2f(uSize, surface.width, surface.height);
      gl.uniform1f(uScale, scale);
      gl.texImage2D(gl.TEXTURE_2D, 0, gl.LUMINANCE, gl.LUMINANCE, gl.UNSIGNED_BYTE, lettering(surface.width, surface.height, font));
      onScroll();
      wake();
    };
    const onPointer = (event: PointerEvent) => {
      if (event.pointerType === "touch") return;
      const area = surface.getBoundingClientRect();
      aim.x = (event.clientX - area.left) / area.width;
      aim.y = (event.clientY - area.top) / area.height;
      wake();
    };
    root.dataset.doors = "";
    const sizes = new ResizeObserver(resize);
    const views = new IntersectionObserver(
      ([entry]) => {
        isNear = entry.isIntersecting;
        onScroll();
        wake();
      },
      { rootMargin: "50% 0%" }
    );
    const onFont = () => {
      if (!isGone) resize();
    };
    document.fonts.load(`800 40px ${font}`).then(onFont, onFont);
    sizes.observe(surface);
    views.observe(root);
    window.addEventListener("scroll", onScroll, { passive: true });
    root.addEventListener("pointermove", onPointer);
    return () => {
      isGone = true;
      cancelAnimationFrame(frame);
      sizes.disconnect();
      views.disconnect();
      window.removeEventListener("scroll", onScroll);
      root.removeEventListener("pointermove", onPointer);
      delete root.dataset.doors;
      root.style.removeProperty("--open");
      gl.deleteProgram(program);
    };
  }, []);

  return (
    <section ref={section} className="doors relative">
      <div id="download" className="doors-anchor absolute" />
      <div className="doors-room overflow-clip text-white">
        <div className="doors-content h-full">{children}</div>
        <canvas ref={canvas} aria-hidden className="doors-canvas pointer-events-none absolute inset-0 size-full" />
      </div>
    </section>
  );
}
