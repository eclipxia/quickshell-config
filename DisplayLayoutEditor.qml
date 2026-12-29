pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "DisplayLayout.js" as Geometry

ColumnLayout {
  id: editor
  required property var service
  property color textColor: "#ffffff"
  property color mutedColor: "#aaaaaa"
  property color highlightColor: "#3a3b3f"
  property color backgroundColor: "#202020"
  property color errorColor: "#d95b5b"
  property string selectedOutput: ""
  property string draggedOutput: ""
  property var preview: null
  property var frozenViewport: null
  property string error: ""
  readonly property bool dragging: draggedOutput !== ""
  readonly property var outputs: service.outputs || []
  readonly property var selected: outputs.find(output => output.name === selectedOutput) || null
  readonly property var view: frozenViewport || Geometry.viewport(outputs, canvas.width, canvas.height)
  spacing: 7
  Component.onCompleted: selectFocused()
  onOutputsChanged: {
    if (dragging) cancelDrag();
    if (!outputs.some(output => output.name === selectedOutput)) selectFocused();
  }
  Connections {
    target: editor.service
    function onFocusedOutputChanged() { if (!editor.dragging) editor.selectFocused(); }
  }

  function selectFocused() {
    selectedOutput = outputs.some(output => output.name === service.focusedOutput) ? service.focusedOutput : (outputs[0]?.name || "");
  }
  function beginDrag(name) {
    if (service.busy) return false;
    selectedOutput = name;
    frozenViewport = view;
    draggedOutput = name;
    preview = null;
    error = "";
    return true;
  }
  function updateDrag(x, y) {
    if (dragging) preview = Geometry.snap(outputs, draggedOutput, x, y, 14 / view.scale);
  }
  function finishDrag() {
    const name = draggedOutput;
    const position = preview;
    cancelDrag();
    if (!position) return;
    if (!position.valid) { error = "Displays must touch without overlapping"; return; }
    service.moveOutput(name, position.x, position.y);
  }
  function cancelDrag() { draggedOutput = ""; preview = null; frozenViewport = null; }

  component LayoutText: Text {
    textFormat: Text.PlainText
    font.family: "Inter"
    font.pixelSize: 12
    color: editor.textColor
    elide: Text.ElideRight
  }
  component IconButton: ToolButton {
    id: button
    required property string glyph
    required property string description
    implicitWidth: 28
    implicitHeight: 26
    padding: 3
    contentItem: LayoutText { text: button.glyph; font.family: "Symbols Nerd Font Mono"; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter; opacity: button.enabled ? 1 : 0.4 }
    background: Rectangle { color: button.hovered ? editor.highlightColor : "transparent"; radius: 3 }
    ToolTip.visible: hovered
    ToolTip.text: description
    Accessible.name: description
  }
  RowLayout {
    Layout.fillWidth: true
    LayoutText { text: "Layout"; font.weight: Font.DemiBold; Layout.fillWidth: true }
    IconButton { objectName: "selectFocusedDisplay"; glyph: "\uf05b"; description: "Select focused display"; enabled: editor.outputs.length > 0; onClicked: editor.selectFocused() }
    IconButton { objectName: "undoDisplayMove"; glyph: "\uf0e2"; description: "Undo display move"; enabled: editor.service.canUndo; onClicked: editor.service.undo() }
    IconButton { objectName: "refreshDisplays"; glyph: "\uf021"; description: "Detect displays"; enabled: !editor.service.busy; onClicked: { editor.error = ""; editor.service.error = ""; editor.service.refresh(); } }
  }
  Rectangle {
    id: canvas
    objectName: "displayLayoutCanvas"
    Layout.fillWidth: true
    implicitHeight: 190
    color: Qt.darker(editor.backgroundColor, 1.15)
    border.color: editor.highlightColor
    radius: 3
    clip: true
    Repeater {
      model: editor.outputs
      Rectangle {
        id: tile
        required property var modelData
        readonly property bool moving: editor.draggedOutput === modelData.name
        readonly property var position: moving && editor.preview ? editor.preview : modelData
        x: editor.view.x + position.x * editor.view.scale
        y: editor.view.y + position.y * editor.view.scale
        width: modelData.width * editor.view.scale
        height: modelData.height * editor.view.scale
        z: moving ? 2 : 1
        radius: 3
        border.width: editor.selectedOutput === modelData.name ? 2 : 1
        border.color: moving && editor.preview && !editor.preview.valid ? editor.errorColor
          : editor.selectedOutput === modelData.name ? editor.textColor : editor.mutedColor
        color: editor.highlightColor
        Column {
          anchors.centerIn: parent
          width: Math.max(0, parent.width - 12)
          spacing: 3
          LayoutText { width: parent.width; text: tile.modelData.name; horizontalAlignment: Text.AlignHCenter; font.weight: Font.DemiBold; font.pixelSize: 11 }
          LayoutText { width: parent.width; text: tile.modelData.name === editor.service.focusedOutput ? "Focused" : tile.modelData.model; horizontalAlignment: Text.AlignHCenter; font.pixelSize: 10; color: editor.mutedColor }
        }
        MouseArea {
          id: dragArea
          objectName: "displayTile_" + tile.modelData.name
          anchors.fill: parent
          hoverEnabled: true
          enabled: !editor.service.busy
          cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
          preventStealing: true
          property point startPointer
          property point startPosition
          onPressed: mouse => {
            if (!editor.beginDrag(tile.modelData.name)) return;
            startPointer = mapToItem(canvas, mouse.x, mouse.y);
            startPosition = Qt.point(tile.modelData.x, tile.modelData.y);
          }
          onPositionChanged: mouse => {
            if (!pressed || !editor.dragging) return;
            const point = mapToItem(canvas, mouse.x, mouse.y);
            if (Math.hypot(point.x - startPointer.x, point.y - startPointer.y) < 3 && !editor.preview) return;
            editor.updateDrag(startPosition.x + (point.x - startPointer.x) / editor.view.scale,
              startPosition.y + (point.y - startPointer.y) / editor.view.scale);
          }
          onReleased: editor.finishDrag()
          onCanceled: editor.cancelDrag()
          ToolTip.visible: containsMouse && !pressed
          ToolTip.text: tile.modelData.model + " (" + tile.modelData.width + " x " + tile.modelData.height + ")"
        }
      }
    }
    LayoutText {
      anchors.centerIn: parent
      width: parent.width - 20
      horizontalAlignment: Text.AlignHCenter
      visible: editor.outputs.length === 0
      text: editor.service.busy ? "Detecting displays..." : "No active displays"
      color: editor.mutedColor
    }
  }
  RowLayout {
    Layout.fillWidth: true
    LayoutText { text: editor.selected ? editor.selected.name : ""; Layout.fillWidth: true }
    LayoutText {
      text: editor.selected ? (editor.dragging && editor.preview ? editor.preview.x + ", " + editor.preview.y : editor.selected.x + ", " + editor.selected.y) : ""
      color: editor.mutedColor
    }
  }
  LayoutText {
    visible: text !== ""
    text: editor.error || editor.service.error
    color: editor.errorColor
    wrapMode: Text.Wrap
    Layout.fillWidth: true
  }
}
