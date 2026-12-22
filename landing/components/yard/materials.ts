import * as THREE from "three";
import { box, sideRibs } from "./geometry";

export type PaintUniforms = {
  uPaint: { value: THREE.Color };
  uLivery: { value: THREE.Texture };
  /** How much of the container stands, from the floor up. */
  uBuild: { value: number };
  /** 1 while running, 0 when stopped. */
  uOn: { value: number };
  uLamp: { value: THREE.Color };
  uLift: { value: number };
  uOpen: { value: number };
  /** How strongly the lamp lights the wall around it. */
  uGlow: { value: number };
};

const height = box.height.toFixed(3);
const length = box.length.toFixed(3);
const half = (box.length / 2).toFixed(3);
const openWall = { z: (box.width / 2 - 0.09).toFixed(3), x: (box.length / 2 - 0.36).toFixed(3) };
const lampAt = [box.length / 2 - 0.2, box.height - 0.2, box.width / 2].map((value) => value.toFixed(3)).join(", ");
const wall = { width: (box.length - 0.14).toFixed(3), height: (box.height - 0.14).toFixed(3) };

/** Painted steel: ribs darken in their grooves, the livery follows them, and the wall is built from the floor up. */
export function paintMaterial(uniforms: PaintUniforms) {
  const material = new THREE.MeshStandardMaterial({ side: THREE.DoubleSide, roughness: 0.5, metalness: 0 });
  material.onBeforeCompile = (shader) => {
    Object.assign(shader.uniforms, uniforms);
    shader.vertexShader = shader.vertexShader
      .replace("#include <common>", "#include <common>\nattribute float part;\nvarying float vPart;\nvarying vec3 vLocal;\nvarying vec3 vFacing;")
      .replace("#include <begin_vertex>", "#include <begin_vertex>\nvPart = part;\nvLocal = position;\nvFacing = normal;");
    shader.fragmentShader = shader.fragmentShader
      .replace(
        "#include <common>",
        `#include <common>
        uniform vec3 uPaint; uniform sampler2D uLivery; uniform float uBuild; uniform float uOn; uniform vec3 uLamp; uniform float uLift; uniform float uOpen; uniform float uGlow;
        varying float vPart; varying vec3 vLocal; varying vec3 vFacing;
        float hash(vec2 p) { return fract(sin(dot(p, vec2(41.3, 289.1))) * 43758.5453); }
        float grain(vec2 p) {
          vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
          return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
        }`
      )
      .replace(
        "#include <color_fragment>",
        `#include <color_fragment>
        float edge = uBuild * (${height} + 0.16);
        float front = vLocal.y + 0.03 * grain(vLocal.xz * 5.0 + vLocal.yy);
        if (uBuild < 0.999 && front > edge) discard;
        float isPanel = 1.0 - step(0.5, vPart);
        float isDoorWall = isPanel * step(${openWall.z}, vLocal.z) * step(abs(vFacing.x), 0.95) * step(abs(vFacing.y), 0.5) * step(vLocal.x, ${openWall.x});
        float curtain = (vLocal.x + ${half}) / ${length} + 0.02 * grain(vLocal.yy * 7.0) + 0.04;
        float opened = uOpen * 1.12;
        if (isDoorWall > 0.5 && uOpen > 0.002 && curtain < opened) discard;
        float isFrame = step(0.5, vPart) - step(1.5, vPart);
        float isSteel = step(1.5, vPart) - step(2.5, vPart);
        float isLamp = step(2.5, vPart);
        float grey = dot(uPaint, vec3(0.3, 0.59, 0.11));
        vec3 paint = mix(mix(vec3(grey), uPaint, 0.1) * 0.5 + 0.2, uPaint, uOn);
        paint *= 0.95 + 0.1 * grain(vec2(vLocal.x * 3.0 + vLocal.z * 3.0, vLocal.y * 1.2));
        float sideways = step(0.3, abs(vFacing.z)) * step(abs(vFacing.y), 0.5);
        float groove = clamp((${(box.width / 2 - 0.028).toFixed(3)} - abs(vLocal.z)) / ${sideRibs.toFixed(3)}, 0.0, 1.0) * sideways;
        vec2 at = vec2(vLocal.x * sign(vFacing.z) / ${wall.width} + 0.5, (vLocal.y - 0.07) / ${wall.height});
        float ink = texture2D(uLivery, at).r * sideways * isPanel * (gl_FrontFacing ? 1.0 : 0.0);
        paint = mix(paint, vec3(0.94), ink * mix(0.62, 0.96, uOn));
        paint *= 1.0 - 0.24 * groove * isPanel;
        paint *= mix(0.78, 1.0, smoothstep(0.0, 0.4, vLocal.y)) * (gl_FrontFacing ? 1.0 : 0.72);
        diffuseColor.rgb = paint * isPanel + paint * 0.86 * isFrame + vec3(0.13, 0.14, 0.15) * isSteel + vec3(0.02) * isLamp;`
      )
      .replace(
        "#include <metalnessmap_fragment>",
        "#include <metalnessmap_fragment>\nroughnessFactor = mix(roughnessFactor, 0.42, isSteel);\nmetalnessFactor = 0.55 * isSteel;"
      )
      .replace(
        "#include <emissivemap_fragment>",
        `#include <emissivemap_fragment>
        float seam = smoothstep(0.16, 0.0, edge - front) * (1.0 - step(0.999, uBuild));
        totalEmissiveRadiance += mix(uPaint, vec3(1.0), 0.55) * seam * 0.9;
        float slit = isDoorWall * smoothstep(0.05, 0.0, curtain - opened) * step(0.002, uOpen) * step(uOpen, 0.985);
        totalEmissiveRadiance += mix(uPaint, vec3(1.0), 0.6) * slit * 1.4;
        vec3 toLamp = vLocal - vec3(${lampAt});
        totalEmissiveRadiance += uLamp * (diffuseColor.rgb * 0.7 + 0.12) * exp(-dot(toLamp, toLamp) * 8.0) * uGlow * (gl_FrontFacing ? 1.0 : 0.0);
        totalEmissiveRadiance += uLamp * isLamp + uPaint * uLift * 0.12 * isPanel;`
      );
  };
  material.customProgramCacheKey = () => "painted-container";
  return material;
}

