import Quickshell
import QtQuick
import "SystemStatus.js" as SystemStatus

Scope {
  id: testRoot

  property int failures: 0
  property int assertions: 0

  function check(condition, label) {
    assertions += 1;
    if (!condition) {
      failures += 1;
      console.warn("SYSTEM_STATUS_TEST failed", label);
    }
  }

  function metric(kind, reading) {
    return { kind: kind, reading: reading, value: String(reading) };
  }

  function run() {
    const limits = {
      cpu: [80, 90],
      memory: [85, 95],
      gpu: [80, 90],
      vram: [90, 98],
      diskIo: [90, 98],
      volume: [90, 97],
      pool: [90, 95],
      temperature: [80, 90]
    };

    for (const kind in limits) {
      const warning = limits[kind][0];
      const critical = limits[kind][1];
      check(SystemStatus.severity(kind, 40) === 0, kind + " 40 is normal");
      check(SystemStatus.severity(kind, 50) === 0, kind + " 50 is normal");
      check(SystemStatus.severity(kind, warning - 0.1) === 0, kind + " below warning");
      check(SystemStatus.severity(kind, warning) === 1, kind + " warning boundary");
      check(SystemStatus.severity(kind, critical - 0.1) === 1, kind + " below critical");
      check(SystemStatus.severity(kind, critical) === 2, kind + " critical boundary");
      check(SystemStatus.severity(kind, critical + 10) === 2, kind + " above critical");
      check(SystemStatus.severity(kind, String(critical)) === 2, kind + " numeric string");

      for (const missing of [null, undefined, "", "unavailable", -1, NaN, Infinity]) {
        check(SystemStatus.severity(kind, missing) === 0, kind + " missing sensor " + String(missing));
      }
    }

    check(SystemStatus.severity("unknown", 100) === 0, "unknown metric is not critical");
    check(SystemStatus.healthSeverity("ONLINE") === 0, "healthy pool");
    check(SystemStatus.healthSeverity("DEGRADED") === 2, "degraded pool remains critical");
    check(SystemStatus.healthSeverity("FAULTED") === 2, "faulted pool remains critical");
    check(SystemStatus.healthSeverity(undefined) === 0, "missing pool health is not a fault");
    check(SystemStatus.healthSeverity("") === 0, "empty pool health is not a fault");

    let selected = SystemStatus.selectMetric([
      metric("cpu", 50), metric("memory", 45), metric("temperature", 75)
    ]);
    check(selected.severity === 0, "moderate usage and 75 C no longer turn bar red");

    for (const kind in limits) {
      selected = SystemStatus.selectMetric([
        metric("cpu", 50), metric(kind, limits[kind][0])
      ]);
      check(selected.kind === kind && selected.severity === 1, kind + " warning is displayed instead of CPU");
      selected = SystemStatus.selectMetric([
        metric("cpu", 50), metric(kind, limits[kind][1])
      ]);
      check(selected.kind === kind && selected.severity === 2, kind + " critical is displayed instead of CPU");
    }

    selected = SystemStatus.selectMetric([metric("cpu", 89), metric("volume", 97)]);
    check(selected.kind === "volume", "critical outranks warning regardless of raw units");
    selected = SystemStatus.selectMetric([metric("cpu", 90), metric("gpu", 100)]);
    check(selected.kind === "gpu", "same-severity ranking uses proportion of critical limit");
    selected = SystemStatus.selectMetric([metric("cpu", 100), metric("health", "DEGRADED")]);
    check(selected.severity === 2, "pool fault remains critical under full CPU load");
    selected = SystemStatus.selectMetric([metric("cpu", 50), metric("health", "DEGRADED")]);
    check(selected.kind === "health" && selected.severity === 2, "pool fault is shown instead of moderate CPU");
    check(SystemStatus.selectMetric([]) === null, "empty candidate list");

    const candidates = [metric("cpu", 50), metric("temperature", 95)];
    selected = SystemStatus.selectMetric(candidates);
    check(candidates[0].kind === "cpu" && candidates[0].severity === undefined, "selection does not mutate input");
    selected = SystemStatus.selectMetric([metric("cpu", 50), metric("temperature", 75)]);
    check(selected.severity === 0, "alert clears when readings recover");

    if (Quickshell.env("SYSTEM_STATUS_CHECK_SHELL") === "1") {
      const shell = Qt.createComponent("shell.qml");
      check(shell.status === Component.Ready, "main shell compiles: " + shell.errorString());
      shell.destroy();
    }

    console.log("SYSTEM_STATUS_TEST", failures === 0, assertions, failures);
    Qt.quit();
  }

  Timer {
    interval: 0
    running: true
    onTriggered: testRoot.run()
  }
}
