pragma ComponentBehavior: Bound
import Quickshell
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

PopupWindow {
  id: popup
  required property var service
  required property var layoutService
  readonly property bool dragging: layoutEditor.dragging
  readonly property bool scrollable: viewport.contentHeight > viewport.height
  property color backgroundColor: "#202020"
  property color textColor: "#ffffff"
  property color mutedColor: "#aaaaaa"
  property color highlightColor: "#3a3b3f"
  property color shadowColor: "#08090a"
  property int warmTemperature: 4000
  property int maximumHeight: screen ? Math.max(260, screen.height - 80) : 720
  signal entered()
  signal exited()
  anchor.edges: Edges.Bottom | Edges.Right
  anchor.gravity: Edges.Bottom | Edges.Left
  anchor.margins.top: 6
  color: "transparent"
  implicitWidth: screen ? Math.min(410, screen.width - 20) : 410
  implicitHeight: Math.min(Math.ceil(content.implicitHeight) + 36, maximumHeight)
  onVisibleChanged: if (visible) { anchor.updateAnchor(); service.refresh(); layoutService.refresh(); }

  component DisplayLabel: Label {
    font.family: "Inter"
    font.pixelSize: 12
    color: popup.textColor
  }
  component DisplaySlider: Slider {
    id: control
    live: true
    implicitHeight: 18
    background: Rectangle {
      x: control.leftPadding
      y: control.topPadding + control.availableHeight / 2 - height / 2
      width: control.availableWidth
      height: 4
      color: popup.highlightColor
      Rectangle {
        width: control.visualPosition * parent.width
        height: parent.height
        color: control.enabled ? popup.textColor : popup.mutedColor
      }
    }
    handle: Rectangle {
      x: control.leftPadding + control.visualPosition * (control.availableWidth - width)
      y: control.topPadding + control.availableHeight / 2 - height / 2
      implicitWidth: 8
      implicitHeight: 14
      color: control.enabled ? popup.textColor : popup.mutedColor
    }
  }
  Rectangle {
    x: 2
    y: 3
    width: frame.width
    height: frame.height
    color: popup.shadowColor
    opacity: 0.42
  }
  Rectangle {
    id: frame
    objectName: "displayPopupFrame"
    width: popup.implicitWidth - 10
    height: popup.implicitHeight - 10
    color: popup.backgroundColor
    HoverHandler {
      id: popupHover
      onHoveredChanged: if (hovered) popup.entered(); else popup.exited()
    }
    Flickable {
      id: viewport
      objectName: "displayPopupViewport"
      anchors.fill: parent
      anchors.margins: 13
      contentWidth: width
      contentHeight: content.implicitHeight
      boundsBehavior: Flickable.StopAtBounds
      flickableDirection: Flickable.VerticalFlick
      interactive: popup.scrollable
      clip: true
      ScrollBar.vertical: ScrollBar {
        id: scrollBar
        objectName: "displayPopupScrollBar"
        policy: popup.scrollable ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
      }
      ColumnLayout {
        id: content
        width: viewport.width - (popup.scrollable ? scrollBar.width + 4 : 0)
        spacing: 10
        DisplayLabel {
          text: "Displays"
          color: popup.textColor
          font.pixelSize: 14
          font.weight: Font.DemiBold
        }
        DisplayLayoutEditor {
          id: layoutEditor
          objectName: "displayLayoutEditor"
          service: popup.layoutService
          backgroundColor: popup.backgroundColor
          textColor: popup.textColor
          mutedColor: popup.mutedColor
          highlightColor: popup.highlightColor
          Layout.fillWidth: true
          onDraggingChanged: if (dragging || popupHover.hovered) popup.entered(); else popup.exited()
        }
        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: popup.highlightColor; opacity: 0.7 }
        Repeater {
          model: popup.service.displays
          ColumnLayout {
            id: row
            required property var modelData
            Layout.fillWidth: true
            RowLayout {
              Layout.fillWidth: true
              DisplayLabel {
                text: row.modelData.name
                color: popup.textColor
                elide: Text.ElideRight
                Layout.fillWidth: true
              }
              DisplayLabel {
                text: row.modelData.available ? Math.round(brightness.value) + "%" : "Unavailable"
                color: popup.mutedColor
                Layout.preferredWidth: row.modelData.available ? 45 : 90
                horizontalAlignment: Text.AlignRight
              }
            }
            DisplaySlider {
              id: brightness
              from: 0
              to: 100
              stepSize: 1
              enabled: row.modelData.available
              Layout.fillWidth: true
              onMoved: popup.service.request(row.modelData.id, ["set", row.modelData.id, String(Math.round(value))])
              Binding {
                target: brightness
                property: "value"
                value: row.modelData.available ? popup.service.brightness(row.modelData.id, row.modelData.brightness) : 0
                when: !brightness.pressed
              }
            }
            DisplayLabel {
              visible: !row.modelData.available
              text: row.modelData.error || ""
              color: popup.mutedColor
              wrapMode: Text.Wrap
              Layout.fillWidth: true
            }
          }
        }
        DisplayLabel {
          visible: popup.service.displays.length === 0
          text: popup.service.busy ? "Loading displays..." : "No controllable displays"
          color: popup.mutedColor
          Layout.fillWidth: true
        }
        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: popup.highlightColor; opacity: 0.7 }
        RowLayout {
          Layout.fillWidth: true
          DisplayLabel { text: "Night light"; Layout.fillWidth: true }
          Switch {
            id: nightLight
            checked: popup.service.temperature < 6500
            enabled: popup.service.temperatureAvailable
            onClicked: popup.service.request("temperature", ["temperature", String(checked ? popup.warmTemperature : 6500)])
            padding: 0
            implicitWidth: 32
            implicitHeight: 18
            indicator: Rectangle {
              implicitWidth: 32
              implicitHeight: 18
              color: nightLight.checked ? popup.textColor : popup.highlightColor
              opacity: nightLight.enabled ? 1 : 0.45
              Rectangle {
                x: nightLight.checked ? parent.width - width - 3 : 3
                y: 3
                width: 12
                height: 12
                color: nightLight.checked ? popup.backgroundColor : popup.textColor
              }
            }
          }
        }
        RowLayout {
          Layout.fillWidth: true
          DisplayLabel { text: "Warmth"; color: popup.mutedColor; Layout.fillWidth: true }
          DisplayLabel { text: Math.round(warmth.value) + " K"; color: popup.mutedColor }
        }
        DisplaySlider {
          id: warmth
          objectName: "displayWarmthSlider"
          from: 2500
          to: 6500
          stepSize: 100
          enabled: popup.service.temperatureAvailable
          Layout.fillWidth: true
          onMoved: {
            const valueK = Math.round(value / 100) * 100;
            if (valueK < 6500) popup.warmTemperature = valueK;
            popup.service.request("temperature", ["temperature", String(valueK)]);
          }
          Binding { target: warmth; property: "value"; value: popup.service.temperature; when: !warmth.pressed }
        }
        DisplayLabel {
          visible: !popup.service.temperatureAvailable
          text: "Night light is unavailable"
          color: popup.mutedColor
          Layout.fillWidth: true
        }
        DisplayLabel {
          visible: popup.service.error !== ""
          text: popup.service.error
          color: popup.mutedColor
          wrapMode: Text.Wrap
          Layout.fillWidth: true
        }
      }
    }
  }
}
