import { chapters, type Chapter } from "@/lib/yard";
import { moving, services, type ServiceId } from "@/lib/stack";
import { clamp01, composeBuild, composeState, filesSteps, kernelSplit, migrationSteps, networkReady, ramp, restartSteps } from "@/lib/story";
import { box, plinth } from "./geometry";

export const lamp = { off: 0, starting: 1, running: 2 };

export type Pose = {
  x: number;
  y: number;
  z: number;
  turn: number;
  build: number;
  outline: number;
  on: number;
  lamp: number;
  /** The kernel under a container, and the glass of its virtual machine. */
  kernel: number;
  glass: number;
  /** Its own kernel label. A shared kernel has one label for all. */
  label: number;
  markings: number;
  /** How far the long wall is open. */
  open: number;
  /** How hard it shakes, and how red its lamp is. */
  shake: number;
  alarm: number;
};

const hidden: Pose = { x: 0, y: 0, z: 0, turn: 0, build: 0, outline: 0, on: 1, lamp: lamp.off, kernel: 0, glass: 0, label: 0, markings: 0, open: 0, shake: 0, alarm: 0 };

const level = box.height + 0.015;

const stacked: Record<ServiceId, [x: number, level: number, z: number, turn: number]> = {
  postgres: [-1.38, 0, 0.25, 0],
  rabbitmq: [1.42, 0, 0.1, 0.02],
  rustfs: [-1.2, 2, 0.05, -0.05],
  meilisearch: [1.12, 1, 0.12, -0.035],
  valkey: [-1.55, 1, 0.2, 0.05],
  mailpit: [1.62, 2, 0.02, 0.07],
};

/** The container that opens, crashes, and comes back. */
export const inspected: ServiceId = "rabbitmq";

export const yardGrid = { column: 1.72, row: 2.75 };

const cell: Record<ServiceId, [column: number, row: number]> = {
  postgres: [-1, 1],
  valkey: [1, 1],
  rabbitmq: [-1, 0],
  meilisearch: [1, 0],
  rustfs: [-1, -1],
  mailpit: [1, -1],
};

export function pose(chapter: Chapter, id: ServiceId, progress: number, stopped: boolean): Pose {
  const [column, row] = cell[id];
  switch (chapter) {
    case "hero": {
      const [x, tier, z, turn] = stacked[id];
      return { ...hidden, x, y: tier * level, z, turn, build: 1, on: stopped ? 0 : 1, lamp: stopped ? lamp.off : lamp.running, markings: tier === 0 ? 1 : 0 };
    }
    case "compose": {
      const state = composeState(id, progress);
      const build = composeBuild(id, progress);
      return {
        ...hidden,
        x: column * yardGrid.column,
        z: row * yardGrid.row,
        build,
        outline: 1 - build,
        lamp: state === "Waiting" ? lamp.off : state === "Starting" ? lamp.starting : lamp.running,
        markings: 1,
      };
    }
    case "kernels": {
      const split = kernelSplit(progress);
      const gap = { x: plinth.length / 2 + split * 0.32, z: plinth.width + split * 1.05 };
      return { ...hidden, x: column * gap.x, y: plinth.height, z: row * gap.z, build: 1, lamp: lamp.running, kernel: 1, glass: split, label: split };
    }
    case "files": {
      if (id !== inspected) return hidden;
      return { ...hidden, build: 1, lamp: lamp.running, markings: 1, open: ramp(progress, filesSteps.open, filesSteps.unfold) };
    }
    case "restart": {
      if (id === "meilisearch") return { ...hidden, x: -1.5, z: -1.35, build: 1, lamp: lamp.running, markings: 1 };
      if (id === "valkey") return { ...hidden, x: 1.6, z: -1.35, build: 1, lamp: lamp.running, markings: 1 };
      if (id !== inspected) return hidden;
      const fell = ramp(progress, restartSteps.exit, restartSteps.exit + 0.07);
      const back = ramp(progress, restartSteps.restart, restartSteps.restart + 0.16);
      const jump = Math.sin(Math.PI * ramp(progress, restartSteps.restart, restartSteps.running)) * 0.75;
      return {
        ...hidden,
        z: 0.75,
        y: jump,
        turn: Math.PI * 2 * ramp(progress, restartSteps.restart + 0.02, restartSteps.running),
        shake: ramp(progress, restartSteps.exit - 0.05, restartSteps.exit) * (1 - ramp(progress, restartSteps.exit + 0.02, restartSteps.exit + 0.1)),
        build: 1,
        on: 1 - fell * (1 - back),
        alarm: fell * (1 - back),
        lamp: progress < restartSteps.running ? (progress > restartSteps.restart ? lamp.starting : lamp.running) : lamp.running,
        markings: 1,
      };
    }
    case "migration": {
      const place = moving.indexOf(id);
      if (place < 0) return hidden;
      const runs = progress < migrationSteps.stop + 0.03 + place * 0.03;
      return { ...hidden, x: -migrationColumn, y: plinth.height, z: (1 - place) * plinth.width, build: 1, on: runs ? 1 : 0, lamp: runs ? lamp.running : lamp.off, kernel: 1 };
    }
  }
}

