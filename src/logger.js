const RANK = { debug: 10, info: 20, warn: 30, error: 40 };

export function createLogger(levelName, stream = process.stdout, baseFields = {}) {
  const minimum = RANK[levelName] ?? RANK.info;

  function write(level, message, fields = {}) {
    if (RANK[level] < minimum) {
      return;
    }

    stream.write(
      `${JSON.stringify({
        timestamp: new Date().toISOString(),
        level,
        message,
        ...baseFields,
        ...fields,
      })}\n`,
    );
  }

  return {
    debug: (message, fields) => write("debug", message, fields),
    info: (message, fields) => write("info", message, fields),
    warn: (message, fields) => write("warn", message, fields),
    error: (message, fields) => write("error", message, fields),
  };
}
