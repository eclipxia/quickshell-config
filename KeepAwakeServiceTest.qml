import Quickshell
import Quickshell.Io
import QtQuick
import "." as Bar

Scope {
  id: test
  property int cycles: 0

  Bar.KeepAwakeService {
    id: service
    Component.onCompleted: enabled = true
    onReadyChanged: if (ready) check.running = true
    onErrorChanged: if (error) {
      console.error("KEEP_AWAKE_TEST FAIL", error);
      Qt.quit();
    }
  }

  Process {
    id: check
    command: ["systemd-inhibit", "--list", "--no-pager"]
    stdout: StdioCollector {
      onStreamFinished: {
        if (!text.includes("Keep awake enabled")) {
          console.error("KEEP_AWAKE_TEST FAIL missing inhibitor");
          Qt.quit();
          return;
        }
        service.enabled = false;
        released.start();
      }
    }
  }

  Timer {
    id: released
    interval: 100
    repeat: true
    onTriggered: {
      if (service.stopping) return;
      stop();
      test.cycles += 1;
      if (test.cycles < 2) service.enabled = true;
      else {
        console.log("KEEP_AWAKE_TEST PASS: acquired and released twice");
        Qt.quit();
      }
    }
  }

  Timer {
    interval: 10000
    running: true
    onTriggered: {
      console.error("KEEP_AWAKE_TEST FAIL timeout");
      Qt.quit();
    }
  }
}
