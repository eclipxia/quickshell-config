import Quickshell
import Quickshell.Io
import QtQuick
import "NiriEvents.js" as NiriEvents

Scope {
  id: testRoot

  property var workspaces: []
  property var windows: []
  property var keyboardLayouts: ({
    "names": [],
    "current_idx": -1
  })
  property bool receivedWorkspaces: false
  property bool receivedWindows: false
  property bool receivedKeyboardLayouts: false
  property bool completed: false

  function handleEvent(data) {
    const event = JSON.parse(String(data).trim());
    if (event.WorkspacesChanged !== undefined) {
      receivedWorkspaces = true;
    }
    if (event.WindowsChanged !== undefined) {
      receivedWindows = true;
    }
    if (event.KeyboardLayoutsChanged !== undefined) {
      receivedKeyboardLayouts = true;
    }

    workspaces = NiriEvents.applyWorkspaces(workspaces, event);
    windows = NiriEvents.applyWindows(windows, event);
    keyboardLayouts = NiriEvents.applyKeyboardLayouts(keyboardLayouts, event);
    if (!completed && receivedWorkspaces && receivedWindows && receivedKeyboardLayouts) {
      completed = true;
      console.log(
        "NIRI_EVENT_STREAM_TEST",
        workspaces.length,
        windows.length,
        keyboardLayouts.names.length
      );
      Qt.quit();
    }
  }

  Process {
    command: ["sh", "./bin/niri-msg", "--json", "event-stream"]
    Component.onCompleted: exec(command)
    stdout: SplitParser {
      splitMarker: "\n"
      onRead: data => testRoot.handleEvent(data)
    }
  }

  Timer {
    interval: 5000
    running: true
    onTriggered: {
      console.warn("NIRI_EVENT_STREAM_TEST timeout");
      Qt.quit();
    }
  }
}
