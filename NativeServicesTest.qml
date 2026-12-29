import Quickshell
import QtQuick
import "." as Bar

Scope {
  Bar.AudioService {
    id: audio
  }

  Bar.MediaService {
    id: media
  }

  Timer {
    interval: 1500
    running: true
    onTriggered: {
      console.log(
        "NATIVE_SERVICE_TEST",
        audio.ready,
        audio.sinks.length,
        audio.sources.length,
        audio.defaultSink !== null,
        audio.defaultSource !== null,
        media.ready,
        media.playerName
      );
      Qt.quit();
    }
  }
}
