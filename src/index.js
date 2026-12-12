import { loadConfig } from "./config.js";
import { createLogger } from "./logger.js";
import { createMetrics } from "./metrics.js";
import { createServer } from "./server.js";

const SHUTDOWN_TIMEOUT_MS = 10_000;

let config;
try {
  config = loadConfig();
} catch (error) {
  createLogger("error").error("invalid configuration", {
    error: error instanceof Error ? error.message : String(error),
  });
  process.exit(1);
}

const logger = createLogger(config.logLevel, process.stdout, {
  service: "beacon",
  environment: config.environment,
  version: config.version,
});

const metrics = createMetrics();
const server = createServer({ version: config.version, logger, metrics });

let shuttingDown = false;

function shutdown(signal) {
  if (shuttingDown) {
    return;
  }
  shuttingDown = true;

  logger.info("shutdown requested", { signal });

  const timer = setTimeout(() => {
    logger.error("shutdown timed out", { timeout_ms: SHUTDOWN_TIMEOUT_MS });
    process.exit(1);
  }, SHUTDOWN_TIMEOUT_MS);

  server.close((error) => {
    clearTimeout(timer);
    if (error) {
      logger.error("server shutdown failed", { error: error.message });
      process.exit(1);
    }
    logger.info("server stopped");
    process.exit(0);
  });

  server.closeIdleConnections();
}

process.on("SIGTERM", () => shutdown("SIGTERM"));
process.on("SIGINT", () => shutdown("SIGINT"));

server.listen(config.port, "0.0.0.0", () => {
  logger.info("server started", { port: config.port });
});
