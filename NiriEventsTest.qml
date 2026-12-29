import Quickshell
import QtQuick
import "NiriEvents.js" as NiriEvents

Scope {
  id: testRoot

  property int failures: 0

  function check(condition, label) {
    if (!condition) {
      failures += 1;
      console.warn("NIRI_EVENTS_TEST failed", label);
    }
  }

  function run() {
    let workspaces = NiriEvents.applyWorkspaces([], {
      "WorkspacesChanged": {
        "workspaces": [
          { "id": 1, "output": "DP-1", "is_active": true, "is_focused": true, "is_urgent": false, "active_window_id": 10 },
          { "id": 2, "output": "DP-1", "is_active": false, "is_focused": false, "is_urgent": false, "active_window_id": null },
          { "id": 3, "output": "HDMI-A-1", "is_active": true, "is_focused": false, "is_urgent": false, "active_window_id": 20 }
        ]
      }
    });
    workspaces = NiriEvents.applyWorkspaces(workspaces, {
      "WorkspaceActivated": { "id": 2, "focused": true }
    });
    check(workspaces[0].is_active === false && workspaces[0].is_focused === false, "deactivate old workspace");
    check(workspaces[1].is_active === true && workspaces[1].is_focused === true, "activate focused workspace");
    check(workspaces[2].is_active === true && workspaces[2].is_focused === false, "preserve other output");

    workspaces = NiriEvents.applyWorkspaces(workspaces, {
      "WorkspaceUrgencyChanged": { "id": 3, "urgent": true }
    });
    workspaces = NiriEvents.applyWorkspaces(workspaces, {
      "WorkspaceActiveWindowChanged": { "workspace_id": 2, "active_window_id": 11 }
    });
    check(workspaces[2].is_urgent === true, "workspace urgency");
    check(workspaces[1].active_window_id === 11, "workspace active window");

    let windows = NiriEvents.applyWindows([], {
      "WindowsChanged": {
        "windows": [
          { "id": 10, "title": "First", "workspace_id": 1, "is_focused": true, "is_urgent": false },
          { "id": 20, "title": "Second", "workspace_id": 3, "is_focused": false, "is_urgent": false }
        ]
      }
    });
    windows = NiriEvents.applyWindows(windows, {
      "WindowOpenedOrChanged": {
        "window": { "id": 20, "title": "Updated", "workspace_id": 2, "is_focused": true, "is_urgent": false }
      }
    });
    check(windows[0].is_focused === false, "clear old window focus");
    check(windows[1].title === "Updated" && windows[1].workspace_id === 2, "replace changed window");

    windows = NiriEvents.applyWindows(windows, {
      "WindowUrgencyChanged": { "id": 10, "urgent": true }
    });
    windows = NiriEvents.applyWindows(windows, {
      "WindowFocusChanged": { "id": 10 }
    });
    check(windows[0].is_urgent === true && windows[0].is_focused === true, "window urgency and focus");
    check(windows[1].is_focused === false, "clear changed window focus");

    const beforeLayout = windows;
    windows = NiriEvents.applyWindows(windows, {
      "WindowLayoutsChanged": { "changes": [[10, { "window_size": [100, 100] }]] }
    });
    check(windows === beforeLayout, "ignore layout-only event");
    windows = NiriEvents.applyWindows(windows, { "WindowClosed": { "id": 20 } });
    check(windows.length === 1 && windows[0].id === 10, "close window");

    let layouts = NiriEvents.applyKeyboardLayouts(null, {
      "KeyboardLayoutsChanged": {
        "keyboard_layouts": { "names": ["English", "German"], "current_idx": 0 }
      }
    });
    layouts = NiriEvents.applyKeyboardLayouts(layouts, {
      "KeyboardLayoutSwitched": { "idx": 1 }
    });
    check(layouts.names.length === 2 && layouts.current_idx === 1, "keyboard layout switch");

    console.log("NIRI_EVENTS_TEST", failures === 0, failures);
    Qt.quit();
  }

  Timer {
    interval: 0
    running: true
    onTriggered: testRoot.run()
  }
}
