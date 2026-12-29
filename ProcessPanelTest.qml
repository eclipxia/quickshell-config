import Quickshell
import Quickshell.Io
import QtQuick
import QtTest
import "Processes.js" as Processes

Scope {
  id: testRoot
  property bool ready: false
  readonly property var baseItems: makeItems()

  function makeItems() {
    let ps = "42 20 12.5 1048576 4 Sat Oct 17 10:00:00 2026 helium-renderer-with-a-long-name\n"
      + "20 10 0.5 262144 8 Sat Oct 17 09:00:00 2026 helium browser parent\n"
      + "10 1 0.1 32768 2 Sat Oct 17 08:00:00 2026 systemd-user\n"
      + "1 0 0.0 8192 1 Sat Oct 17 07:00:00 2026 systemd\n";
    const samples = [{ pid: 42, cpuNowPercent: 99.5, diskReadMiBps: 2.25, diskWriteMiBps: 0.5, diskMiBps: 2.75 }];
    for (let i = 0; i < 10; i++) {
      ps += (100 + i) + " 1 0.0 16384 1 Sat Oct 17 10:00:00 2026 worker-" + i + "\n";
      samples.push({ pid: 100 + i, cpuNowPercent: 50 - i, diskReadMiBps: 0, diskWriteMiBps: 0, diskMiBps: 0 });
    }
    return Processes.withMetadata(samples, Processes.metadataFromPs(ps));
  }

  QtObject {
    id: fixture
    property var allItems: testRoot.baseItems
    property bool running: false
    property bool ready: true
    readonly property var state: ({
      ready: ready, error: "", networkAvailable: false,
      networkMessage: "Per-process network I/O requires privileged accounting",
      items: allItems.slice().sort((a, b) => Number(b.cpuNowPercent || 0) - Number(a.cpuNowPercent || 0)).slice(0, 10)
    })
    function find(pid, startedAt) { return Processes.find(allItems, pid, startedAt); }
  }

  PanelWindow {
    id: window
    screen: Quickshell.screens.find(screen => screen.name === "HEADLESS-1")
    implicitWidth: 462
    implicitHeight: 550
    anchors { top: true; left: true }
    exclusiveZone: 0
    visible: true
    color: "#242528"
    ProcessPanel {
      id: panel
      anchors.top: parent.top
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.margins: 13
      service: fixture
    }
  }
  Timer { interval: 250; running: true; onTriggered: testRoot.ready = true }
  Process {
    id: screenshot
    property int exitCode: -1
    onExited: code => exitCode = code
  }

  TestCase {
    name: "ProcessPanel"
    when: testRoot.ready

    function checkTest(body) {
      try { body(); }
      catch (error) {
        console.error("PROCESS_PANEL_TEST_ERROR", qtest_results.functionName, error.stack);
        throw error;
      }
    }

    function child(name) {
      function visualChild(item) {
        if (item.objectName === name) return item;
        for (const nested of item.children || []) {
          const match = visualChild(nested);
          if (match) return match;
        }
        return null;
      }
      const item = visualChild(panel);
      verify(item !== null, name);
      return item;
    }

    function capture(name) {
      wait(100);
      screenshot.exec(["grim", "-o", "HEADLESS-1", "/tmp/quickshell-processes-" + name + ".png"]);
      tryCompare(screenshot, "running", false);
      compare(screenshot.exitCode, 0);
    }

    function init() {
      fixture.allItems = testRoot.baseItems;
      fixture.ready = true;
      panel.showList();
      panel.visible = true;
      window.implicitWidth = 462;
      wait(100);
    }

    function test_ancestry_navigation() {
      checkTest(ancestryNavigation);
    }

    function ancestryNavigation() {
      verify(!fixture.state.items.some(item => item.pid === 20));
      capture("list");
      const row = child("process-row-42");
      mouseClick(row, 5, row.height / 2);
      compare(panel.current.pid, 42);
      compare(panel.parentProcess.pid, 20);
      capture("detail");
      mouseClick(child("process-detail-parent"));
      compare(panel.current.pid, 20);
      compare(panel.current.memoryMiB, 256);
      mouseClick(child("process-detail-parent"));
      compare(panel.current.pid, 10);
      mouseClick(child("process-detail-parent"));
      compare(panel.current.pid, 1);
      compare(panel.parentProcess, null);
      mouseClick(child("process-back"));
      compare(panel.current.pid, 10);
      mouseClick(child("process-back"));
      compare(panel.current.pid, 20);
      mouseClick(child("process-back"));
      compare(panel.current.pid, 42);
      mouseClick(child("process-back"));
      compare(panel.selection, null);
      mouseClick(child("process-parent-42"));
      compare(panel.current.pid, 20);
      mouseClick(child("process-list"));
      compare(panel.selection, null);
    }

    function test_live_updates_exit_and_pid_reuse() {
      checkTest(liveUpdates);
    }

    function liveUpdates() {
      panel.openProcess(fixture.find(42));
      fixture.allItems = fixture.allItems.map(item => item.pid === 42 ? Object.assign({}, item, { cpuNowPercent: 88 }) : item);
      compare(panel.current.cpuNowPercent, 88);
      fixture.ready = false;
      compare(panel.current, null);
      compare(panel.parentProcess, null);
      verify(!child("process-exited").visible);
      fixture.ready = true;
      compare(panel.current.cpuNowPercent, 88);
      fixture.allItems = fixture.allItems.filter(item => item.pid !== 42);
      compare(panel.current, null);
      verify(child("process-exited").visible);
      fixture.allItems = fixture.allItems.concat([Object.assign({}, Processes.find(testRoot.baseItems, 42), { startedAt: "another start", command: "reused PID" })]);
      compare(panel.current, null);
      compare(panel.parentProcess.pid, 20);
      fixture.allItems = fixture.allItems.map(item => item.pid === 20 ? Object.assign({}, item, { startedAt: "reused parent PID" }) : item);
      compare(panel.parentProcess, null);
      panel.visible = false;
      compare(panel.selection, null);
    }

    function test_narrow_layout() {
      checkTest(narrowLayout);
    }

    function narrowLayout() {
      window.implicitWidth = 356;
      wait(100);
      capture("narrow-list");
      panel.openProcess(fixture.find(42));
      wait(100);
      capture("narrow-detail");
      verify(panel.width <= 330);
    }

    function cleanupTestCase() {
      if (qtest_results.failCount > 0) console.error("PROCESS_PANEL_TEST_FAIL");
      else console.log("PROCESS_PANEL_TEST_PASS", "clicks, three parent levels, back, live updates, exit, PID reuse, desktop and narrow screenshots");
      Qt.quit();
    }
  }
}
