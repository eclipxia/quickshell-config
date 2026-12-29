.pragma library

function items(value) {
  return Array.isArray(value) ? value : [];
}

function applyWorkspaces(current, event) {
  const workspaces = items(current);
  if (!event) {
    return workspaces;
  }

  if (event.WorkspacesChanged !== undefined) {
    return items(event.WorkspacesChanged.workspaces);
  }

  if (event.WorkspaceUrgencyChanged !== undefined) {
    const update = event.WorkspaceUrgencyChanged;
    return updateWorkspace(workspaces, update.id, workspace => Object.assign({}, workspace, {
      "is_urgent": update.urgent
    }));
  }

  if (event.WorkspaceActivated !== undefined) {
    const update = event.WorkspaceActivated;
    const activated = workspaces.find(workspace => workspace.id === update.id);
    if (!activated) {
      return workspaces;
    }

    let changed = false;
    const next = workspaces.map(workspace => {
      const isActive = workspace.output === activated.output
        ? workspace.id === update.id
        : workspace.is_active;
      const isFocused = update.focused ? workspace.id === update.id : workspace.is_focused;
      if (isActive === workspace.is_active && isFocused === workspace.is_focused) {
        return workspace;
      }

      changed = true;
      return Object.assign({}, workspace, {
        "is_active": isActive,
        "is_focused": isFocused
      });
    });
    return changed ? next : workspaces;
  }

  if (event.WorkspaceActiveWindowChanged !== undefined) {
    const update = event.WorkspaceActiveWindowChanged;
    return updateWorkspace(workspaces, update.workspace_id, workspace => Object.assign({}, workspace, {
      "active_window_id": update.active_window_id
    }));
  }

  return workspaces;
}

function updateWorkspace(workspaces, id, update) {
  let changed = false;
  const next = workspaces.map(workspace => {
    if (workspace.id !== id) {
      return workspace;
    }

    changed = true;
    return update(workspace);
  });
  return changed ? next : workspaces;
}

function applyWindows(current, event) {
  const windows = items(current);
  if (!event) {
    return windows;
  }

  if (event.WindowsChanged !== undefined) {
    return items(event.WindowsChanged.windows);
  }

  if (event.WindowOpenedOrChanged !== undefined) {
    const updated = event.WindowOpenedOrChanged.window;
    if (!updated) {
      return windows;
    }

    let found = false;
    const next = windows.map(window => {
      if (window.id === updated.id) {
        found = true;
        return updated;
      }
      if (updated.is_focused && window.is_focused) {
        return Object.assign({}, window, { "is_focused": false });
      }
      return window;
    });
    if (!found) {
      next.push(updated);
    }
    return next;
  }

  if (event.WindowClosed !== undefined) {
    const id = event.WindowClosed.id;
    const next = windows.filter(window => window.id !== id);
    return next.length === windows.length ? windows : next;
  }

  if (event.WindowFocusChanged !== undefined) {
    const id = event.WindowFocusChanged.id;
    let changed = false;
    const next = windows.map(window => {
      const isFocused = id !== null && id !== undefined && window.id === id;
      if (isFocused === window.is_focused) {
        return window;
      }
      changed = true;
      return Object.assign({}, window, { "is_focused": isFocused });
    });
    return changed ? next : windows;
  }

  if (event.WindowLayoutsChanged !== undefined) {
    return event.WindowLayoutsChanged.changes.reduce(
      (next, change) => updateWindow(next, change[0], window => Object.assign({}, window, {
        "layout": change[1]
      })), windows);
  }

  if (event.WindowUrgencyChanged !== undefined) {
    const update = event.WindowUrgencyChanged;
    return updateWindow(windows, update.id, window => Object.assign({}, window, {
      "is_urgent": update.urgent
    }));
  }

  return windows;
}

function updateWindow(windows, id, update) {
  let changed = false;
  const next = windows.map(window => {
    if (window.id !== id) {
      return window;
    }

    changed = true;
    return update(window);
  });
  return changed ? next : windows;
}

function applyKeyboardLayouts(current, event) {
  const layouts = current || {
    "names": [],
    "current_idx": -1
  };
  if (!event) {
    return layouts;
  }

  if (event.KeyboardLayoutsChanged !== undefined) {
    return event.KeyboardLayoutsChanged.keyboard_layouts || layouts;
  }

  if (event.KeyboardLayoutSwitched !== undefined) {
    return Object.assign({}, layouts, {
      "current_idx": event.KeyboardLayoutSwitched.idx
    });
  }

  return layouts;
}
