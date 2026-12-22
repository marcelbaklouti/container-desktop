import * as THREE from "three";
import { RoundedBoxGeometry } from "three/examples/jsm/geometries/RoundedBoxGeometry.js";
import { mergeGeometries } from "three/examples/jsm/utils/BufferGeometryUtils.js";

export const box = { length: 2.6, height: 1.2, width: 1.2 };
export const plinth = { length: 3.1, height: 0.3, width: 1.7 };

/** Shallow on the long sides, so the lettering stays readable from an angle. */
export const sideRibs = 0.02;

/** Read by the shader to tell paint from frame, steel, and the status lamp. */
const part = { panel: 0, frame: 1, steel: 2, lamp: 3 };

function tag(geometry: THREE.BufferGeometry, value: number) {
  const plain = geometry.index ? geometry.toNonIndexed() : geometry;
  plain.deleteAttribute("uv");
  const count = plain.getAttribute("position").count;
  plain.setAttribute("part", new THREE.BufferAttribute(new Float32Array(count).fill(value), 1));
  return plain;
}

/** A sheet of trapezoid ribs in the XY plane that faces +Z, like the wall of a shipping container. */
function corrugated(width: number, height: number, ribs: number, depth: number) {
  const pitch = width / ribs;
  const outline: [number, number][] = [];
  for (let rib = 0; rib < ribs; rib++) {
    const start = -width / 2 + rib * pitch;
    outline.push([start, 0], [start + pitch * 0.3, 0], [start + pitch * 0.45, -depth], [start + pitch * 0.85, -depth]);
  }
  outline.push([width / 2, 0]);
  const positions: number[] = [];
  for (let i = 0; i < outline.length - 1; i++) {
    const [x0, z0] = outline[i];
    const [x1, z1] = outline[i + 1];
    const low = -height / 2;
    const high = height / 2;
    positions.push(x0, low, z0, x1, low, z1, x1, high, z1, x0, low, z0, x1, high, z1, x0, high, z0);
  }
  const geometry = new THREE.BufferGeometry();
  geometry.setAttribute("position", new THREE.Float32BufferAttribute(positions, 3));
  geometry.computeVertexNormals();
  return geometry;
}

function bar(x: number, y: number, z: number, w: number, h: number, d: number, radius = 0.014) {
  return new RoundedBoxGeometry(w, h, d, 2, radius).translate(x, y, z);
}

/** One container, standing on y = 0. All six share this geometry. */
export function containerGeometry() {
  const { length: l, height: h, width: w } = box;
  const rail = 0.075;
  const inset = 0.028;
  const wallHeight = h - rail * 2 + 0.01;
  const parts: THREE.BufferGeometry[] = [];

  const side = corrugated(l - rail * 2 + 0.01, wallHeight, 19, sideRibs);
  parts.push(tag(side.clone().translate(0, h / 2, w / 2 - inset), part.panel));
  parts.push(tag(side.clone().rotateY(Math.PI).translate(0, h / 2, -w / 2 + inset), part.panel));
  parts.push(tag(corrugated(w - rail * 2 + 0.01, wallHeight, 8, 0.05).rotateY(-Math.PI / 2).translate(-l / 2 + inset, h / 2, 0), part.panel));
  parts.push(tag(corrugated(l - rail * 2 + 0.01, w - rail * 2 + 0.01, 13, 0.018).rotateX(-Math.PI / 2).translate(0, h - inset * 0.7, 0), part.panel));
  parts.push(tag(new THREE.PlaneGeometry(l - rail, w - rail).rotateX(Math.PI / 2).translate(0, 0.03, 0), part.steel));

  for (const z of [-1, 1]) {
    parts.push(tag(bar(0, rail / 2, z * (w / 2 - rail / 2), l - 0.1, rail, rail), part.frame));
    parts.push(tag(bar(0, h - rail / 2, z * (w / 2 - rail / 2), l - 0.1, rail, rail), part.frame));
    for (const x of [-1, 1]) {
      parts.push(tag(bar(x * (l / 2 - rail / 2), h / 2, z * (w / 2 - rail / 2), rail, h - 0.1, rail), part.frame));
      for (const y of [0.062, h - 0.062]) {
        parts.push(tag(bar(x * (l / 2 - 0.066), y, z * (w / 2 - 0.05), 0.15, 0.13, 0.115, 0.02), part.steel));
      }
    }
  }
  for (const x of [-1, 1]) {
    for (const y of [rail / 2, h - rail / 2]) {
      parts.push(tag(bar(x * (l / 2 - rail / 2), y, 0, rail, rail, w - 0.1), part.frame));
    }
  }

  const door = l / 2 - 0.035;
  for (const z of [-1, 1]) {
    parts.push(tag(bar(door - 0.012, h / 2, z * 0.262, 0.03, h - rail * 2, 0.512, 0.01), part.panel));
    for (const offset of [0.12, 0.38]) {
      parts.push(tag(new THREE.CylinderGeometry(0.014, 0.014, h - 0.1, 10).translate(door + 0.026, h / 2, z * offset), part.steel));
      for (const y of [0.24, h - 0.24]) {
        parts.push(tag(bar(door + 0.02, y, z * offset, 0.035, 0.05, 0.07, 0.008), part.steel));
      }
    }
    parts.push(tag(bar(door + 0.036, h * 0.42, z * 0.25, 0.018, 0.026, 0.27, 0.006), part.steel));
  }

  parts.push(tag(new THREE.CylinderGeometry(0.052, 0.052, 0.03, 24).rotateX(Math.PI / 2).translate(l / 2 - 0.2, h - 0.2, w / 2 + 0.004), part.lamp));

  const merged = mergeGeometries(parts);
  if (!merged) throw new Error("The container parts could not be merged.");
  return merged;
}

/** The outline a container shows before it is built. */
export function outlineGeometry() {
  const { length: l, height: h, width: w } = box;
  return new THREE.EdgesGeometry(new THREE.BoxGeometry(l, h, w).translate(0, h / 2, 0));
}

export function plinthGeometry() {
  const { length: l, height: h, width: w } = plinth;
  return new RoundedBoxGeometry(l, h, w, 3, 0.02).translate(0, -h / 2, 0);
}

export function shellGeometry(length: number, height: number, width: number) {
  return new THREE.BoxGeometry(length, height, width).translate(0, height / 2, 0);
}
