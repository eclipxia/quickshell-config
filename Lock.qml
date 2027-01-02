import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Pam
import QtQuick
import QtQuick.Effects

Scope {
  id: lock

  property bool locked: false
  // Off NixOS the system's PAM and Nix's do not mix, so a lock made here could
  // never be opened again: run the system's own swaylock instead.
  readonly property bool external: Quickshell.env("QS_FOREIGN") === "1"
  property string buffer: ""
  property string status: ""
  property bool busy: false
  property color cSurface: "#282a36"
  property color cFg: "#f8f8f2"
  property color cPurple: "#bd93f9"
  property color cPink: "#ff79c6"
  property color cRed: "#ff5555"
  property color cGreen: "#50fa7b"
  property string fontFamily: "JetBrainsMono Nerd Font"
  property string wallpaper: "file://" + Quickshell.env("HOME") + "/Pictures/wallpaper.png"

  IpcHandler {
    target: "lock"
    function lock(): void { lock.engage(); }
  }

  function engage() {
    if (external) Quickshell.execDetached(["swaylock", "-f"]);
    else locked = true;
  }

  PamContext {
    id: pam
    config: "swaylock"
    onPamMessage: {
      if (responseRequired) respond(lock.buffer);
    }
    onCompleted: result => {
      lock.busy = false;
      lock.buffer = "";
      if (result === PamResult.Success) {
        lock.status = "";
        lock.locked = false;
      } else {
        lock.status = "Wrong password";
      }
    }
  }

  WlSessionLock {
    locked: lock.locked

    WlSessionLockSurface {
      id: surf
      readonly property real s: screen.height / 1080

      Image {
        id: bg
        anchors.fill: parent
        source: lock.wallpaper
        fillMode: Image.PreserveAspectCrop
        visible: false
      }
      MultiEffect {
        anchors.fill: parent
        source: bg
        autoPaddingEnabled: false
        blurEnabled: true
        blur: 1.0
        blurMax: 64
        brightness: -0.25
        saturation: -0.1
      }
      Rectangle { anchors.fill: parent; color: "#bb161616" }

      Item {
        id: content
        anchors.fill: parent

        Timer {
          id: tick
          property date now: new Date()
          interval: 1000; running: true; repeat: true
          onTriggered: now = new Date()
        }

        Column {
          anchors.horizontalCenter: parent.horizontalCenter
          anchors.verticalCenter: parent.verticalCenter
          anchors.verticalCenterOffset: -Math.round(60 * surf.s)
          spacing: Math.round(6 * surf.s)

          Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: Qt.formatDateTime(tick.now, "HH:mm")
            color: lock.cFg
            font.family: lock.fontFamily
            font.pixelSize: Math.round(140 * surf.s)
            font.bold: true
          }
          Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: Qt.formatDateTime(tick.now, "dddd, MMMM d")
            color: lock.cPurple
            font.family: lock.fontFamily
            font.pixelSize: Math.round(26 * surf.s)
          }

          Item { width: 1; height: Math.round(40 * surf.s) }

          // password pill
          Rectangle {
            id: field
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.round(340 * surf.s)
            height: Math.round(52 * surf.s)
            radius: 0
            color: Qt.rgba(0.157, 0.165, 0.212, 0.85)
            border.width: 2
            border.color: lock.status !== "" ? lock.cRed : (lock.buffer.length > 0 ? lock.cPink : lock.cPurple)
            Behavior on border.color { ColorAnimation { duration: 150 } }

            SequentialAnimation {
              id: shake
              NumberAnimation { target: field; property: "anchors.horizontalCenterOffset"; to: 14; duration: 50 }
              NumberAnimation { target: field; property: "anchors.horizontalCenterOffset"; to: -14; duration: 80 }
              NumberAnimation { target: field; property: "anchors.horizontalCenterOffset"; to: 8; duration: 60 }
              NumberAnimation { target: field; property: "anchors.horizontalCenterOffset"; to: 0; duration: 50 }
            }
            Connections {
              target: lock
              function onStatusChanged() { if (lock.status !== "") shake.restart(); }
            }

            Text {
              anchors.centerIn: parent
              visible: lock.buffer.length === 0
              text: lock.busy ? "Checking…" : "  Enter password"
              color: "#6272a4"
              font.family: lock.fontFamily
              font.pixelSize: Math.round(16 * surf.s)
            }
            Row {
              anchors.centerIn: parent
              spacing: Math.round(8 * surf.s)
              Repeater {
                model: Math.min(lock.buffer.length, 20)
                delegate: Rectangle {
                  width: Math.round(12 * surf.s); height: width; radius: 0
                  color: lock.cPink
                }
              }
            }
          }

          Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: lock.status
            color: lock.cRed
            font.family: lock.fontFamily
            font.pixelSize: Math.round(15 * surf.s)
            height: Math.round(20 * surf.s)
          }
        }

        Text {
          anchors.horizontalCenter: parent.horizontalCenter
          anchors.bottom: parent.bottom
          anchors.bottomMargin: Math.round(30 * surf.s)
          text: "󰌾  " + Quickshell.env("USER")
          color: "#6272a4"
          font.family: lock.fontFamily
          font.pixelSize: Math.round(16 * surf.s)
        }

        // key input
        Item {
          anchors.fill: parent
          focus: true
          Component.onCompleted: forceActiveFocus()
          Keys.onPressed: event => {
            if (lock.busy) return;
            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
              if (lock.buffer.length > 0) {
                lock.busy = true;
                lock.status = "";
                pam.start();
              }
            } else if (event.key === Qt.Key_Backspace) {
              lock.buffer = (event.modifiers & Qt.ControlModifier) ? "" : lock.buffer.slice(0, -1);
              lock.status = "";
            } else if (event.key === Qt.Key_Escape) {
              lock.buffer = "";
              lock.status = "";
            } else if (event.text.length > 0 && event.text.charCodeAt(0) >= 32) {
              lock.buffer += event.text;
              lock.status = "";
            }
          }
        }
      }
    }
  }
}
