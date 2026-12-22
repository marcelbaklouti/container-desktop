import { marks } from "./marks";

export type ServiceId = keyof typeof marks;

export type Service = {
  id: ServiceId;
  image: string;
  port: string;
  address: string;
  network: "backend" | "frontend";
  /** Megabytes, as measured by the app with this stack running. */
  memory: number;
  paint: string;
};

/** The Meridian example stack in examples/meridian, with the values a real run reported. */
export const services: Service[] = [
  { id: "postgres", image: "pgvector/pgvector:pg17", port: "5433", address: "192.168.65.13", network: "backend", memory: 459.7, paint: "#2f5fdc" },
  { id: "valkey", image: "valkey/valkey:8-alpine", port: "6380", address: "192.168.65.11", network: "backend", memory: 34.1, paint: "#d83a2b" },
  { id: "rabbitmq", image: "rabbitmq:4-management-alpine", port: "5672", address: "192.168.65.12", network: "backend", memory: 197.5, paint: "#f26a0a" },
  { id: "meilisearch", image: "getmeili/meilisearch:latest", port: "7700", address: "192.168.65.10", network: "backend", memory: 125.4, paint: "#e9488f" },
  { id: "rustfs", image: "rustfs/rustfs:latest", port: "9010", address: "192.168.64.7", network: "frontend", memory: 425.5, paint: "#1f9e86" },
  { id: "mailpit", image: "axllent/mailpit:latest", port: "8026", address: "192.168.64.6", network: "frontend", memory: 35.1, paint: "#2aa3d9" },
];

/** Meilisearch waits until Postgres is healthy, so it starts last. */
export const startOrder: ServiceId[] = ["postgres", "valkey", "rabbitmq", "rustfs", "mailpit", "meilisearch"];

export const moving: ServiceId[] = ["postgres", "meilisearch", "valkey"];
