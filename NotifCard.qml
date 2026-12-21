import Quickshell
import Quickshell.Widgets
import Quickshell.Services.Notifications
import QtQuick

// One notification. Click = expand/collapse details, middle-click = default action.
Rectangle {
  id: card
  required property var notif
  required property var theme
  property real s: 1
  property bool expanded: false
  property var arrived: new Date()
  signal toggled()
  signal closed()          // user dismissed it

  readonly property bool hovered: hoverArea.containsMouse || closeArea.containsMouse
  readonly property color accent: notif.urgency === NotificationUrgency.Critical ? theme.cRed
                                : notif.urgency === NotificationUrgency.Low ? "#808080" : theme.cFg
  readonly property int pad: Math.round(10 * s)
  readonly property var acts: notif.actions.filter(a => a.identifier !== "default")

  radius: 0
  color: hovered ? "#222222" : theme.cSurface
  border.color: "#3a3a3a"
  border.width: 1
  implicitHeight: col.implicitHeight + pad * 2

  function iconSrc() {
    if (notif.image) return notif.image;
    const i = notif.appIcon;
    if (!i) return "";
    if (i.startsWith("/") || i.startsWith("file:")) return i;
    return Quickshell.iconPath(i, true);
  }
  function activateDefault() {
    const d = notif.actions.find(a => a.identifier === "default") || notif.actions[0];
    if (d) card.invoke(d);
  }
  function invoke(a) {
    a.invoke();
    if (!notif.resident) notif.dismiss();
  }

  // urgency stripe
  Rectangle { width: 4; height: parent.height; color: card.accent }

  MouseArea {
    id: hoverArea
    anchors.fill: parent
    hoverEnabled: true
    acceptedButtons: Qt.LeftButton | Qt.MiddleButton
    onClicked: m => m.button === Qt.MiddleButton ? card.activateDefault() : card.toggled()
  }

  Column {
    id: col
    anchors { left: parent.left; right: parent.right; top: parent.top; margins: card.pad }
    anchors.leftMargin: card.pad + 4
    spacing: Math.round(4 * card.s)

    // header: icon, app, time, chevron, close
    Item {
      width: parent.width
      height: Math.round(20 * card.s)
      Image {
        id: icon
        width: parent.height; height: width
        sourceSize: Qt.size(width * 2, height * 2)
        source: card.iconSrc()
        visible: source != "" && status === Image.Ready
        fillMode: Image.PreserveAspectFit
      }
      Text {
        visible: !icon.visible
        width: parent.height
        anchors.verticalCenter: parent.verticalCenter
        text: "󰂚"; color: card.accent
        font.family: card.theme.fontFamily; font.pixelSize: Math.round(14 * card.s)
      }
      Text {
        anchors { left: parent.left; leftMargin: parent.height + 8; right: meta.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
        text: (card.notif.appName || "Notification").toUpperCase()
        elide: Text.ElideRight
        color: card.accent; font.bold: true
        font.family: card.theme.fontFamily; font.pixelSize: Math.round(11 * card.s)
      }
      Row {
        id: meta
        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
        spacing: Math.round(8 * card.s)
        Text {
          text: Qt.formatDateTime(card.arrived, "HH:mm")
          color: "#808080"
          font.family: card.theme.fontFamily; font.pixelSize: Math.round(11 * card.s)
        }
        Text {
          text: card.expanded ? "󰅃" : "󰅀"
          color: "#808080"
          font.family: card.theme.fontFamily; font.pixelSize: Math.round(12 * card.s)
        }
        Text {
          text: "󰅖"
          color: closeArea.containsMouse ? card.theme.cRed : "#808080"
          font.family: card.theme.fontFamily; font.pixelSize: Math.round(13 * card.s)
          MouseArea {
            id: closeArea
            anchors.fill: parent; anchors.margins: -4
            hoverEnabled: true
            onClicked: { card.notif.dismiss(); card.closed(); }
          }
        }
      }
    }

    Text {
      visible: text !== ""
      width: parent.width
      text: card.notif.summary
      color: card.theme.cFg; font.bold: true
      font.family: card.theme.fontFamily; font.pixelSize: Math.round(13 * card.s)
      wrapMode: Text.Wrap
      maximumLineCount: card.expanded ? 50 : 1
      elide: Text.ElideRight
    }

    Text {
      visible: text !== ""
      width: parent.width
      text: card.notif.body.replace(/\n/g, "<br>")
      textFormat: Text.StyledText
      color: "#c8cae0"
      font.family: card.theme.fontFamily; font.pixelSize: Math.round(12 * card.s)
      wrapMode: Text.Wrap
      maximumLineCount: card.expanded ? 200 : 2
      elide: Text.ElideRight
      linkColor: card.theme.cCyan
      onLinkActivated: link => Qt.openUrlExternally(link)
    }

    // details (expanded only)
    Text {
      visible: card.expanded
      width: parent.width
      text: (card.notif.desktopEntry ? card.notif.desktopEntry + "  ·  " : "")
            + Qt.formatDateTime(card.arrived, "ddd d MMM HH:mm:ss")
            + "  ·  " + (card.notif.urgency === NotificationUrgency.Critical ? "critical"
                        : card.notif.urgency === NotificationUrgency.Low ? "low" : "normal")
      color: "#808080"
      font.family: card.theme.fontFamily; font.pixelSize: Math.round(10 * card.s)
      elide: Text.ElideRight
    }

    // actions: always visible if present, so they're one click away
    Flow {
      visible: card.acts.length > 0
      width: parent.width
      spacing: Math.round(6 * card.s)
      Repeater {
        model: card.acts
        delegate: Rectangle {
          required property var modelData
          width: lbl.implicitWidth + Math.round(18 * card.s)
          height: Math.round(24 * card.s)
          radius: 0
          color: btn.containsMouse ? "#3a3a3a" : "transparent"
          border.color: btn.containsMouse ? card.accent : "#3a3a3a"
          border.width: 1
          Text {
            id: lbl
            anchors.centerIn: parent
            text: modelData.text
            color: card.theme.cFg
            font.family: card.theme.fontFamily; font.pixelSize: Math.round(11 * card.s)
          }
          MouseArea { id: btn; anchors.fill: parent; hoverEnabled: true; onClicked: card.invoke(modelData) }
        }
      }
    }
  }
}
