import Quickshell
import QtQuick
import QtTest

Scope {
  id: root
  property bool ready: false
  property int starts: 0
  QtObject { id: screenFixture; signal geometryChanged() }
  DisplayLayoutService {
    id: service
    executable: String(Qt.resolvedUrl("./tests/fake-displayctl")).replace(/^file:\/\//, "")
    configPath: ""
    screens: [screenFixture]
    onBusyChanged: if (busy) root.starts++
  }
  Timer { interval: 400; running: true; onTriggered: root.ready = true }
  TestCase {
    name: "DisplayLayoutService"
    when: root.ready
    function check(value, message) {
      if (!value) console.error("Layout service assertion:", qtest_results.functionName, message || "condition failed", service.error);
      verify(value, message || "condition failed");
    }
    function equal(actual, expected, message) {
      if (actual !== expected) console.error("Layout service comparison:", qtest_results.functionName, String(actual), "expected", String(expected), service.error);
      compare(actual, expected, message || "values differ");
    }
    function test_initial_discovery_and_idle() {
      tryCompare(service, "busy", false, 2000);
      equal(service.error, "");
      equal(service.outputs.length, 2);
      equal(service.focusedOutput, "HDMI-A-1");
      const worker = qtest_results.findChild(service, "displayLayoutWorker");
      equal(worker.command[3], "--modes", "Startup explicitly selects fresh preferred modes");
      equal(worker.command[4], "--mode-exclusions");
      equal(worker.command[5], "[]");
      const starts = root.starts;
      wait(400);
      equal(root.starts, starts, "No layout polling while idle");
    }
    function test_geometry_notifications_and_hotplug() {
      tryCompare(service, "busy", false, 2000);
      let starts = root.starts;
      screenFixture.geometryChanged();
      screenFixture.geometryChanged();
      screenFixture.geometryChanged();
      tryCompare(root, "starts", starts + 1);
      tryCompare(service, "busy", false);
      equal(root.starts, starts + 1, "Coalesced geometry changes restore the saved setup");
      const worker = qtest_results.findChild(service, "displayLayoutWorker");
      equal(worker.command[2], "reflow", "Live geometry changes must not undo a new rotation");
      starts = root.starts;
      service.screens = [];
      tryCompare(root, "starts", starts + 1);
      tryCompare(service, "busy", false);
      equal(root.starts, starts + 1, "Hotplug triggers discovery");
      equal(worker.command[2], "restore", "Reconnect restores the saved orientation");
    }
    function test_move_optimism_undo_and_refresh_coalescing() {
      tryCompare(service, "busy", false);
      check(service.moveOutput("HDMI-A-1", 0, -1080));
      equal(service.outputs.find(output => output.name === "HDMI-A-1").y, -1080);
      check(!service.moveOutput("DP-1", 500, 500), "Do not queue competing moves");
      tryCompare(service, "busy", false, 2000);
      check(service.canUndo);
      service.undo();
      tryCompare(service, "busy", false, 2000);
      equal(service.outputs.find(output => output.name === "HDMI-A-1").x, 1920);
      equal(service.history.length, 0);
      const starts = root.starts;
      service.refresh(true);
      service.refresh();
      service.refresh();
      wait(700);
      equal(root.starts, starts + 1);
      check(!service.busy);
    }
    function test_shell_compiles() {
      if (Quickshell.env("QT_QPA_PLATFORM") === "offscreen") {
        skip("The complete bar requires a Wayland layer-shell compositor");
        return;
      }
      const component = Qt.createComponent("shell.qml");
      if (component.status !== Component.Ready) console.error(component.errorString());
      equal(component.status, Component.Ready);
    }
    function cleanupTestCase() {
      if (qtest_results.failCount) console.error("DISPLAY_LAYOUT_SERVICE_TEST_FAIL");
      else console.log("DISPLAY_LAYOUT_SERVICE_TEST_PASS", "startup discovery, no idle polling, immediate input, serialized commands, undo, coalesced refresh");
      Qt.quit();
    }
  }
}
