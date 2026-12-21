import Quickshell
import Quickshell.Widgets
import QtQuick

// Tray context menu. Hover an entry with a "›" to fly out its submenu (recursively).
// Clicking outside closes everything (xdg popup grab). Clicking a submenu parent or a
// checkable entry keeps the menu open; plain actions close it.
PopupWindow {
  id: pw
  required property var theme
  required property var menu          // QsMenuHandle (root) or QsMenuEntry (submenu)
  property real s: 1
  property var trayItem: null         // only set on the root menu (adds header / Open / Kill)
  property var parentWin: null
  property real ax: 0
  property real ay: 0
  property var rootMenu: null         // null on the root
  property var openEntry: null        // entry whose submenu is currently flown out
  readonly property var top: rootMenu ? rootMenu : pw

  anchor.window: parentWin
  anchor.rect.x: ax
  anchor.rect.y: ay
  implicitWidth: Math.round(230 * s)
  implicitHeight: col.implicitHeight + Math.round(10 * s)
  color: "transparent"
  grabFocus: true
  property var child: null

  // QML can't instantiate its own type declaratively, so submenus are created on demand
  function setOpen(entry, item) {
    if (entry === openEntry) return;
    if (child) { child.visible = false; child.destroy(); child = null; }
    openEntry = entry;
    if (!entry) return;
    child = Qt.createComponent("TrayMenu.qml").createObject(pw, {
      theme: pw.theme, s: pw.s, menu: entry, parentWin: pw, rootMenu: pw.top,
      ax: pw.width - 2, ay: item.mapToItem(null, 0, 0).y - Math.round(5 * pw.s), visible: true
    });
  }
  onVisibleChanged: if (!visible) setOpen(null, null)

  QsMenuOpener { id: opener; menu: pw.menu }

  Rectangle {
    anchors.fill: parent
    color: pw.theme.cSurface
    radius: 0
    border.color: "#3a3a3a"
    border.width: 1

    Column {
      id: col
      anchors.fill: parent
      anchors.margins: Math.round(5 * pw.s)
      spacing: Math.round(2 * pw.s)

      // root only: which app this is
      Row {
        visible: pw.trayItem !== null
        height: visible ? Math.round(28 * pw.s) : 0
        leftPadding: 8
        spacing: 8
        IconImage {
          anchors.verticalCenter: parent.verticalCenter
          implicitSize: Math.round(16 * pw.s)
          source: pw.trayItem ? pw.trayItem.icon : ""
        }
        Text {
          anchors.verticalCenter: parent.verticalCenter
          width: col.width - Math.round(40 * pw.s)
          text: pw.trayItem ? (pw.trayItem.tooltipTitle || pw.trayItem.title || pw.trayItem.id) : ""
          color: pw.theme.cPurple; font.bold: true
          font.family: pw.theme.fontFamily; font.pixelSize: Math.round(13 * pw.s)
          elide: Text.ElideRight
        }
      }
      Rectangle { visible: pw.trayItem !== null; width: col.width; height: visible ? 1 : 0; color: "#3a3a3a" }

      Repeater {
        model: opener.children
        delegate: Item {
          id: ent
          required property var modelData
          width: col.width
          height: modelData.isSeparator ? 1 + Math.round(6 * pw.s) : Math.round(28 * pw.s)

          Rectangle {
            visible: ent.modelData.isSeparator
            anchors.centerIn: parent
            width: parent.width; height: 1; color: "#3a3a3a"
          }

          Rectangle {
            visible: !ent.modelData.isSeparator
            anchors.fill: parent
            radius: 0
            opacity: ent.modelData.enabled ? 1 : 0.4
            color: (area.containsMouse || pw.openEntry === ent.modelData) && ent.modelData.enabled ? "#3a3a3a" : "transparent"
            Text {
              anchors { left: parent.left; leftMargin: 8; right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
              text: (ent.modelData.buttonType !== QsMenuButtonType.None
                      ? (ent.modelData.checkState === Qt.Unchecked ? "󰄱  " : "󰄬  ") : "")
                    + ent.modelData.text
              color: pw.theme.cFg
              font.family: pw.theme.fontFamily; font.pixelSize: Math.round(13 * pw.s)
              elide: Text.ElideRight
            }
            Text {
              visible: ent.modelData.hasChildren
              anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
              text: "›"
              color: pw.theme.cCyan
              font.family: pw.theme.fontFamily; font.pixelSize: Math.round(15 * pw.s)
            }
            MouseArea {
              id: area
              anchors.fill: parent
              hoverEnabled: true
              onEntered: pw.setOpen((ent.modelData.hasChildren && ent.modelData.enabled) ? ent.modelData : null, ent)
              onClicked: {
                if (!ent.modelData.enabled) return;
                if (ent.modelData.hasChildren) { pw.setOpen(ent.modelData, ent); return; }
                ent.modelData.triggered();
                if (ent.modelData.buttonType === QsMenuButtonType.None) pw.top.visible = false;
              }
            }
          }
        }
      }

      // root only: open / kill
      Rectangle { visible: pw.trayItem !== null && opener.children.count > 0; width: col.width; height: visible ? 1 : 0; color: "#3a3a3a" }
      Repeater {
        model: pw.trayItem ? [
          { label: "󰏌  Open", tint: pw.theme.cFg, kill: false },
          { label: "  Kill " + (pw.trayItem.title || pw.trayItem.id), tint: pw.theme.cRed, kill: true }
        ] : []
        delegate: Rectangle {
          required property var modelData
          width: col.width
          height: Math.round(28 * pw.s)
          radius: 0
          color: extra.containsMouse ? "#3a3a3a" : "transparent"
          Text {
            anchors { left: parent.left; leftMargin: 8; right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
            text: modelData.label; color: modelData.tint; elide: Text.ElideRight
            font.family: pw.theme.fontFamily; font.pixelSize: Math.round(13 * pw.s)
          }
          MouseArea {
            id: extra
            anchors.fill: parent
            hoverEnabled: true
            onEntered: pw.setOpen(null, null)
            onClicked: {
              pw.visible = false;
              if (modelData.kill)
                Quickshell.execDetached([Quickshell.env("HOME") + "/.config/quickshell/kill-tray.sh", pw.trayItem.id]);
              else pw.trayItem.activate();
            }
          }
        }
      }
    }
  }
}
