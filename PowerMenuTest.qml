import Quickshell
import QtQuick
import QtTest

Scope {
  id: testRoot
  property var shell: null
  property bool ready: false
  Component.onCompleted: {
    const component = Qt.createComponent("shell.qml");
    if (component.status !== Component.Ready) throw new Error(component.errorString());
    shell = component.createObject(testRoot, { niriMsgBin: "", metricsBin: "", workspaceThumbnailBin: "" });
    const fixture = String(Qt.resolvedUrl("tests/fake-displayctl")).replace(/^file:\/\//, "");
    const layout = tests.child(shell, "displayLayoutService");
    layout.executable = fixture;
    layout.configPath = "";
    tests.child(shell, "displayService").executable = fixture;
    tests.child(shell, "powerService").executable = String(Qt.resolvedUrl("tests/fake-power-command")).replace(/^file:\/\//, "");
  }
  Timer { interval: 500; running: true; onTriggered: testRoot.ready = true }

  TestCase {
    id: tests
    name: "PowerMenu"
    when: testRoot.ready
    property string phase: "startup"

    function child(parent, name) {
      const object = qtest_results.findChild(parent, name);
      verify(object !== null, name);
      return object;
    }

    function test_clicks_use_tracked_requests() {
      try { checkClicks(); }
      catch (error) {
        console.error("POWER_MENU_TEST_DETAIL", phase, error.stack);
        throw error;
      }
    }

    function checkClicks() {
      phase = "find bar";
      const bar = child(testRoot.shell, "bar-HEADLESS-1");
      const widget = child(bar, "powerWidget");
      const loader = child(bar, "powerPopupLoader");
      const service = child(testRoot.shell, "powerService");
      widget.open = true;
      widget.entered();
      phase = "open menu";
      tryVerify(() => loader.item !== null);
      tryCompare(loader.item, "visible", true);
      wait(250);
      const reboot = child(loader.item, "powerAction-reboot");
      widget.entered();
      mouseClick(reboot, reboot.width / 2, reboot.height / 2);
      phase = "reboot error";
      tryCompare(service, "error", "Interactive authentication required.");
      widget.open = true;
      widget.entered();
      tryVerify(() => loader.item !== null);
      tryCompare(loader.item, "visible", true);
      wait(250);
      const error = child(loader.item, "powerError");
      verify(error.visible);
      compare(error.text, service.error);

      const shutdown = child(loader.item, "powerAction-shutdown");
      phase = "shutdown success";
      mouseClick(shutdown, shutdown.width / 2, shutdown.height / 2);
      tryCompare(service, "busy", false);
      compare(service.error, "");
      tryCompare(widget, "open", false);
    }

    function cleanupTestCase() {
      if (qtest_results.failCount > 0) console.error("POWER_MENU_TEST_FAIL");
      else console.log("POWER_MENU_TEST_PASS", "reboot click, visible failure, successful shutdown click closes popup; all power commands mocked");
      Qt.quit();
    }
  }
}