/** Shadows are built from the floor up as well. */
export function paintDepthMaterial(uniforms: PaintUniforms) {
  const material = new THREE.MeshDepthMaterial({ side: THREE.DoubleSide });
  material.onBeforeCompile = (shader) => {
    shader.uniforms.uBuild = uniforms.uBuild;
    shader.uniforms.uOpen = uniforms.uOpen;
    shader.vertexShader = shader.vertexShader
      .replace("#include <common>", "#include <common>\nvarying vec3 vSpot;")
      .replace("#include <begin_vertex>", "#include <begin_vertex>\nvSpot = position;");
    shader.fragmentShader = shader.fragmentShader
      .replace("#include <common>", "#include <common>\nuniform float uBuild; uniform float uOpen;\nvarying vec3 vSpot;")
      .replace("#include <clipping_planes_fragment>", `#include <clipping_planes_fragment>
        if (uBuild < 0.999 && vSpot.y > uBuild * (${height} + 0.16)) discard;
        if (uOpen > 0.002 && vSpot.z > ${openWall.z} && vSpot.y > 0.08 && vSpot.y < ${height} - 0.08 && (vSpot.x + ${half}) / ${length} < uOpen) discard;`);
  };
  material.customProgramCacheKey = () => "painted-container-shadow";
  return material;
}

/** The thin glass around a virtual machine: clear in the middle, visible at its edges. */
export function glassMaterial(size: THREE.Vector3) {
  return new THREE.ShaderMaterial({
    transparent: true,
    depthWrite: false,
    side: THREE.DoubleSide,
    uniforms: { uSize: { value: size }, uAmount: { value: 0 }, uLid: { value: 1 }, uTint: { value: new THREE.Color("#1d4d7a") } },
    vertexShader: `
      varying vec3 vLocal; varying vec3 vFacing; varying vec3 vNormalView; varying vec3 vView;
      void main() {
        vLocal = position; vFacing = normal;
        vec4 seen = modelViewMatrix * vec4(position, 1.0);
        vNormalView = normalMatrix * normal; vView = -seen.xyz;
        gl_Position = projectionMatrix * seen;
      }`,
    fragmentShader: `
      uniform vec3 uSize; uniform float uAmount; uniform float uLid; uniform vec3 uTint;
      varying vec3 vLocal; varying vec3 vFacing; varying vec3 vNormalView; varying vec3 vView;
      void main() {
        vec3 fromEdge = vec3(uSize.x * 0.5 - abs(vLocal.x), min(vLocal.y, uSize.y - vLocal.y), uSize.z * 0.5 - abs(vLocal.z));
        fromEdge += abs(vFacing) * 10.0;
        float near = min(fromEdge.x, min(fromEdge.y, fromEdge.z));
        float line = 1.0 - smoothstep(0.008, 0.022, near);
        float soft = 1.0 - smoothstep(0.0, 0.3, near);
        float grazing = pow(1.0 - abs(dot(normalize(vNormalView), normalize(vView))), 3.0);
        float alpha = (0.035 + 0.6 * line + 0.1 * soft + 0.18 * grazing) * uAmount;
        // The walls slide up around the container. The lid closes once they are higher than it.
        alpha *= mix(1.0, uLid, step(0.5, vFacing.y));
        gl_FragColor = vec4(uTint, alpha);
      }`,
  });
}

