/**
 * Steps through the whole scroll and fails when something in the 3D scene passes through something else.
 * Run it after changing components/yard/poses.ts: npx tsx scripts/check-yard.ts
 */
import { box, plinth } from "../components/yard/geometry";
import { copyPose, migrationColumn, pagePlace, passage, pose, sharedGlassHeight, tierOf, volumePlace, volumeSize, type Pose } from "../components/yard/poses";
import { moving, services } from "../lib/stack";
import { chapters, type Chapter } from "../lib/yard";

type Solid = { name: string; x: number; z: number; turn: number; halfLength: number; halfWidth: number; low: number; high: number };

const slack = 0.012;
const steps = 400;
const problems = new Map<string, { from: string; to: string; depth: number }>();

function note(kind: string, moment: string, depth: number) {
  const known = problems.get(kind);
  problems.set(kind, { from: known?.from ?? moment, to: moment, depth: Math.max(known?.depth ?? 0, depth) });
}

/** How deep two upright boxes overlap, or 0. */
function overlap(a: Solid, b: Solid) {
  const height = Math.min(a.high, b.high) - Math.max(a.low, b.low);
  if (height <= slack) return 0;
  let least = height;
  for (const turn of [a.turn, a.turn + Math.PI / 2, b.turn, b.turn + Math.PI / 2]) {
    const axis = { x: Math.cos(turn), z: -Math.sin(turn) };
    const half = (solid: Solid) =>
      Math.abs(solid.halfLength * (Math.cos(solid.turn) * axis.x - Math.sin(solid.turn) * axis.z)) + Math.abs(solid.halfWidth * (Math.sin(solid.turn) * axis.x + Math.cos(solid.turn) * axis.z));
    const depth = half(a) + half(b) - Math.abs((a.x - b.x) * axis.x + (a.z - b.z) * axis.z);
    if (depth <= slack) return 0;
    least = Math.min(least, depth);
  }
  return least;
}

function solids(name: string, p: Pose): Solid[] {
  const result: Solid[] = [];
  if (p.build > 0.03) result.push({ name, x: p.x, z: p.z, turn: p.turn, halfLength: box.length / 2, halfWidth: box.width / 2, low: p.y, high: p.y + box.height * Math.min(1, p.build) });
  if (p.kernel > 0.03) result.push({ name: `${name} kernel`, x: p.x, z: p.z, turn: p.turn, halfLength: plinth.length / 2, halfWidth: plinth.width / 2, low: p.y - plinth.height * Math.min(1, p.kernel), high: p.y });
  return result;
}

function checkMoment(moment: string, from: Chapter, to: Chapter, mix: number, progress: Record<Chapter, number>) {
  const all = services.flatMap((service) => solids(service.id, passage(pose(from, service.id, progress[from], false), pose(to, service.id, progress[to], false), mix, from === "hero" ? tierOf(service.id) : 2)));
  const isMigrating = from === "migration" && to === "migration";
  if (isMigrating) {
    moving.forEach((id, place) => {
      const copy = copyPose(id, progress.migration);
      const volume = volumePlace(place, progress.migration);
      const drum: Solid = { name: `${id} volume`, x: volume.x, z: volume.z, turn: 0, halfLength: volumeSize.radius * 0.93, halfWidth: volumeSize.radius * 0.93, low: volume.y, high: volume.y + volumeSize.height };
      const around = solids(`${id} copy`, copy);
      if (volume.shown > 0.05) {
        for (const other of [...all, ...around.filter((solid) => solid.name.endsWith("kernel"))]) {
          const depth = overlap(drum, other);
          if (depth) note(`${drum.name} in ${other.name}`, moment, depth);
        }
        // Inside its new container it has to fit, whole.
        if (copy.build > 0.03 && (Math.hypot(volume.x - copy.x, volume.z - copy.z) > 0.02 || drum.low < copy.y || drum.high > copy.y + box.height - 0.08)) note(`${drum.name} in the wall of its copy`, moment, 1);
        const rim = plinth.height + sharedGlassHeight.migration;
        const right = -migrationColumn + plinth.length / 2;
        if (Math.abs(volume.x - right) < volumeSize.radius && drum.low < rim) note(`${drum.name} in Docker's glass`, moment, rim - drum.low);
        if (copy.glass > 0.03 && Math.hypot(volume.x - copy.x, volume.z - copy.z) > 0.02) note(`${drum.name} in the new glass`, moment, 1);
      }
      all.push(...around);
    });
  }
  all.forEach((solid, index) => {
    if (solid.low < -slack) note(`${solid.name} in the ground`, moment, -solid.low);
    for (const other of all.slice(index + 1)) {
      const depth = overlap(solid, other);
      if (depth) note(`${solid.name} in ${other.name}`, moment, depth);
    }
  });
}

/** The page of the config file against the frame, roof, floor, and what is left of the wall. */
function checkPage(progress: number, facing: number) {
  const place = pagePlace(progress, facing);
  const open = pose("files", "rabbitmq", progress, false).open;
  const inside = box.width / 2;
  for (let u = -1; u <= 1; u += 0.1) {
    for (let v = -1; v <= 1; v += 0.1) {
      const local = { x: u * 0.45 * place.scale, y: v * 0.35 * place.scale };
      const tipped = { y: local.y * Math.cos(place.lean), z: local.y * Math.sin(place.lean) };
      const x = place.x + local.x * Math.cos(place.turn) + tipped.z * Math.sin(place.turn);
      const y = place.y + tipped.y;
      const z = place.z - local.x * Math.sin(place.turn) + tipped.z * Math.cos(place.turn);
      const moment = `files ${progress.toFixed(3)}`;
      if (Math.abs(x) > box.length / 2 || Math.abs(z) > inside || y < 0 || y > box.height) {
        if (y < 0) note("page in the ground", moment, -y);
        continue;
      }
      if (y > box.height - 0.04) note("page in the roof", moment, y - box.height + 0.04);
      if (y < 0.03) note("page in the floor", moment, 0.03 - y);
      if (z < -inside + 0.05) note("page in the back wall", moment, -inside + 0.05 - z);
      if (Math.abs(x) > box.length / 2 - 0.05) note("page in the end wall", moment, 1);
      if (z > inside - 0.09) {
        if (y > box.height - 0.08 || y < 0.075 || x < -box.length / 2 + 0.075) note("page in the frame", moment, 1);
        if (x > Math.min(box.length / 2 - 0.36, -box.length / 2 + box.length * (open * 1.12 - 0.06))) note("page in the closed wall", moment, 1);
      }
    }
  }
}

const progress = Object.fromEntries(chapters.map((chapter) => [chapter, 0])) as Record<Chapter, number>;
chapters.forEach((chapter, index) => {
  for (let step = 0; step <= steps; step++) {
    progress[chapter] = step / steps;
    checkMoment(`${chapter} ${progress[chapter].toFixed(3)}`, chapter, chapter, 0, progress);
    if (chapter === "files") for (const facing of [-1.4, -0.4, 0, 0.34, 0.8, 1.5]) checkPage(progress.files, facing);
  }
  const next = chapters[index + 1];
  if (!next) return;
  for (let step = 0; step <= steps; step++) checkMoment(`${chapter} to ${next} ${(step / steps).toFixed(3)}`, chapter, next, step / steps, progress);
});

for (const [kind, { from, to, depth }] of problems) console.log(`${kind}: ${depth.toFixed(3)} deep, from ${from} to ${to}`);
console.log(problems.size === 0 ? "Nothing passes through anything else." : `${problems.size} problems.`);
process.exitCode = problems.size === 0 ? 0 : 1;
