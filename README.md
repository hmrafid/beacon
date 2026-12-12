# Beacon

Small web service for a DevOps take-home assessment. This repository is being built one step at a time.

## Run the app

Requires Node.js 22 or newer.

```bash
npm start
```

The server listens on port 8080.

- http://localhost:8080/ returns the hello message, status, and version
- http://localhost:8080/health returns `{"status":"ok"}`
- http://localhost:8080/metrics returns Prometheus text metrics

## Tests

```bash
npm test
```

Node's built-in test runner runs the endpoint tests. No extra packages are required. The tests cover `GET /`, `GET /health`, `GET /metrics`, and a missing URL.

## Configuration

Every setting comes from an environment variable.

| Variable | Default | Meaning |
| --- | --- | --- |
| `PORT` | `8080` | Port the server listens on |
| `LOG_LEVEL` | `info` | One of `debug`, `info`, `warn`, `error` |
| `ENVIRONMENT` | `development` | Environment name added to every log line |
| `APP_VERSION` | version in `package.json` | Version reported by `GET /` |

Example:

```bash
PORT=8080 LOG_LEVEL=info ENVIRONMENT=development npm start
```

Logs are JSON, one object per line, written to stdout. Health-check requests and scrapes of `/metrics` are logged at `debug`, so they stay out of the normal log stream.

## Metrics

`GET /metrics` is the Prometheus scrape endpoint. The body is plain text, one sample per line.

| Metric | Type | Meaning |
| --- | --- | --- |
| `http_requests_total` | counter | Completed requests, except scrapes of `/metrics` |
| `http_request_errors_total` | counter | Responses with status 500 or higher |
| `http_request_duration_seconds` | histogram | How long those requests took, in seconds |

The counters have `method`, `path`, and `status` labels. The histogram has `method` and `path`. `path` is only ever `/`, `/health`, or `other`. Unknown URLs share `other`, so a scan of random paths cannot create a new time series for each URL. A 404 stays on `http_requests_total` with `status="404"` and does not increment the error counter.

Scrapes of `/metrics` are left out of these numbers. Counting them would make the request rate measure the monitoring system itself.

## Shutdown

`SIGTERM` (the signal Docker and Kubernetes send before stopping a container) and `SIGINT` (Ctrl+C) both stop the process cleanly:

1. The server stops accepting new connections.
2. Requests already in progress are allowed to finish.
3. Idle keep-alive connections are closed, so the process does not wait on them.
4. The process writes a JSON log line with `"message":"server stopped"` and exits with code `0`.

A second signal while shutdown is already running is ignored. If open requests do not finish within 10 seconds, the process logs `shutdown timed out` and exits with code `1`.
