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

Logs are JSON, one object per line, written to stdout. Health-check requests are logged at `debug`, so they stay out of the normal log stream.
