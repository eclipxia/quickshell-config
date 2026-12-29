import Quickshell
import QtQuick
import QtTest

Scope {
  PopupActivity { id: activity }

  TestCase {
    name: "PopupActivity"
    when: true

    function initiallyIdle() {
      verify(!activity.systemActive);
      verify(!activity.processesActive);
      verify(!activity.clockActive);
      verify(!activity.volumeActive);
      verify(!activity.microphoneActive);
      verify(!activity.workspaceActive);
    }

    function multipleOutputs() {
      activity.update("DP-1", { system: true, processes: true, clock: true, volume: true });
      activity.update("DP-2", { system: true, microphone: true, workspace: true });
      verify(activity.systemActive);
      verify(activity.processesActive);
      verify(activity.clockActive);
      verify(activity.volumeActive);
      verify(activity.microphoneActive);
      verify(activity.workspaceActive);
      activity.update("DP-1", {});
      verify(activity.systemActive);
      verify(!activity.processesActive);
      verify(!activity.clockActive);
      verify(!activity.volumeActive);
      activity.remove("DP-2");
      verify(!activity.systemActive);
      verify(!activity.microphoneActive);
      verify(!activity.workspaceActive);
      activity.remove("DP-1");
    }

    function repeatedState() {
      const state = { volume: true };
      activity.update("DP-1", state);
      const snapshot = activity.panels;
      activity.update("DP-1", state);
      compare(activity.panels, snapshot);
      activity.remove("DP-1");
      verify(!activity.volumeActive);
    }

    function test_lifecycle() {
      initiallyIdle();
      multipleOutputs();
      repeatedState();
      console.log("POPUP_ACTIVITY_TEST_PASS");
    }

    function cleanupTestCase() { Qt.quit(); }
  }
}
