pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// Clipboard history (cliphist): click an entry to copy it, ✕ to delete it.
// Centred on one screen. Arrows or Ctrl+J/K move, Enter copies, Delete removes, Esc or a
// click outside closes.
PanelWindow {
  id: menu

  required property var theme
  property var entries: []   // [{ id, preview }], newest first
  readonly property int limit: 20
  // copied images are decoded here for their previews, while the menu is open
  readonly property string previewDir: Quickshell.env("XDG_RUNTIME_DIR") + "/quickshell-clipboard"

  anchors {
    top: true
    bottom: true
    left: true
    right: true
  }
  exclusionMode: ExclusionMode.Ignore
  color: "transparent"
  visible: false
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.keyboardFocus: visible ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
  WlrLayershell.namespace: "quickshell-clipboard"

  onVisibleChanged: {
    if (visible) reload();
    else {
      entries = []; // don't keep copied secrets in memory
      Quickshell.execDetached(["rm", "-rf", "--", previewDir]);
      list.currentIndex = 0;
    }
  }

  // the selected entry in full, for the pane under the list
  readonly property var current: entries[list.currentIndex]
  readonly property bool currentIsImage: !!current && /^\[\[ binary data .* (png|jpe?g|bmp|gif|webp) /.test(current.preview)
  property string fullText: ""
  onCurrentChanged: readCurrent()
  function readCurrent() {
    fullText = "";
    textProcess.running = false;
    if (!current || currentIsImage) return;
    textProcess.command = ["sh", "-c", 'cliphist decode "$1" | head -c 20000', "sh", current.id];
    textProcess.running = true;
  }

  function toggle(outputName) {
    if (visible) {
      visible = false;
      return;
    }
    const target = Quickshell.screens.find(candidate => candidate.name === outputName) || Quickshell.screens[0];
    if (!target) return;
    screen = target;
    visible = true;
    list.forceActiveFocus();
  }
  function copyCurrent() {
    if (list.currentIndex >= 0 && list.currentIndex < entries.length) copy(entries[list.currentIndex].id);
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
        const selected = Math.max(0, list.currentIndex);
        menu.entries = text.split("\n").filter(line => line.indexOf("\t") > 0).slice(0, menu.limit)
          .map(line => ({ "id": line.slice(0, line.indexOf("\t")), "preview": line.slice(line.indexOf("\t") + 1) }));
        list.currentIndex = Math.min(selected, menu.entries.length - 1);
      }
    }
  }
  Process {
    id: textProcess
    stdout: StdioCollector {
      onStreamFinished: if (menu.visible) menu.fullText = text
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

  MouseArea {
    anchors.fill: parent
    onClicked: menu.visible = false
  }

  Rectangle {
    objectName: "clipboardCard"
    anchors.centerIn: parent
    width: 760
    height: 600
    color: menu.theme.cSurface
    border.width: 1
    border.color: menu.theme.cLine

    // keeps clicks on the card from reaching the backdrop
    MouseArea {
      anchors.fill: parent
    }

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
        focus: true
        highlightMoveDuration: 0
        keyNavigationWraps: true
        Keys.onEscapePressed: menu.visible = false
        Keys.onPressed: event => {
          if (!(event.modifiers & Qt.ControlModifier)) return;
          if (event.key === Qt.Key_J) list.incrementCurrentIndex();
          else if (event.key === Qt.Key_K) list.decrementCurrentIndex();
          else return;
          event.accepted = true;
        }
        Keys.onReturnPressed: menu.copyCurrent()
        Keys.onEnterPressed: menu.copyCurrent()
        Keys.onDeletePressed: if (currentIndex >= 0 && currentIndex < count) menu.remove(menu.entries[currentIndex].id)
        ScrollBar.vertical: ScrollBar {}

        delegate: Rectangle {
          id: row
          required property var modelData
          required property int index
          width: list.width - 8
          // cliphist lists an image as "[[ binary data 12 KiB png 64x64 ]]"
          readonly property bool isImage: /^\[\[ binary data .* (png|jpe?g|bmp|gif|webp) /.test(modelData.preview)
          property string image: ""
          height: isImage ? 80 : 30
          color: ListView.isCurrentItem || rowArea.containsMouse || removeArea.containsMouse ? menu.theme.cHover : "transparent"

          // only the numeric id goes on the command line
          Process {
            running: row.isImage
            command: ["sh", "-c", 'umask 077; mkdir -p "$1" && cliphist decode "$2" > "$1/$2"', "sh", menu.previewDir, row.modelData.id]
            onExited: code => { if (code === 0) row.image = "file://" + menu.previewDir + "/" + row.modelData.id; }
          }

          Image {
            visible: row.isImage
            anchors.left: parent.left
            anchors.leftMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            width: 128
            height: 72
            asynchronous: true
            cache: false
            fillMode: Image.PreserveAspectFit
            sourceSize.width: 256
            source: row.image
          }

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
            anchors.leftMargin: row.isImage ? 144 : 8
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            elide: Text.ElideRight
            text: row.isImage ? row.modelData.preview.replace(/^\[\[ binary data (.*) \]\]$/, "$1") : row.modelData.preview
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

      Rectangle {
        Layout.fillWidth: true
        Layout.preferredHeight: 220
        visible: !!menu.current
        color: "transparent"
        border.width: 1
        border.color: menu.theme.cLine

        ScrollView {
          id: fullView
          anchors.fill: parent
          anchors.margins: 10
          visible: !menu.currentIsImage
          clip: true
          contentWidth: availableWidth

          Text {
            width: fullView.availableWidth
            wrapMode: Text.Wrap
            textFormat: Text.PlainText
            color: menu.theme.cFg
            font.family: menu.theme.fontFamily
            font.pixelSize: 13
            text: menu.fullText
          }
        }

        Image {
          anchors.fill: parent
          anchors.margins: 6
          visible: menu.currentIsImage
          asynchronous: true
          cache: false
          fillMode: Image.PreserveAspectFit
          sourceSize.height: 440
          source: visible && list.currentItem ? list.currentItem.image : ""
        }
      }
    }
  }
}
