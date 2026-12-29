import Quickshell
import QtQuick
import QtTest

Scope {
  id: testRoot
  property bool ready: false
  Timer { interval: 100; running: true; onTriggered: testRoot.ready = true }
  AudioShareService { id: sharing; executable: Qt.resolvedUrl("tests/audio-share-fixture").toString().substring(7) }
  ProcessService { id: processes; active: false }
  AudioService { id: audio }

  TestCase {
    name: "MenuServices"
    when: testRoot.ready
    property string phase: "lookup"

    function test_lifecycle() {
      phase = "idle sharing";
      let statusStarts = 0;
      sharing.refreshingChanged.connect(() => { if (sharing.refreshing) statusStarts++; });
      wait(50);
      compare(statusStarts, 0);
      sharing.refresh();
      compare(statusStarts, 0);
      sharing.active = true;
      phase = "active sharing";
      tryCompare(sharing, "available", true);
      compare(statusStarts, 1);
      sharing.active = false;
      phase = "closed sharing";
      wait(5200);
      compare(statusStarts, 1);

      // A requested toggle must finish even after its menu is destroyed.
      sharing.active = true;
      phase = "pending command";
      tryCompare(sharing, "busy", false);
      sharing.setEnabled(false);
      sharing.active = false;
      tryCompare(sharing, "busy", true);
      phase = "complete pending command";
      tryCompare(sharing, "pending", false);
      tryCompare(sharing, "busy", false);
      const completedStarts = statusStarts;
      wait(600);
      compare(statusStarts, completedStarts);

      processes.refresh();
      phase = "inactive processes";
      verify(!processes.running);
      processes.active = true;
      phase = "cancel processes";
      processes.refresh();
      tryCompare(processes, "running", true);
      processes.active = false;
      tryCompare(processes, "running", false);
      wait(1200);
      verify(!processes.ready);
      compare(processes.error, "");
      processes.active = true;
      phase = "reopen processes";
      processes.refresh();
      tryCompare(processes, "ready", true);
      processes.active = false;
      verify(processes.ready);

      phase = "rapid process reopen";
      processes.ready = false;
      for (let index = 0; index < 3; index++) {
        processes.active = true;
        processes.refresh();
        wait(20);
        processes.active = false;
      }
      processes.active = true;
      processes.refresh();
      tryCompare(processes, "ready", true);
      compare(processes.error, "");
      processes.active = false;

      compare(audio.trackedNodes.length, 2);
      phase = "audio tracking";
      compare(audio.trackedNodes[0], audio.defaultSink);
      compare(audio.trackedNodes[1], audio.defaultSource);
      compare(audio.sinks.length, 0);
      compare(audio.sources.length, 0);
      compare(audio.playbackStreams.length, 0);
      compare(audio.recordingStreams.length, 0);
      audio.playbackActive = true;
      tryCompare(audio, "ready", true);
      tryCompare(audio, "mixerReady", true);
      verify(audio.trackedNodes.includes(audio.defaultSink));
      audio.playbackActive = false;
      audio.recordingActive = true;
      verify(audio.trackedNodes.includes(audio.defaultSource));
      audio.recordingActive = false;
      compare(audio.trackedNodes.length, 2);
      console.log("MENU_SERVICES_TEST_PASS");
    }

    function cleanupTestCase() {
      if (qtest_results.failCount > 0) console.error("MENU_SERVICES_TEST_FAIL", phase);
      Qt.quit();
    }
  }
}
