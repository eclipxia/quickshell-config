import Quickshell
import Quickshell.Io
import "Processes.js" as Processes

Scope {
  id: processService

  property bool active: true
  property string sort: "cpu-now"
  property var samples: []
  property var averages: ({})
  property var metadata: ({})
  readonly property var allItems: Processes.withMetadata(samples, metadata)
  property bool ready: false
  property string error: ""
  property bool cancelling: false
  property bool refreshPending: false
  readonly property bool running: cancelling || pidstatProcess.running || psProcess.running
  readonly property var state: ({
    "ready": ready,
    "error": error,
    "networkAvailable": false,
    "networkMessage": "Per-process network I/O requires privileged accounting",
    "items": Processes.ranked(allItems, averages, sort, 10)
  })

  function find(pid, startedAt) {
    return Processes.find(allItems, pid, startedAt);
  }

  function refresh() {
    if (!active) return;
    if (cancelling) {
      refreshPending = true;
    } else if (!running) {
      error = "";
      pidstatProcess.exec(pidstatProcess.command);
    }
  }

  function finishCancellation() {
    if (pidstatProcess.running || psProcess.running) return;
    cancelling = false;
    const retry = refreshPending && active;
    refreshPending = false;
    if (retry) refresh();
  }

  onActiveChanged: {
    if (!active) {
      refreshPending = false;
      if (pidstatProcess.running || psProcess.running) cancelling = true;
      pidstatProcess.running = false;
      psProcess.running = false;
    }
  }

  Process {
    id: pidstatProcess
    command: ["pidstat", "-u", "-r", "-d", "-v", "-h", "-p", "ALL", "-o", "JSON", "1", "1"]
    onExited: (exitCode, exitStatus) => {
      if (processService.cancelling) {
        // Drain the cancelled collector before starting a reopened menu's sample.
        Qt.callLater(processService.finishCancellation);
        return;
      }
      if (processService.active && exitCode !== 0) {
        processService.ready = false;
        processService.error = "Process sampling failed";
      }
    }
    stdout: StdioCollector {
      onStreamFinished: {
        if (!processService.active || processService.cancelling) return;
        try {
          processService.samples = Processes.fromPidstat(JSON.parse(text));
          psProcess.exec(psProcess.command);
        } catch (parseError) {
          processService.ready = false;
          processService.error = "Invalid process metrics response";
          console.warn("failed to parse pidstat metrics", parseError);
        }
      }
    }
  }

  Process {
    id: psProcess
    command: ["env", "LC_ALL=C", "ps", "-eo", "pid=,ppid=,pcpu=,rss=,nlwp=,lstart=,comm="]
    onExited: (exitCode, exitStatus) => {
      if (processService.cancelling) {
        Qt.callLater(processService.finishCancellation);
        return;
      }
      if (processService.active && exitCode !== 0) {
        processService.ready = false;
        processService.error = "Process CPU history unavailable";
      }
    }
    stdout: StdioCollector {
      onStreamFinished: {
        if (!processService.active || processService.cancelling) return;
        const metadata = Processes.metadataFromPs(text);
        if (Object.keys(metadata).length === 0) {
          processService.ready = false;
          processService.error = "Process metadata unavailable";
          return;
        }
        const averages = {};
        for (const pid of Object.keys(metadata)) averages[pid] = metadata[pid].cpuAveragePercent;
        processService.metadata = metadata;
        processService.averages = averages;
        processService.ready = true;
      }
    }
  }
}
