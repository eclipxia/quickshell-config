pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// Clipboard history (cliphist): click an entry to copy it, ✕ to delete it.
// Click outside to close. The size is fixed, so it never resizes while open.
PopupWindow {
  id: menu

  required property var theme
  property var entries: []   // [{ id, preview }], newest first
  readonly property int limit: 20

  anchor.edges: Edges.Bottom | Edges.Right
  anchor.gravity: Edges.Bottom | Edges.Left
  anchor.margins.top: 6
  implicitWidth: 380
  implicitHeight: 460
  color: "transparent"
  grabFocus: true

  onVisibleChanged: {
    if (visible) reload();
    else entries = []; // don't keep copied secrets in memory
  }

  function reload() {
    if (!listProcess.running) listProcess.running = true;
  }
  // only the numeric id goes on a command line, never the copied text
  function copy(id) {
    Quickshell.execDetached(["sh", "-c", 'cliphist decode "$1" | wl-copy', "sh", id]);
    menu.visible = false;
  }
  function remove(id) {
    if (changeProcess.running) return;
    changeProcess.command = ["sh", "-c", 'printf "%s\\t\\n" "$1" | cliphist delete', "sh", id];
    changeProcess.running = true;
  }
  function clear() {
    if (changeProcess.running) return;
    changeProcess.command = ["cliphist", "wipe"];
    changeProcess.running = true;
  }

  Process {
    id: listProcess
    command: ["cliphist", "list"]
    stdout: StdioCollector {
      onStreamFinished: {
        if (!menu.visible) return;
        menu.entries = text.split("\n").filter(line => line.indexOf("\t") > 0).slice(0, menu.limit)
          .map(line => ({ "id": line.slice(0, line.indexOf("\t")), "preview": line.slice(line.indexOf("\t") + 1) }));
      }
    }
  }
  Process {
    id: changeProcess
    onExited: menu.reload()
  }

  component Label: Text {
    color: menu.theme.cFg
    font.family: menu.theme.fontFamily
    font.pixelSize: 12
    textFormat: Text.PlainText
    verticalAlignment: Text.AlignVCenter
  }

  Rectangle {
    anchors.fill: parent
    color: menu.theme.cSurface
    border.width: 1
    border.color: menu.theme.cLine

    ColumnLayout {
      anchors.fill: parent
      anchors.margins: 12
      spacing: 8

      RowLayout {
        Layout.fillWidth: true

        Label {
          text: "Clipboard"
          font.pixelSize: 14
          font.bold: true
          Layout.fillWidth: true
        }

        Label {
          text: "Clear all"
          color: menu.theme.cRed
          visible: menu.entries.length > 0

          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: menu.clear()
          }
        }
      }

      ListView {
        id: list
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        model: menu.entries
        ScrollBar.vertical: ScrollBar {}

        delegate: Rectangle {
          id: row
          required property var modelData
          width: list.width - 8
          height: 30
          color: rowArea.containsMouse || removeArea.containsMouse ? menu.theme.cHover : "transparent"

          MouseArea {
            id: rowArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: menu.copy(row.modelData.id)
          }

          Label {
            anchors.left: parent.left
            anchors.right: removeButton.left
            anchors.leftMargin: 8
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            elide: Text.ElideRight
            text: row.modelData.preview
          }

          Label {
            id: removeButton
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: 26
            height: parent.height
            horizontalAlignment: Text.AlignHCenter
            text: "✕"
            color: removeArea.containsMouse ? menu.theme.cRed : menu.theme.cMuted

            MouseArea {
              id: removeArea
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: menu.remove(row.modelData.id)
            }
          }
        }

        Label {
          anchors.centerIn: parent
          visible: list.count === 0
          text: "Nothing copied yet"
          color: menu.theme.cMuted
        }
      }
    }
  }
}
