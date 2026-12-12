import http from "node:http";

function sendBody(res, statusCode, contentType, payload) {
  res.writeHead(statusCode, {
    "content-type": contentType,
    "content-length": Buffer.byteLength(payload),
  });
  res.end(payload);
}

function sendJson(res, statusCode, body) {
  sendBody(res, statusCode, "application/json; charset=utf-8", JSON.stringify(body));
}

function metricPath(path) {
  if (path === "/" || path === "/health") {
    return path;
  }
  return "other";
}

export function createServer({ version, logger, metrics }) {
  return http.createServer((req, res) => {
    const path = new URL(req.url ?? "/", "http://127.0.0.1").pathname;
    const started = process.hrtime.bigint();
    const method = req.method ?? "GET";

    let statusCode;
    if (method === "GET" && path === "/") {
      statusCode = 200;
      sendJson(res, statusCode, {
        message: "Hello from DevOps Task!",
        status: "running",
        version,
      });
    } else if (method === "GET" && path === "/health") {
      statusCode = 200;
      sendJson(res, statusCode, { status: "ok" });
    } else if (method === "GET" && path === "/metrics") {
      statusCode = 200;
      sendBody(
        res,
        statusCode,
        "text/plain; version=0.0.4; charset=utf-8",
        metrics.render(),
      );
    } else {
      statusCode = 404;
      sendJson(res, statusCode, { status: "not_found" });
    }

    const durationMs = Number(process.hrtime.bigint() - started) / 1e6;
    if (path !== "/metrics") {
      metrics.record({
        method,
        path: metricPath(path),
        status: statusCode,
        durationSeconds: durationMs / 1000,
      });
    }

    const level =
      path === "/health" || path === "/metrics"
        ? "debug"
        : statusCode >= 400
          ? "warn"
          : "info";

    logger[level]("request", {
      method,
      path,
      status: statusCode,
      duration_ms: Number(durationMs.toFixed(3)),
    });
  });
}