export const migrationColumn = 2.05;
const copyRow = plinth.width + 0.72;

/** The containers that appear on Apple's runtime during the migration. */
export function copyPose(id: ServiceId, progress: number): Pose {
  const place = moving.indexOf(id);
  const late = place * 0.035;
  const image = ramp(progress, migrationSteps.image + late, migrationSteps.image + late + 0.1);
  const build = ramp(progress, migrationSteps.start + late, migrationSteps.start + late + 0.12);
  return {
    ...hidden,
    x: migrationColumn,
    y: plinth.height * image,
    z: (1 - place) * copyRow,
    build,
    outline: image * (1 - build),
    kernel: image,
    glass: ramp(progress, migrationSteps.start + late + 0.11, migrationSteps.start + late + 0.2),
    label: image,
    lamp: build < 0.5 ? lamp.off : progress < migrationSteps.start + late + 0.15 ? lamp.starting : lamp.running,
  };
}

export const volumeSize = { radius: 0.42, height: 0.51 };

/** The glass around Docker's virtual machine has no lid, and is high enough for a volume on a container. */
export const sharedGlassHeight = { kernels: box.height + 0.3, migration: box.height + 0.62 };

/** A volume is lifted out of the glass, carried across, and set down before its container is built around it. */
export function volumePlace(place: number, progress: number) {
  const late = place * 0.03;
  const shown = ramp(progress, migrationSteps.stop, migrationSteps.stop + 0.08);
  const travel = clamp01((progress - migrationSteps.copy - late) / 0.19);
  const from = { x: -migrationColumn, y: plinth.height + box.height + 0.01, z: (1 - place) * plinth.width };
  const to = { x: migrationColumn, y: plinth.height + 0.035, z: (1 - place) * copyRow };
  const top = plinth.height + sharedGlassHeight.migration + 0.12;
  const across = ramp(travel, 0.24, 0.8);
  return {
    shown,
    from,
    x: from.x + (to.x - from.x) * across,
    y: travel < 0.5 ? from.y + (top - from.y) * ramp(travel, 0, 0.3) : top + (to.y - top) * ramp(travel, 0.74, 1),
    z: from.z + (to.z - from.z) * across,
  };
}

/** The config file leaves through the open wall first and grows only once it is outside. */
export function pagePlace(progress: number, facing: number) {
  const unfolded = ramp(progress, filesSteps.unfold, filesSteps.read);
  const away = clamp01((progress - filesSteps.read) / (filesSteps.edit - 0.02 - filesSteps.read));
  const back = clamp01((progress - filesSteps.save - 0.06) / (0.98 - filesSteps.save - 0.06));
  const trip = away * (1 - back);
  const through = ramp(trip, 0, 0.5);
  const raised = ramp(trip, 0.48, 1);
  return {
    unfolded,
    x: -0.62 - raised * 0.12,
    y: 0.38 + unfolded * 0.05 + raised * 0.84,
    z: -0.1 + through * 1.14,
    turn: Math.max(-0.42, Math.min(0.42, facing)) * raised,
    lean: -0.08 * raised,
    scale: 0.78 + raised * 1.12,
  };
}

