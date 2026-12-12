import assert from "node:assert/strict";
import { test } from "node:test";
import { createMetrics } from "../src/metrics.js";
import { createServer } from "../src/server.js";

const logger = {
  debug() {},
  info() {},
  warn() {},
  error() {},
};

async function withApp(run) {
  const metrics = createMetrics();
  const server = createServer({ version: "1.2.3", logger, metrics });
  await new Promise((resolve) => {
    server.listen(0, "127.0.0.1", resolve);
  });
  const { port } = server.address();

  try {
    await run({
      url(path) {
        return `http://127.0.0.1:${port}${path}`;
      },
    });
  } finally {
    server.closeIdleConnections();
    await new Promise((resolve, reject) => {
      server.close((error) => (error ? reject(error) : resolve()));
    });
  }
}

function sample(text, name, labels) {
  const line = text.split("\n").find((entry) => {
    if (!entry.startsWith(`${name}{`)) {
      return false;
    }
    return Object.entries(labels).every(([key, value]) =>
      entry.includes(`${key}="${value}"`),
    );
  });
  if (!line) {
    return undefined;
  }
  return Number(line.slice(line.lastIndexOf(" ") + 1));
}

test("GET / returns the hello message and the configured version", async () => {
  await withApp(async ({ url }) => {
    const response = await fetch(url("/"));
    assert.equal(response.status, 200);
    assert.equal(
      response.headers.get("content-type"),
      "application/json; charset=utf-8",
    );
    assert.deepEqual(await response.json(), {
      message: "Hello from DevOps Task!",
      status: "running",
      version: "1.2.3",
    });
  });
});

test("GET /health returns ok", async () => {
  await withApp(async ({ url }) => {
    const response = await fetch(url("/health"));
    assert.equal(response.status, 200);
    assert.equal(
      response.headers.get("content-type"),
      "application/json; charset=utf-8",
    );
    assert.deepEqual(await response.json(), { status: "ok" });
  });
});

test("an unknown URL returns 404", async () => {
  await withApp(async ({ url }) => {
    const response = await fetch(url("/does-not-exist"));
    assert.equal(response.status, 404);
    assert.deepEqual(await response.json(), { status: "not_found" });
  });
});

test("POST / returns 404", async () => {
  await withApp(async ({ url }) => {
    const response = await fetch(url("/"), { method: "POST" });
    assert.equal(response.status, 404);
    assert.deepEqual(await response.json(), { status: "not_found" });
  });
});

test("GET /metrics reports requests, ignores 404s as errors, and records latency", async () => {
  await withApp(async ({ url }) => {
    assert.equal((await fetch(url("/"))).status, 200);
    assert.equal((await fetch(url("/health?probe=1"))).status, 200);
    assert.equal((await fetch(url("/does-not-exist"))).status, 404);

    const response = await fetch(url("/metrics"));
    assert.equal(response.status, 200);
    assert.equal(
      response.headers.get("content-type"),
      "text/plain; version=0.0.4; charset=utf-8",
    );

    const text = await response.text();
    assert.match(text, /# TYPE http_requests_total counter/);
    assert.match(text, /# TYPE http_request_errors_total counter/);
    assert.match(text, /# TYPE http_request_duration_seconds histogram/);
    assert.equal(
      sample(text, "http_requests_total", {
        method: "GET",
        path: "/",
        status: "200",
      }),
      1,
    );
    assert.equal(
      sample(text, "http_requests_total", {
        method: "GET",
        path: "/health",
        status: "200",
      }),
      1,
    );
    assert.equal(
      sample(text, "http_requests_total", {
        method: "GET",
        path: "other",
        status: "404",
      }),
      1,
    );
    assert.equal(
      text.split("\n").some((line) => line.startsWith("http_request_errors_total{")),
      false,
    );
    assert.equal(
      sample(text, "http_request_duration_seconds_count", {
        method: "GET",
        path: "/",
      }),
      1,
    );
    assert.equal(
      sample(text, "http_request_duration_seconds_bucket", {
        method: "GET",
        path: "/",
        le: "+Inf",
      }),
      1,
    );
  });
});

test("scraping /metrics does not increase the request count", async () => {
  await withApp(async ({ url }) => {
    assert.equal((await fetch(url("/"))).status, 200);

    const first = await (await fetch(url("/metrics"))).text();
    const second = await (await fetch(url("/metrics"))).text();
    const labels = { method: "GET", path: "/", status: "200" };

    assert.equal(sample(first, "http_requests_total", labels), 1);
    assert.equal(sample(second, "http_requests_total", labels), 1);
    assert.equal(second.includes('path="/metrics"'), false);
  });
});
