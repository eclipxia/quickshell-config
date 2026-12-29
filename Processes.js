.pragma library

function numeric(value, fallback) {
  const number = Number(value);
  return Number.isFinite(number) ? number : fallback;
}

function keyed(items) {
  const result = {};
  for (const item of items || []) {
    result[String(item.PID)] = item;
  }
  return result;
}

function fromPidstat(payload) {
  const hosts = payload && payload.sysstat && Array.isArray(payload.sysstat.hosts)
    ? payload.sysstat.hosts
    : [];
  const statistics = hosts[0] && Array.isArray(hosts[0].statistics)
    ? hosts[0].statistics
    : [];
  const sample = statistics.length > 0 ? statistics[statistics.length - 1] : {};
  const cpu = keyed(sample["task-cpu-load"]);
  const memory = keyed(sample["task-memory"]);
  const io = keyed(sample.io);
  const kernel = keyed(sample.kernel);
  const pids = Object.keys(cpu);

  return pids.map(pid => {
    const cpuItem = cpu[pid] || {};
    const memoryItem = memory[pid] || {};
    const ioItem = io[pid] || {};
    const kernelItem = kernel[pid] || {};
    const readKiBps = Math.max(0, numeric(ioItem["kB_rd/s"], 0));
    const writeKiBps = Math.max(0, numeric(ioItem["kB_wr/s"], 0));
    return {
      "pid": numeric(pid, 0),
      "uid": numeric(cpuItem.UID, 0),
      "threads": numeric(kernelItem.threads, 0),
      "memoryMiB": Math.max(0, numeric(memoryItem.RSS, 0)) / 1024,
      "cpuNowPercent": Math.max(0, numeric(cpuItem.cpu, 0)),
      "cpuAveragePercent": 0,
      "diskReadMiBps": readKiBps / 1024,
      "diskWriteMiBps": writeKiBps / 1024,
      "diskMiBps": (readKiBps + writeKiBps) / 1024,
      "command": String(cpuItem.cmd || memoryItem.cmd || ioItem.cmd || kernelItem.cmd || ("[" + pid + "]"))
    };
  });
}

function metadataFromPs(output) {
  const result = {};
  for (const line of String(output || "").split("\n")) {
    // Fixed numeric fields and C-locale start time, followed by the entire comm field.
    const fields = line.match(/^\s*(\d+)\s+(\d+)\s+([0-9.]+)\s+(\d+)\s+(\d+)\s+(\S+\s+\S+\s+\d+\s+\S+\s+\d+)\s+(.+?)\s*$/);
    if (!fields) continue;
    const pid = Number(fields[1]);
    result[String(pid)] = {
      "pid": pid,
      "parentPid": Number(fields[2]),
      "cpuAveragePercent": numeric(fields[3], 0),
      "memoryMiB": Number(fields[4]) / 1024,
      "threads": Number(fields[5]),
      "startedAt": fields[6].replace(/\s+/g, " "),
      "command": fields[7]
    };
  }
  return result;
}

function withMetadata(samples, metadata) {
  const measured = {};
  for (const sample of samples || []) measured[String(sample.pid)] = sample;
  return Object.keys(metadata).map(pid => {
    const info = metadata[pid];
    const parent = metadata[String(info.parentPid)];
    return Object.assign({}, measured[pid] || {}, info, {
      "usageAvailable": Boolean(measured[pid]),
      "parentCommand": parent ? parent.command : info.parentPid === 0 ? "kernel" : "PID " + info.parentPid,
      "parentStartedAt": parent ? parent.startedAt : ""
    });
  });
}

function find(items, pid, startedAt) {
  return (items || []).find(item => item.pid === pid && (!startedAt || item.startedAt === startedAt)) || null;
}

function ranked(samples, averages, sortKey, limit) {
  const field = {
    "cpu-now": "cpuNowPercent",
    "cpu-average": "cpuAveragePercent",
    "memory": "memoryMiB",
    "threads": "threads",
    "disk": "diskMiBps"
  }[sortKey] || "cpuNowPercent";

  return (samples || [])
    .map(sample => {
      const item = Object.assign({}, sample);
      item.cpuAveragePercent = numeric(averages[String(item.pid)], 0);
      return item;
    })
    .sort((left, right) => {
      const difference = numeric(right[field], 0) - numeric(left[field], 0);
      return difference !== 0 ? difference : left.pid - right.pid;
    })
    .slice(0, limit);
}