export function sharedKernel(chapter: Chapter, progress: number) {
  if (chapter === "kernels") return { label: "kernels" as const, amount: 1 - kernelSplit(progress) };
  return { label: "migration" as const, amount: chapter === "migration" ? 1 : 0 };
}

export function network(chapter: Chapter, progress: number) {
  return chapter === "compose" ? ramp(progress, networkReady, networkReady + 0.08) : 0;
}

export type Shot = { target: [number, number, number]; around: number; above: number; width: number; height: number };

export function shot(chapter: Chapter, progress: number): Shot {
  switch (chapter) {
    case "hero":
      return { target: [0.05, 1.72, 0], around: 0.4, above: 0.2, width: 6.3, height: 4.5 };
    case "compose":
      return { target: [0, 0.35, 0], around: 0.44, above: 0.72, width: 8.7, height: 7 };
    case "kernels": {
      const split = kernelSplit(progress);
      return { target: [0, 0.6, 0], around: 0.5 - split * 0.1, above: 0.62 + split * 0.06, width: 8.4 + split * 0.9, height: 5.6 + split * 1.6 };
    }
    case "files":
      return { target: [-0.12, 0.92, 0.2], around: 0.34, above: 0.27, width: 4.1, height: 2.9 };
    case "restart":
      return { target: [0.05, 0.72, -0.1], around: 0.34, above: 0.4, width: 6, height: 3.9 };
    case "migration":
      return { target: [0, 0.7, 0], around: 0.24 + progress * 0.12, above: 0.62, width: 8.8, height: 7 };
  }
}

const poseKeys = Object.keys(hidden) as (keyof Pose)[];

export function mixPoses(a: Pose, b: Pose, mix: number): Pose {
  if (mix <= 0) return a;
  if (mix >= 1) return b;
  const result = { ...a };
  for (const key of poseKeys) result[key] = a[key] + (b[key] - a[key]) * mix;
  return result;
}

const reach = 2;

/**
 * Between two chapters nothing passes through anything else: what has to leave is taken down where it
 * stands, what stays moves over once there is room, and what is new is built where it belongs.
 */
export function passage(a: Pose, b: Pose, mix: number, tier: number): Pose {
  if (mix <= 0) return a;
  if (mix >= 1) return b;
  const leaving = 1 - ramp(mix, (2 - tier) * 0.06, (2 - tier) * 0.06 + 0.3);
  const arriving = ramp(mix, 0.74, 0.99);
  const stays = a.build > 0.5 && b.build > 0.5;
  if (stays && Math.hypot(b.x - a.x, b.z - a.z) < reach && Math.abs(b.y - a.y) < 1) return mixPoses(a, b, ramp(mix, 0.42, 0.78));
  if (mix < 0.5) return { ...a, build: a.build * leaving, outline: a.outline * leaving, kernel: a.kernel * leaving, glass: a.glass * leaving, label: a.label * leaving, markings: a.markings * leaving, lamp: a.lamp * leaving };
  return { ...b, build: b.build * arriving, outline: b.outline * arriving, kernel: b.kernel * arriving, glass: b.glass * arriving, label: b.label * arriving, markings: b.markings * arriving, y: b.y * (b.kernel > 0 ? arriving : 1) };
}

/** How high a container stands in the stack of the first chapter. */
export function tierOf(id: ServiceId) {
  return stacked[id][1];
}

/** Whether something stands on it there. */
export function isLoaded(id: ServiceId) {
  return tierOf(id) < 2;
}

/** Two neighbouring chapters and how far the page is between them. */
export function between(position: number) {
  const index = Math.min(chapters.length - 1, Math.max(0, Math.floor(position)));
  const next = Math.min(chapters.length - 1, index + 1);
  return { from: chapters[index], to: chapters[next], mix: next === index ? 0 : position - index };
}

export const serviceIds = services.map((service) => service.id);
