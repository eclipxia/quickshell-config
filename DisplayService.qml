import Quickshell
import Quickshell.Io
import QtQuick

Scope {
  id: service
  property string executable: Quickshell.shellDir + "/bin/displayctl"
  property var displays: []
  property int reportedTemperature: 6500
  readonly property int temperature: optimistic.temperature === undefined ? reportedTemperature : optimistic.temperature
  property bool temperatureAvailable: false
  property string error: ""
  property var pending: ({})
  property var optimistic: ({})
  property int revision: 0
  property int statusRevision: 0
  property bool refreshPending: false
  property bool discoverPending: false
  readonly property bool busy: statusProcess.running || commandProcess.running

  Component.onCompleted: Qt.callLater(service.refresh)

  function refresh(discover) {
    refreshPending = true;
    if (discover === true) discoverPending = true;
    drain();
  }
  function request(key, args) {
    const desired = Object.assign({}, optimistic);
    if (args[0] === "set") desired[key] = Number(args[2]);
    if (args[0] === "temperature") desired.temperature = Number(args[1]);
    optimistic = desired;
    revision++;
    const next = Object.assign({}, pending);
    next[key] = args;
    pending = next;
    debounce.restart();
  }
  function brightness(id, reported) {
    return optimistic[id] === undefined ? reported : optimistic[id];
  }
  function drain() {
    if (busy || debounce.running) return;
    const keys = Object.keys(pending);
    if (keys.length) {
      const key = keys[0];
      const args = pending[key];
      const next = Object.assign({}, pending);
      delete next[key];
      pending = next;
      error = "";
      commandProcess.command = [executable].concat(args);
      commandProcess.running = true;
    } else if (refreshPending) {
      refreshPending = false;
      statusRevision = revision;
      statusProcess.command = [executable, "status"].concat(discoverPending ? ["--detect"] : []);
      discoverPending = false;
      statusProcess.running = true;
    }
  }
  Timer { id: debounce; interval: 180; onTriggered: service.drain() }
  Process {
    id: statusProcess
    command: [service.executable, "status"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          const state = JSON.parse(text);
          service.displays = state.displays;
          service.temperatureAvailable = state.temperature !== null;
          if (service.temperatureAvailable) service.reportedTemperature = state.temperature;
          // An older read must not replace input entered while it was running.
          if (service.statusRevision === service.revision && Object.keys(service.pending).length === 0)
            service.optimistic = ({});
          if (!service.error) service.error = state.errors.join("\n");
        } catch (_) { service.error = "Display controls are unavailable"; }
      }
    }
    stderr: StdioCollector { onStreamFinished: if (text.trim()) service.error = text.trim() }
    onExited: Qt.callLater(service.drain)
  }
  Process {
    id: commandProcess
    stderr: StdioCollector { onStreamFinished: if (text.trim()) service.error = text.trim() }
    onExited: {
      service.refreshPending = true;
      Qt.callLater(service.drain);
    }
  }
}
