import { loadConfig } from "./config.js";
import { createLogger } from "./logger.js";
import { createServer } from "./server.js";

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

const server = createServer({ version: config.version, logger });

server.listen(config.port, "0.0.0.0", () => {
  logger.info("server started", { port: config.port });
});
