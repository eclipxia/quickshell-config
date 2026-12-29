pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ColumnLayout {
  id: panel

  required property var service
  property string sort: "cpu-now"
  property color textColor: "#f4f4f2"
  property color mutedColor: "#aeb0b3"
  property color highlightColor: "#3a3b3f"
  property color hoverColor: "#333438"
  property color errorColor: "#d21f1b"
  property var history: []
  readonly property var items: service.state.items || []
  readonly property var selection: history.length ? history[history.length - 1] : null
  readonly property var current: selection && service.state.ready ? service.find(selection.pid, selection.startedAt) : null
  readonly property var displayed: current || selection
  readonly property var parentProcess: service.state.ready && displayed && displayed.parentPid > 0 && displayed.parentStartedAt
    ? service.find(displayed.parentPid, displayed.parentStartedAt) : null
  signal sortRequested(string value)

  spacing: 8
  onVisibleChanged: if (!visible) history = []

  function openProcess(process) {
    if (!process || (selection && process.pid === selection.pid && process.startedAt === selection.startedAt)) return;
    history = history.concat([process]);
  }

  function back() { history = history.slice(0, -1); }
  function showList() { history = []; }

  function memory(value) {
    const mib = Number(value || 0);
    return mib >= 1024 ? (mib / 1024).toFixed(mib >= 10240 ? 1 : 2) + " GiB" : Math.round(mib) + " MiB";
  }

  function rate(value) {
    const mib = Number(value || 0);
    return mib >= 1024 ? (mib / 1024).toFixed(2) + " GiB/s" : mib.toFixed(mib >= 10 ? 1 : 2) + " MiB/s";
  }

  function percent(value) { return Number(value || 0).toFixed(1) + "%"; }

  function primary(process) {
    switch (sort) {
    case "cpu-average": return percent(process.cpuAveragePercent);
    case "memory": return memory(process.memoryMiB);
    case "threads": return String(process.threads || 0);
    case "disk": return process.usageAvailable ? rate(process.diskMiBps) : "--";
    default: return process.usageAvailable ? percent(process.cpuNowPercent) : "--";
    }
  }

  component ProcessText: Text {
    textFormat: Text.PlainText
    color: panel.textColor
    font.family: "Inter"
    font.pixelSize: 12
    verticalAlignment: Text.AlignVCenter
    elide: Text.ElideRight
  }

  component IconButton: Rectangle {
    id: button
    required property string icon
    required property string description
    signal pressed()
    implicitWidth: 28
    implicitHeight: 26
    color: buttonMouse.containsMouse ? panel.hoverColor : "transparent"
    border.color: panel.highlightColor
    ProcessText { anchors.centerIn: parent; text: button.icon; font.pixelSize: 16 }
    ToolTip.visible: buttonMouse.containsMouse
    ToolTip.text: description
    Accessible.name: description
    MouseArea {
      id: buttonMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: button.pressed()
    }
  }

  RowLayout {
    visible: !panel.selection
    Layout.fillWidth: true
    spacing: 5
    Repeater {
      model: [
        { label: "CPU NOW", key: "cpu-now" }, { label: "CPU AVG", key: "cpu-average" },
        { label: "MEM", key: "memory" }, { label: "THREADS", key: "threads" }, { label: "DISK", key: "disk" }
      ]
      Rectangle {
        id: sortButton
        required property var modelData
        readonly property bool selected: panel.sort === modelData.key
        Layout.fillWidth: true
        implicitHeight: 24
        color: selected ? panel.textColor : sortMouse.containsMouse ? panel.hoverColor : "transparent"
        ProcessText {
          anchors.centerIn: parent
          text: sortButton.modelData.label
          color: sortButton.selected ? "#242528" : panel.textColor
          font.pixelSize: 10
          font.weight: Font.DemiBold
        }
        MouseArea {
          id: sortMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: panel.sortRequested(sortButton.modelData.key)
        }
      }
    }
  }

  RowLayout {
    visible: !panel.selection
    Layout.fillWidth: true
    ProcessText { text: "Top " + panel.items.length + " processes"; color: panel.mutedColor; font.pixelSize: 10; Layout.fillWidth: true }
    ProcessText {
      text: panel.service.state.networkAvailable ? "NET" : "NET --"
      color: panel.mutedColor
      font.pixelSize: 10
      ToolTip.visible: networkHover.hovered
      ToolTip.text: panel.service.state.networkMessage || "Network accounting unavailable"
      HoverHandler { id: networkHover }
    }
  }

  ScrollView {
    visible: !panel.selection && panel.items.length > 0
    clip: true
    Layout.fillWidth: true
    Layout.preferredHeight: Math.min(420, panel.items.length * 48)
    contentWidth: availableWidth
    ColumnLayout {
      width: parent.width
      spacing: 0
      Repeater {
        model: panel.items
        Rectangle {
          id: row
          required property var modelData
          required property int index
          objectName: "process-row-" + modelData.pid
          Layout.fillWidth: true
          implicitHeight: 48
          color: rowMouse.containsMouse ? panel.hoverColor : index % 2 === 0 ? "#1d1e21" : "transparent"
          MouseArea {
            id: rowMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: panel.openProcess(row.modelData)
          }
          RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 8
            anchors.rightMargin: 8
            spacing: 8
            ProcessText { text: String(row.index + 1).padStart(2, "0"); color: panel.mutedColor; font.pixelSize: 10; Layout.preferredWidth: 18 }
            ColumnLayout {
              Layout.fillWidth: true
              spacing: 2
              RowLayout {
                Layout.fillWidth: true
                spacing: 8
                ProcessText {
                  text: row.modelData.command
                  font.weight: Font.DemiBold
                  Layout.fillWidth: true
                  ToolTip.visible: nameHover.hovered
                  ToolTip.text: row.modelData.command
                  HoverHandler { id: nameHover }
                }
                ProcessText {
                  id: parentLink
                  objectName: "process-parent-" + row.modelData.pid
                  readonly property var process: row.modelData.parentStartedAt ? panel.service.find(row.modelData.parentPid, row.modelData.parentStartedAt) : null
                  text: "↑ " + row.modelData.parentCommand
                  color: panel.mutedColor
                  font.pixelSize: 10
                  Layout.maximumWidth: panel.width * 0.35
                  ToolTip.visible: parentMouse.containsMouse
                  ToolTip.text: "Parent: " + row.modelData.parentCommand + " (PID " + row.modelData.parentPid + ")"
                  MouseArea {
                    id: parentMouse
                    anchors.fill: parent
                    enabled: parentLink.process !== null
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: panel.openProcess(parentLink.process)
                  }
                }
              }
              ProcessText {
                text: "PID " + row.modelData.pid + " · " + panel.memory(row.modelData.memoryMiB) + " · " + row.modelData.threads + " threads"
                color: panel.mutedColor
                font.pixelSize: 10
                Layout.fillWidth: true
              }
            }
            ProcessText { text: panel.primary(row.modelData); horizontalAlignment: Text.AlignRight; font.weight: Font.DemiBold; Layout.preferredWidth: 72 }
          }
        }
      }
    }
  }

  ColumnLayout {
    visible: panel.selection !== null
    Layout.fillWidth: true
    spacing: 10
    RowLayout {
      Layout.fillWidth: true
      IconButton { objectName: "process-back"; icon: "←"; description: "Back"; onPressed: panel.back() }
      ColumnLayout {
        Layout.fillWidth: true
        spacing: 2
        ProcessText { text: panel.displayed ? panel.displayed.command : ""; font.weight: Font.DemiBold; Layout.fillWidth: true }
        ProcessText { text: panel.displayed ? "PID " + panel.displayed.pid : ""; color: panel.mutedColor; font.pixelSize: 10; Layout.fillWidth: true }
      }
      IconButton { objectName: "process-list"; icon: "≡"; description: "Process list"; onPressed: panel.showList() }
    }
    ProcessText {
      objectName: "process-exited"
      visible: panel.service.state.ready && !panel.current
      text: "Process exited or is no longer visible"
      color: panel.mutedColor
      Layout.fillWidth: true
    }
    RowLayout {
      Layout.fillWidth: true
      ProcessText { text: "Parent"; color: panel.mutedColor; Layout.preferredWidth: 80 }
      ProcessText {
        id: detailParent
        objectName: "process-detail-parent"
        text: panel.displayed ? panel.displayed.parentCommand + " (PID " + panel.displayed.parentPid + ")" : ""
        Layout.fillWidth: true
        color: panel.parentProcess ? panel.textColor : panel.mutedColor
        font.underline: parentDetailMouse.containsMouse && panel.parentProcess !== null
        ToolTip.visible: parentDetailMouse.containsMouse
        ToolTip.text: text
        MouseArea {
          id: parentDetailMouse
          anchors.fill: parent
          enabled: panel.parentProcess !== null
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: panel.openProcess(panel.parentProcess)
        }
      }
    }
    Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: panel.highlightColor }
    GridLayout {
      Layout.fillWidth: true
      columns: 2
      columnSpacing: 16
      rowSpacing: 10
      Repeater {
        model: [
          { label: "CPU now", value: panel.current && panel.current.usageAvailable ? panel.percent(panel.current.cpuNowPercent) : "--" },
          { label: "CPU average", value: panel.current ? panel.percent(panel.current.cpuAveragePercent) : "--" },
          { label: "Memory", value: panel.current ? panel.memory(panel.current.memoryMiB) : "--" },
          { label: "Threads", value: panel.current ? String(panel.current.threads) : "--" },
          { label: "Disk read", value: panel.current && panel.current.usageAvailable ? panel.rate(panel.current.diskReadMiBps) : "--" },
          { label: "Disk write", value: panel.current && panel.current.usageAvailable ? panel.rate(panel.current.diskWriteMiBps) : "--" }
        ]
        RowLayout {
          required property var modelData
          Layout.fillWidth: true
          spacing: 6
          ProcessText { text: parent.modelData.label; color: panel.mutedColor; Layout.fillWidth: true; font.pixelSize: 11 }
          ProcessText { text: parent.modelData.value; font.weight: Font.DemiBold }
        }
      }
    }
    ProcessText { text: panel.displayed ? "Started " + panel.displayed.startedAt : ""; color: panel.mutedColor; font.pixelSize: 10; Layout.fillWidth: true }
  }

  ProcessText {
    visible: panel.service.running && !panel.service.state.ready
    text: "Sampling processes…"
    color: panel.mutedColor
    Layout.fillWidth: true
  }
  ProcessText {
    visible: panel.service.state.error !== ""
    text: panel.service.state.error || ""
    color: panel.errorColor
    wrapMode: Text.WordWrap
    elide: Text.ElideNone
    Layout.fillWidth: true
  }
  ProcessText {
    visible: !panel.selection && !panel.service.running && panel.service.state.ready && panel.items.length === 0
    text: "No visible processes"
    color: panel.mutedColor
    Layout.fillWidth: true
  }
}
