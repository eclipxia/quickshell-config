import Quickshell
import QtQuick
import QtTest
import "Processes.js" as Processes

Scope {
  id: testRoot

  property bool ready: false
  Timer { interval: 50; running: true; onTriggered: testRoot.ready = true }
  ProcessService { id: service; active: false }

  TestCase {
    name: "ProcessService"
    when: testRoot.ready

    function test_metadata_and_parent_lookup() {
      const metadata = Processes.metadataFromPs(
        "   42 20 12.5 1048576 4 Sat Oct 17 10:00:00 2026 renderer with spaces\n"
        + "20 1 0.5 262144 8 Sat Oct 17 09:00:00 2026 browser\n"
        + "1 0 0.0 1024 1 Sat Oct 17 08:00:00 2026 systemd\ninvalid response\n");
      compare(Object.keys(metadata).length, 3);
      compare(metadata["42"].command, "renderer with spaces");
      compare(metadata["42"].parentPid, 20);
      compare(metadata["42"].memoryMiB, 1024);
      const samples = Processes.fromPidstat({ sysstat: { hosts: [{ statistics: [{
        "task-cpu-load": [{ PID: 42, UID: 1000, cpu: 73, cmd: "renderer" }],
        "task-memory": [{ PID: 42, RSS: 900000 }],
        "kernel": [{ PID: 42, threads: 4 }],
        "io": [{ PID: 42, "kB_rd/s": 2048, "kB_wr/s": 1024 }]
      }] }] } });
      const all = Processes.withMetadata(samples, metadata);
      const top = Processes.ranked(all, { "42": 12.5, "20": 0.5 }, "cpu-now", 1);
      compare(top.length, 1);
      compare(top[0].pid, 42);
      compare(top[0].parentCommand, "browser");
      compare(top[0].diskReadMiBps, 2);
      const parent = Processes.find(all, top[0].parentPid, top[0].parentStartedAt);
      verify(parent !== null);
      compare(parent.pid, 20);
      verify(!parent.usageAvailable);
      compare(parent.memoryMiB, 256);
      compare(Processes.find(all, 1).parentCommand, "kernel");
      compare(Processes.find(all, 42, "another start time"), null);
      compare(Processes.find(all, 999), null);
      compare(Object.keys(Processes.metadataFromPs("")).length, 0);
    }

    function test_live_sampling_and_idle_guard() {
      service.refresh();
      verify(!service.running);
      service.active = true;
      service.refresh();
      tryCompare(service, "ready", true, 10000);
      compare(service.error, "");
      verify(service.allItems.length > 0);
      for (const item of service.state.items) {
        verify(item.pid > 0);
        verify(item.parentPid >= 0);
        verify(item.startedAt.length > 0);
        verify(item.parentCommand.length > 0);
        verify(service.find(item.pid, item.startedAt) !== null);
      }
      const fields = { "cpu-now": "cpuNowPercent", "cpu-average": "cpuAveragePercent", memory: "memoryMiB", threads: "threads", disk: "diskMiBps" };
      for (const sort in fields) {
        const items = Processes.ranked(service.allItems, service.averages, sort, 10);
        verify(items.length <= 10);
        for (let i = 1; i < items.length; i++) {
          verify(Number(items[i - 1][fields[sort]] || 0) >= Number(items[i][fields[sort]] || 0));
        }
      }
      service.active = false;
      tryCompare(service, "running", false);
      service.refresh();
      verify(!service.running);
    }

    function cleanupTestCase() {
      if (qtest_results.failCount > 0) console.error("PROCESS_SERVICE_TEST_FAIL");
      else console.log("PROCESS_SERVICE_TEST_PASS", "parent metadata, out-of-list lookup, live samples, sorting, idle guard");
      Qt.quit();
    }
  }
}
