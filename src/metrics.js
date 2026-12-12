export const REQUEST_DURATION_BUCKETS_SECONDS = [
  0.005, 0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1, 2.5, 5,
];

function escapeLabel(value) {
  return String(value)
    .replaceAll("\\", "\\\\")
    .replaceAll("\n", "\\n")
    .replaceAll('"', '\\"');
}

function labelsOf(labels) {
  return Object.entries(labels)
    .sort(([left], [right]) => left.localeCompare(right))
    .map(([key, value]) => `${key}="${escapeLabel(value)}"`)
    .join(",");
}

function formatNumber(value) {
  if (Object.is(value, -0)) {
    return "0";
  }
  return String(value);
}

function sortedEntries(series) {
  return [...series.entries()].sort(([left], [right]) => left.localeCompare(right));
}

export function createMetrics(buckets = REQUEST_DURATION_BUCKETS_SECONDS) {
  const requests = new Map();
  const errors = new Map();
  const latencies = new Map();

  function increment(series, labels) {
    const key = labelsOf(labels);
    series.set(key, (series.get(key) ?? 0) + 1);
  }

  return {
    record({ method, path, status, durationSeconds }) {
      const labels = { method, path, status: String(status) };
      increment(requests, labels);
      if (status >= 500) {
        increment(errors, labels);
      }

      const latencyKey = labelsOf({ method, path });
      let latency = latencies.get(latencyKey);
      if (!latency) {
        latency = {
          buckets: buckets.map(() => 0),
          inf: 0,
          sum: 0,
          count: 0,
        };
        latencies.set(latencyKey, latency);
      }

      for (let index = 0; index < buckets.length; index += 1) {
        if (durationSeconds <= buckets[index]) {
          latency.buckets[index] += 1;
        }
      }
      latency.inf += 1;
      latency.sum += durationSeconds;
      latency.count += 1;
    },

    render() {
      const lines = [
        "# HELP http_requests_total Total HTTP requests.",
        "# TYPE http_requests_total counter",
      ];
      for (const [labels, value] of sortedEntries(requests)) {
        lines.push(`http_requests_total{${labels}} ${formatNumber(value)}`);
      }

      lines.push(
        "# HELP http_request_errors_total HTTP responses with status 500 or higher.",
        "# TYPE http_request_errors_total counter",
      );
      for (const [labels, value] of sortedEntries(errors)) {
        lines.push(`http_request_errors_total{${labels}} ${formatNumber(value)}`);
      }

      lines.push(
        "# HELP http_request_duration_seconds HTTP request duration in seconds.",
        "# TYPE http_request_duration_seconds histogram",
      );
      for (const [labels, latency] of sortedEntries(latencies)) {
        for (let index = 0; index < buckets.length; index += 1) {
          lines.push(
            `http_request_duration_seconds_bucket{${labels},le="${formatNumber(buckets[index])}"} ${latency.buckets[index]}`,
          );
        }
        lines.push(
          `http_request_duration_seconds_bucket{${labels},le="+Inf"} ${latency.inf}`,
        );
        lines.push(
          `http_request_duration_seconds_sum{${labels}} ${formatNumber(latency.sum)}`,
        );
        lines.push(
          `http_request_duration_seconds_count{${labels}} ${latency.count}`,
        );
      }

      return `${lines.join("\n")}\n`;
    },
  };
}
