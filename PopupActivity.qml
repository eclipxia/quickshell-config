import Quickshell

Scope {
  id: activity

  property var panels: ({})
  readonly property bool systemActive: any("system")
  readonly property bool processesActive: any("processes")
  readonly property bool clockActive: any("clock")
  readonly property bool volumeActive: any("volume")
  readonly property bool microphoneActive: any("microphone")
  readonly property bool workspaceActive: any("workspace")

  function any(kind) {
    return Object.keys(panels).some(output => panels[output][kind] === true);
  }

  function update(output, state) {
    if (JSON.stringify(panels[output]) === JSON.stringify(state)) return;
    const next = Object.assign({}, panels);
    next[output] = state;
    panels = next;
  }

  function remove(output) {
    const next = Object.assign({}, panels);
    delete next[output];
    panels = next;
  }
}
