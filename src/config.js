import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const LOG_LEVELS = ["debug", "info", "warn", "error"];

function readPackageVersion() {
  const here = dirname(fileURLToPath(import.meta.url));
  const raw = readFileSync(join(here, "..", "package.json"), "utf8");
  return JSON.parse(raw).version;
}

export function loadConfig(env = process.env) {
  const portValue = env.PORT === undefined || env.PORT === "" ? "8080" : env.PORT;
  const port = Number(portValue);
  if (!Number.isInteger(port) || port < 1 || port > 65535) {
    throw new Error(`PORT must be an integer from 1 to 65535, got ${portValue}`);
  }

  const logLevel = (env.LOG_LEVEL ?? "info").toLowerCase();
  if (!LOG_LEVELS.includes(logLevel)) {
    throw new Error(
      `LOG_LEVEL must be one of ${LOG_LEVELS.join(", ")}, got ${env.LOG_LEVEL}`,
    );
  }

  const environment = env.ENVIRONMENT?.trim() || "development";
  const version = env.APP_VERSION?.trim() || readPackageVersion();

  return { port, logLevel, environment, version };
}
