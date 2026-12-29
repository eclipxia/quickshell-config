import Quickshell
import QtQuick

Scope {
  property int starts: 0
  DisplayService {
    id: service
    executable: "true"
    onBusyChanged: if (busy) starts++
  }
  Timer {
    interval: 100
    running: true
    onTriggered: {
      if (starts !== 1) throw new Error("Display status was not requested at startup: " + starts);
      service.refresh();
      service.request("ddc:4", ["set", "ddc:4", "10"]);
      service.request("ddc:4", ["set", "ddc:4", "20"]);
      service.request("temperature", ["temperature", "4000"]);
      if (service.brightness("ddc:4", 50) !== 20 || service.temperature !== 4000)
        throw new Error("Input did not update immediately");
    }
  }
  Timer {
    interval: 1500
    running: true
    onTriggered: {
      if (starts !== 5 || service.busy || Object.keys(service.pending).length || service.refreshPending) {
        throw new Error("Display command queue did not drain: " + starts);
      }
      if (service.error !== "Display controls are unavailable") throw new Error("Missing read error");
      console.log("DISPLAY_SERVICE_TEST_PASS");
      Qt.quit();
    }
  }
}
