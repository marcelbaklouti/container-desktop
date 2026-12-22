import type { ServiceId } from "./stack";

/** From the logs of a real start of the Meridian stack, shortened to fit one line each. */
export const logLines: [service: ServiceId, text: string][] = [
  ["mailpit", "[smtpd] starting on [::]:1025 (no encryption)"],
  ["mailpit", "[http] starting on [::]:8025"],
  ["valkey", "RDB memory usage when created 0.87 Mb"],
  ["valkey", "Done loading RDB, keys loaded: 0, keys expired: 0."],
  ["rustfs", "Initializing data directories: /data"],
  ["rustfs", "Initializing log directory: /logs"],
  ["valkey", "DB loaded from append only file: 0.000 seconds"],
  ["valkey", "Opening AOF incr file appendonly.aof.1.incr.aof on server start"],
  ["valkey", "Ready to accept connections tcp"],
  ["mailpit", "[http] accessible via http://localhost:8025/"],
  ["rustfs", "Starting: /usr/bin/rustfs /data"],
  ["rabbitmq", "Server startup complete; 4 plugins started."],
  ["rabbitmq", " * rabbitmq_management"],
  ["rabbitmq", " * rabbitmq_prometheus"],
  ["rabbitmq", " * rabbitmq_management_agent"],
  ["rabbitmq", " * rabbitmq_web_dispatch"],
  ["rabbitmq", "Time to start RabbitMQ: 2028 ms"],
  ["meilisearch", "HTTP request method=GET host=\"localhost:7700\" route=/health"],
  ["postgres", "LOG:  checkpoint starting: time"],
  ["meilisearch", "HTTP request method=GET host=\"localhost:7700\" route=/health"],
  ["postgres", "LOG:  checkpoint complete: wrote 4124 buffers (25.2%)"],
];
