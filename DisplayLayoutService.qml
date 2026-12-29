import Quickshell
import Quickshell.Io
import QtQuick

Scope {
  id: service
  property string executable: Quickshell.shellDir + "/bin/displayctl"
  property var screens: Quickshell.screens
  property string configPath: "/etc/niri/config.kdl"
  property string modeExclusions: Quickshell.env("DISPLAYCTL_MODE_EXCLUSIONS") || "[]"
  property string focusedOutputName: ""
  property string reportedFocus: ""
  readonly property string focusedOutput: focusedOutputName || reportedFocus
  property var outputs: []
  property string error: ""
  property bool restorePending: false
  property bool reflowPending: false
  property bool refreshPending: false
  property var pendingMove: null
  property var history: []
  property bool commandInFlight: false
  property bool responseValid: false
  readonly property bool busy: commandInFlight || worker.running
  readonly property bool canUndo: history.length > 0 && !busy
  signal topologyChanged()

  Component.onCompleted: refresh(true)
  onScreensChanged: {
    history = [];
    topologyChanged();
    refresh(true);
  }

  function refresh(restore) {
    if (!busy) error = "";
    refreshPending = true;
    if (restore === true) restorePending = true;
    debounce.restart();
  }
  function reflow() {
    reflowPending = true;
    refresh();
  }
  function moveOutput(name, x, y, remember) {
    if (busy || pendingMove) return false;
    const output = outputs.find(output => output.name === name);
    if (!output || (output.x === x && output.y === y)) return false;
    if (remember !== false) history = history.concat([{ name: name, x: output.x, y: output.y }]).slice(-20);
    outputs = outputs.map(current => current.name === name ? Object.assign({}, current, { x: Math.round(x), y: Math.round(y) }) : current);
    pendingMove = ["move", name, String(Math.round(x)), String(Math.round(y))];
    error = "";
    debounce.stop();
    drain();
    return true;
  }
  function undo() {
    if (!canUndo) return;
    const previous = history[history.length - 1];
    history = history.slice(0, -1);
    moveOutput(previous.name, previous.x, previous.y, false);
  }
  function drain() {
    if (busy) return;
    let args;
    if (pendingMove) { args = pendingMove; pendingMove = null; }
    else if (restorePending) {
      args = ["restore", "--modes", "--mode-exclusions", modeExclusions];
      restorePending = false; reflowPending = false; refreshPending = false;
    }
    else if (reflowPending) { args = ["reflow"]; reflowPending = false; refreshPending = false; }
    else if (refreshPending) { args = ["status"]; refreshPending = false; }
    else return;
    commandInFlight = true;
    responseValid = false;
    worker.command = [executable, "layout"].concat(args);
    worker.running = true;
  }

  Timer { id: debounce; interval: 200; onTriggered: service.drain() }
  Variants {
    model: service.screens
    Scope {
      required property var modelData
      Connections {
        target: modelData
        function onGeometryChanged() { service.reflow(); }
      }
    }
  }
  FileView {
    path: service.configPath
    watchChanges: service.configPath !== ""
    onFileChanged: { reload(); service.refresh(true); }
  }
  Process {
    id: worker
    objectName: "displayLayoutWorker"
    stdout: StdioCollector {
      onStreamFinished: {
        if (!text.trim()) return;
        try {
          const state = JSON.parse(text);
          if (!Array.isArray(state.outputs)) throw new Error("Invalid display layout");
          service.outputs = state.outputs;
          service.reportedFocus = state.focused || "";
          service.responseValid = true;
        } catch (_) { service.error = "Display layout is unavailable"; }
      }
    }
    stderr: StdioCollector { onStreamFinished: if (text.trim()) service.error = text.trim() }
    onExited: exitCode => {
      if (exitCode !== 0 || !service.responseValid) {
        service.history = [];
        if (command[2] === "move") service.refreshPending = true;
        if (!service.error) service.error = "Could not change the display layout";
      }
      service.commandInFlight = false;
      if (!debounce.running) Qt.callLater(service.drain);
    }
  }
}