export const maxFootprints = 12;

/** Contact shade, bay markings and network cables, all drawn on the ground in one pass. */
export function groundMaterial() {
  return new THREE.ShaderMaterial({
    transparent: true,
    depthWrite: false,
    uniforms: {
      uPlaces: { value: Array.from({ length: maxFootprints }, () => new THREE.Vector4(0, 0, 0, 0)) },
      uShapes: { value: Array.from({ length: maxFootprints }, () => new THREE.Vector4(0, 0, 0, 0)) },
      uNetwork: { value: 0 },
      uTime: { value: 0 },
      uColumns: { value: 1 },
      uRow: { value: 1 },
      uInk: { value: new THREE.Color() },
      uShadeStrength: { value: 0.42 },
      uPool: { value: 0 },
    },
    vertexShader: `
      varying vec2 vPlace;
      void main() { vec4 world = modelMatrix * vec4(position, 1.0); vPlace = world.xz; gl_Position = projectionMatrix * viewMatrix * world; }`,
    fragmentShader: `
      #define COUNT ${maxFootprints}
      uniform vec4 uPlaces[COUNT]; // x, z, turn, shade
      uniform vec4 uShapes[COUNT]; // half length, half width, markings, height
      uniform float uNetwork; uniform float uTime; uniform float uColumns; uniform float uRow;
      uniform vec3 uInk; uniform float uShadeStrength; uniform float uPool;
      varying vec2 vPlace;
      float rectangle(vec2 p, vec2 half_) { vec2 d = abs(p) - half_; return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0); }
      float cable(vec2 p, vec2 a, vec2 b, float phase, out float pulse) {
        vec2 ab = b - a; float t = clamp(dot(p - a, ab) / dot(ab, ab), 0.0, 1.0);
        float d = length(p - a - ab * t); float w = fwidth(d);
        float drawn = step(t, uNetwork * 1.02);
        float head = fract(uTime * 0.42 + phase);
        pulse = smoothstep(0.085, 0.045, d) * smoothstep(0.075, 0.03, abs(t - head)) * drawn * step(0.99, uNetwork);
        return (1.0 - smoothstep(0.022, 0.022 + w, d)) * drawn;
      }
      void main() {
        float shade = 0.0; float mark = 0.0;
        for (int i = 0; i < COUNT; i++) {
          vec4 place = uPlaces[i]; vec4 shape = uShapes[i];
          if (place.w < 0.002 && shape.z < 0.002) continue;
          vec2 q = vPlace - place.xy; float c = cos(place.z), s = sin(place.z);
          q = mat2(c, s, -s, c) * q;
          float d = rectangle(q, shape.xy);
          float reach = 0.24 + shape.w * 0.5;
          shade = max(shade, place.w * exp(-max(d, 0.0) / reach) * uShadeStrength);
          float w = fwidth(d);
          float line = 1.0 - smoothstep(0.012, 0.012 + w, abs(d - 0.26));
          vec2 corner = abs(q) - shape.xy + 0.34;
          mark = max(mark, line * step(0.0, min(corner.x, corner.y)) * shape.z);
        }
        float x = uColumns, r = uRow; float p1, p2, p3, p4, p5;
        float backend = cable(vPlace, vec2(-x, r), vec2(x, r), 0.0, p1);
        backend = max(backend, cable(vPlace, vec2(x, r), vec2(x, 0.0), 0.3, p2));
        backend = max(backend, cable(vPlace, vec2(x, 0.0), vec2(-x, 0.0), 0.6, p3));
        backend = max(backend, cable(vPlace, vec2(-x, 0.0), vec2(-x, r), 0.8, p4));
        float frontend = cable(vPlace, vec2(-x, -r), vec2(x, -r), 0.5, p5);
        float on = step(0.001, uNetwork);
        float pool = uPool * exp(-dot(vPlace, vPlace) / 34.0);
        float alpha = pool + shade * (1.0 - pool);
        vec4 color = vec4(mix(vec3(0.30, 0.38, 0.46), vec3(0.01, 0.015, 0.02), shade / max(alpha, 0.001)), alpha);
        color = mix(color, vec4(uInk, 0.6), mark);
        color = mix(color, vec4(mix(vec3(0.05, 0.25, 0.75), vec3(0.2, 0.5, 1.0), step(0.001, uPool)), 1.0), backend * on);
        color = mix(color, vec4(mix(vec3(0.02, 0.45, 0.38), vec3(0.1, 0.75, 0.6), step(0.001, uPool)), 1.0), frontend * on);
        color = mix(color, vec4(1.0), max(max(max(p1, p2), max(p3, p4)), p5) * on);
        gl_FragColor = color;
        #include <colorspace_fragment>
      }`,
  });
}
