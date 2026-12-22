import { startOrder, type ServiceId } from "./stack";

/** The order of events in each chapter, used by the 3D scene and by the text beside it. */

export function clamp01(value: number) {
  return Math.min(1, Math.max(0, value));
}

export function ramp(value: number, from: number, to: number) {
  const t = clamp01((value - from) / (to - from));
  return t * t * (3 - 2 * t);
}

const buildTime = 0.13;
const healthy = 0.17;

/** Meilisearch waits for a healthy Postgres, the others start side by side. */
function startsAt(id: ServiceId) {
  return id === "meilisearch" ? 0.62 : 0.08 + startOrder.indexOf(id) * 0.07;
}

export function composeBuild(id: ServiceId, progress: number) {
  const start = startsAt(id);
  return ramp(progress, start, start + buildTime);
}

export type ServiceState = "Waiting" | "Starting" | "Running";

export function composeState(id: ServiceId, progress: number): ServiceState {
  const start = startsAt(id);
  if (progress < start) return "Waiting";
  return progress < start + healthy ? "Starting" : "Running";
}

export const networkReady = 0.84;

/** 0 while everything shares one kernel, 1 once each container has its own. */
export function kernelSplit(progress: number) {
  return ramp(progress, 0.34, 0.62);
}

/** One config file inside RabbitMQ: the wall opens, the folder unfolds, the file comes out, gets a line, and is saved. */
export const filesSteps = { open: 0.04, unfold: 0.26, read: 0.36, edit: 0.52, save: 0.78 };

export const configFile = {
  folder: "conf.d",
  name: "10-defaults.conf",
  lines: ["loopback_users.guest = false", "", "## Send all logs to stdout/TTY.", "log.console = true"],
  added: "log.console.level = debug",
  size: 491,
};

/** How many letters of the new line are typed. */
export function typedLetters(progress: number) {
  return Math.round(clamp01((progress - filesSteps.edit) / (filesSteps.save - 0.06 - filesSteps.edit)) * configFile.added.length);
}

export const restartSteps = { exit: 0.12, restart: 0.42, running: 0.68 };

export function restartStep(progress: number) {
  if (progress < restartSteps.exit) return -1;
  if (progress < restartSteps.restart) return 0;
  return progress < restartSteps.running ? 1 : 2;
}

export const migrationSteps = { image: 0.06, stop: 0.27, copy: 0.42, start: 0.68 };

export function migrationStep(progress: number) {
  if (progress < migrationSteps.image) return -1;
  if (progress < migrationSteps.stop) return 0;
  if (progress < migrationSteps.copy) return 1;
  return progress < migrationSteps.start ? 2 : 3;
}
