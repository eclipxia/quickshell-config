var thresholds = {
  cpu: { warning: 80, critical: 90 },
  memory: { warning: 85, critical: 95 },
  gpu: { warning: 80, critical: 90 },
  vram: { warning: 90, critical: 98 },
  diskIo: { warning: 90, critical: 98 },
  volume: { warning: 90, critical: 97 },
  pool: { warning: 90, critical: 95 },
  temperature: { warning: 80, critical: 90 }
};

function severity(kind, value) {
  const limits = thresholds[kind];
  if (!limits || value === null || value === undefined || value === "") {
    return 0;
  }

  const reading = Number(value);
  if (!Number.isFinite(reading) || reading < 0) {
    return 0;
  }

  return reading >= limits.critical ? 2 : reading >= limits.warning ? 1 : 0;
}

function healthSeverity(health) {
  return typeof health === "string" && health !== "" && health !== "ONLINE" ? 2 : 0;
}

// Show the alerting metric, not an unrelated CPU reading on a red background.
function selectMetric(candidates) {
  let selected = null;
  for (const candidate of candidates) {
    const status = candidate.kind === "health"
      ? healthSeverity(candidate.reading)
      : severity(candidate.kind, candidate.reading);
    const limits = thresholds[candidate.kind];
    const score = limits && Number.isFinite(Number(candidate.reading))
      ? Math.max(0, Number(candidate.reading)) / limits.critical
      : 0;

    if (selected === null || status > selected.severity || status === selected.severity && score > selected.score) {
      selected = Object.assign({}, candidate, { severity: status, score: score });
    }
  }

  return selected;
}
