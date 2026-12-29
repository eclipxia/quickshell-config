import Quickshell
import QtQuick

Scope {
  AudioShareService { id: service; executable: "/run/current-system/sw/bin/false" }
  Timer {
    interval: 100
    running: true
    onTriggered: {
      if (service.enabled || service.available) throw new Error("Sharing must default to off");
      service.setEnabled(true);
      if (!service.enabled || !service.pending) throw new Error("Sharing toggle did not respond immediately");
      service.setEnabled(false);
      if (service.enabled) throw new Error("Cannot cancel a pending connection");
    }
  }
  Timer {
    interval: 1000
    running: true
    onTriggered: {
      if (service.enabled || service.pending || service.error === "") throw new Error("Failed request did not recover");
      console.log("AUDIO_SHARE_SERVICE_TEST_PASS");
      Qt.quit();
    }
  }
}
