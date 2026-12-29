import Quickshell
import Quickshell.Io
import QtQuick

Scope {
  id: service
  property bool active: false
  property string executable: "/run/current-system/sw/bin/audio-share"
  property bool available: false
  property string peer: "midi-desktop"
  property string state: "inactive"
  property bool reportedEnabled: false
  property var desired: undefined
  readonly property bool enabled: desired === undefined ? reportedEnabled : desired
  readonly property bool pending: desired !== undefined
  readonly property bool refreshing: status.running
  readonly property bool busy: status.running || command.running
  property string error: ""
  property double requestedAt: 0
  property var queued: undefined
  property int revision: 0
  property int statusRevision: 0

  Component.onCompleted: if (active) Qt.callLater(refresh)
  onActiveChanged: {
    if (active) Qt.callLater(refresh);
    else if (!pending) status.running = false;
  }
  function refresh() {
    if ((active || pending) && !status.running && !command.running) {
      statusRevision = revision;
      status.running = true;
    }
  }
  function setEnabled(value) {
    desired = value;
    revision++;
    requestedAt = Date.now();
    error = "";
    if (command.running) { queued = value; return; }
    command.command = [executable, value ? "on" : "off"];
    command.running = true;
  }
  Timer {
    interval: service.pending ? 500 : 5000
    running: (service.active && service.available) || service.pending
    repeat: true
    onTriggered: service.refresh()
  }
  Process {
    id: status
    command: [service.executable, "status"]
    stdout: StdioCollector {
      onStreamFinished: {
        if (!service.active && !service.pending) return;
        try {
          const value = JSON.parse(text);
          service.available = value.available;
          service.peer = value.peer || "midi-desktop";
          service.state = value.state;
          service.reportedEnabled = value.enabled;
          if (!service.pending && value.state === "failed") service.error = "Audio sharing connection failed";
          if (service.pending && service.statusRevision === service.revision) {
            if ((service.desired && value.state === "active") || (!service.desired && value.state === "inactive")) {
              service.desired = undefined;
            } else if (value.state === "failed" || Date.now() - service.requestedAt > 65000) {
              service.error = "Audio sharing could not connect";
              service.desired = undefined;
            }
          }
        } catch (_) {
          if (service.pending) { service.error = "Audio sharing status is unavailable"; service.desired = undefined; }
        }
      }
    }
  }
  Process {
    id: command
    stderr: StdioCollector { onStreamFinished: if (text.trim()) service.error = text.trim() }
    onExited: (code) => {
      if (code !== 0) {
        service.desired = undefined;
        if (!service.error) service.error = "Audio sharing request failed";
      }
      if (service.queued !== undefined) {
        const value = service.queued;
        service.queued = undefined;
        Qt.callLater(() => service.setEnabled(value));
      } else Qt.callLater(service.refresh);
    }
  }
}
