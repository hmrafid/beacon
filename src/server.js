import http from "node:http";

function sendJson(res, statusCode, body) {
  const payload = JSON.stringify(body);
  res.writeHead(statusCode, {
    "content-type": "application/json; charset=utf-8",
    "content-length": Buffer.byteLength(payload),
  });
  res.end(payload);
}

export function createServer({ version, logger }) {
  return http.createServer((req, res) => {
    const path = new URL(req.url ?? "/", "http://127.0.0.1").pathname;
    const started = process.hrtime.bigint();

    let statusCode;
    if (req.method === "GET" && path === "/") {
      statusCode = 200;
      sendJson(res, statusCode, {
        message: "Hello from DevOps Task!",
        status: "running",
        version,
      });
    } else if (req.method === "GET" && path === "/health") {
      statusCode = 200;
      sendJson(res, statusCode, { status: "ok" });
    } else {
      statusCode = 404;
      sendJson(res, statusCode, { status: "not_found" });
    }

    const durationMs = Number(process.hrtime.bigint() - started) / 1e6;
    const level =
      path === "/health" ? "debug" : statusCode >= 400 ? "warn" : "info";

    logger[level]("request", {
      method: req.method ?? "GET",
      path,
      status: statusCode,
      duration_ms: Number(durationMs.toFixed(3)),
    });
  });
}
