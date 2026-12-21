import Quickshell
import QtQuick

// Month calendar popup (Monday-first). Click outside closes it (xdg popup grab).
PopupWindow {
  id: cal
  required property var theme
  property real s: 1
  property var parentWin: null
  property real ax: 0
  property real ay: 0

  property var events: ({})          // "yyyy-MM-dd" -> [{start,end,title,location,allday}]
  property var calendars: []         // [{name, color}]
  property var hidden: ({})          // calendar index -> true when toggled off
  property string status: "ok"
  property string message: ""
  property string selected: ""
  property int viewYear: 0
  property int viewMonth: 0          // 0-11
  property date today: new Date()

  readonly property real cell: Math.round(38 * s)
  readonly property var monthNames: ["January", "February", "March", "April", "May", "June", "July",
                                      "August", "September", "October", "November", "December"]

  function reset() {
    today = new Date();
    viewYear = today.getFullYear();
    viewMonth = today.getMonth();
    selected = keyOf(today);
  }
  // events with hidden calendars filtered out
  readonly property var shown: {
    const m = {};
    for (const k in events) {
      const l = events[k].filter(e => !hidden[e.cal]);
      if (l.length) m[k] = l;
    }
    return m;
  }
  function dotColors(key) {
    const seen = [];
    for (const e of (shown[key] || []))
      if (seen.indexOf(e.cal) < 0 && seen.length < 3) seen.push(e.cal);
    return seen.map(i => calendars[i] ? calendars[i].color : theme.cGreen);
  }
  function toggleCal(i) {
    const h = Object.assign({}, hidden);
    if (h[i]) delete h[i]; else h[i] = true;
    hidden = h;
  }
  function keyOf(d) {
    return d.getFullYear() + "-" + String(d.getMonth() + 1).padStart(2, "0") + "-" + String(d.getDate()).padStart(2, "0");
  }
  function shift(d) {
    const m = viewMonth + d;
    viewYear += Math.floor(m / 12);
    viewMonth = ((m % 12) + 12) % 12;
  }
  onVisibleChanged: if (visible) reset()

  // 42 cells: { d, month offset (-1/0/1), isToday }
  readonly property var cells: {
    const first = new Date(viewYear, viewMonth, 1);
    const lead = (first.getDay() + 6) % 7;
    const out = [];
    for (let i = 0; i < 42; i++) {
      const dt = new Date(viewYear, viewMonth, 1 - lead + i);
      out.push({
        d: dt.getDate(),
        key: keyOf(dt),
        off: (dt.getFullYear() * 12 + dt.getMonth()) - (viewYear * 12 + viewMonth),
        isToday: dt.getFullYear() === today.getFullYear() && dt.getMonth() === today.getMonth() && dt.getDate() === today.getDate()
      });
    }
    return out;
  }

  anchor.window: parentWin
  anchor.rect.x: ax
  anchor.rect.y: ay
  implicitWidth: cell * 7 + Math.round(20 * s)
  implicitHeight: body.implicitHeight + Math.round(20 * s)
  color: "transparent"
  grabFocus: true

  component T: Text {
    font.family: cal.theme.fontFamily
    font.pixelSize: Math.round(13 * cal.s)
    color: cal.theme.cFg
    horizontalAlignment: Text.AlignHCenter
    verticalAlignment: Text.AlignVCenter
  }

  Rectangle {
    anchors.fill: parent
    color: cal.theme.cSurface
    radius: 0
    border.color: "#3a3a3a"
    border.width: 1

    MouseArea {   // wheel = change month
      anchors.fill: parent
      onWheel: w => cal.shift(w.angleDelta.y > 0 ? -1 : 1)
    }

    Column {
      id: body
      anchors.centerIn: parent
      spacing: Math.round(4 * cal.s)

      // header: ‹  Month YYYY  ›   (click title = back to today)
      Item {
        width: cal.cell * 7
        height: cal.cell
        Rectangle {
          width: cal.cell; height: cal.cell
          color: prevArea.containsMouse ? "#3a3a3a" : "transparent"
          T { anchors.fill: parent; text: "󰅁"; color: cal.theme.cCyan }
          MouseArea { id: prevArea; anchors.fill: parent; hoverEnabled: true; onClicked: cal.shift(-1) }
        }
        Rectangle {
          anchors { left: parent.left; right: parent.right; leftMargin: cal.cell; rightMargin: cal.cell }
          height: cal.cell
          color: titleArea.containsMouse ? "#3a3a3a" : "transparent"
          T {
            anchors.fill: parent
            text: cal.monthNames[cal.viewMonth] + " " + cal.viewYear
            color: cal.theme.cPurple; font.bold: true
          }
          MouseArea { id: titleArea; anchors.fill: parent; hoverEnabled: true; onClicked: cal.reset() }
        }
        Rectangle {
          anchors.right: parent.right
          width: cal.cell; height: cal.cell
          color: nextArea.containsMouse ? "#3a3a3a" : "transparent"
          T { anchors.fill: parent; text: "󰅂"; color: cal.theme.cCyan }
          MouseArea { id: nextArea; anchors.fill: parent; hoverEnabled: true; onClicked: cal.shift(1) }
        }
      }

      Row {
        Repeater {
          model: ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"]
          delegate: T {
            required property string modelData
            required property int index
            width: cal.cell; height: Math.round(24 * cal.s)
            text: modelData
            color: index >= 5 ? cal.theme.cOrange : "#808080"
          }
        }
      }

      Grid {
        columns: 7
        Repeater {
          model: cal.cells
          delegate: Rectangle {
            required property var modelData
            required property int index
            width: cal.cell; height: cal.cell
            radius: 0
            readonly property var dots: cal.dotColors(modelData.key)
            readonly property bool hasEv: dots.length > 0
            color: modelData.isToday ? cal.theme.cPurple : cellArea.containsMouse ? "#3a3a3a" : "transparent"
            border.color: cal.selected === modelData.key ? cal.theme.cCyan : "transparent"
            border.width: 1
            Row {   // one marker per calendar that has events (max 3)
              visible: parent.hasEv
              spacing: 2
              anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: Math.round(4 * cal.s) }
              Repeater {
                model: parent.parent.dots
                delegate: Rectangle {
                  required property string modelData
                  width: Math.round(5 * cal.s); height: width
                  color: modelData
                  border.color: cal.theme.cBg; border.width: 0
                }
              }
            }
            MouseArea {
              id: cellArea
              anchors.fill: parent
              hoverEnabled: true
              onClicked: {
                cal.selected = modelData.key;
                if (modelData.off !== 0) cal.shift(modelData.off);
              }
            }
            T {
              anchors.fill: parent
              anchors.bottomMargin: parent.hasEv ? Math.round(6 * cal.s) : 0
              text: modelData.d
              color: modelData.isToday ? cal.theme.cBg
                   : modelData.off !== 0 ? "#3a3a3a"
                   : index % 7 >= 5 ? cal.theme.cOrange : cal.theme.cFg
              font.bold: modelData.isToday
            }
          }
        }
      }

      Rectangle { width: cal.cell * 7; height: 1; color: "#3a3a3a" }

      // calendar legend: click to show/hide a calendar
      Flow {
        visible: cal.calendars.length > 0
        width: cal.cell * 7
        spacing: Math.round(10 * cal.s)
        Repeater {
          model: cal.calendars
          delegate: Item {
            required property var modelData
            required property int index
            readonly property bool off: !!cal.hidden[index]
            implicitWidth: lrow.implicitWidth
            implicitHeight: Math.round(22 * cal.s)
            opacity: off ? 0.4 : 1
            Row {
              id: lrow
              anchors.verticalCenter: parent.verticalCenter
              spacing: Math.round(5 * cal.s)
              leftPadding: 4
              Rectangle {
                width: Math.round(10 * cal.s); height: width
                anchors.verticalCenter: parent.verticalCenter
                color: parent.parent.off ? "transparent" : modelData.color
                border.color: modelData.color; border.width: 1
              }
              T { text: modelData.name; font.pixelSize: Math.round(11 * cal.s); color: cal.theme.cFg }
            }
            MouseArea { anchors.fill: parent; onClicked: cal.toggleCal(index) }
          }
        }
      }

      Rectangle { width: cal.cell * 7; height: 1; color: "#3a3a3a"; visible: cal.calendars.length > 0 }

      // agenda for the selected day
      Column {
        id: agenda
        width: cal.cell * 7
        spacing: Math.round(3 * cal.s)
        readonly property var list: cal.shown[cal.selected] || []

        T {
          width: parent.width
          horizontalAlignment: Text.AlignLeft
          leftPadding: 4
          text: cal.selected ? Qt.formatDate(new Date(cal.selected + "T12:00:00"), "dddd, d MMMM") : ""
          color: cal.theme.cCyan; font.bold: true
        }
        T {
          visible: cal.status !== "ok" || cal.message !== ""
          width: parent.width
          horizontalAlignment: Text.AlignLeft
          leftPadding: 4
          wrapMode: Text.Wrap
          text: cal.status === "nourl" ? "󰀦  Add calendar links to\n    ~/.config/quickshell/proton.ics.url"
              : "󰀦  " + cal.message
          color: cal.theme.cOrange
          font.pixelSize: Math.round(11 * cal.s)
        }
        T {
          visible: cal.status === "ok" && agenda.list.length === 0
          width: parent.width
          horizontalAlignment: Text.AlignLeft
          leftPadding: 4
          text: "No events"
          color: "#808080"
        }
        Repeater {
          model: agenda.list.slice(0, 7)
          delegate: Row {
            required property var modelData
            spacing: Math.round(8 * cal.s)
            leftPadding: 4
            Rectangle { width: 3; height: Math.round(32 * cal.s); color: cal.calendars[modelData.cal] ? cal.calendars[modelData.cal].color : cal.theme.cGreen }
            T {
              width: Math.round(86 * cal.s); height: Math.round(32 * cal.s)
              horizontalAlignment: Text.AlignLeft
              text: modelData.allday ? "all day" : modelData.start + (modelData.end ? "–" + modelData.end : "")
              color: "#808080"; font.pixelSize: Math.round(11 * cal.s)
            }
            Column {
              width: cal.cell * 7 - Math.round(112 * cal.s)
              anchors.verticalCenter: parent.verticalCenter
              T { width: parent.width; horizontalAlignment: Text.AlignLeft; elide: Text.ElideRight; text: modelData.title }
              T {
                readonly property string calName: cal.calendars.length > 1 && cal.calendars[modelData.cal] ? cal.calendars[modelData.cal].name : ""
                visible: text !== ""
                width: parent.width; horizontalAlignment: Text.AlignLeft; elide: Text.ElideRight
                text: [calName, modelData.location].filter(x => x !== "").join("  ·  ")
                color: "#808080"; font.pixelSize: Math.round(10 * cal.s)
              }
            }
          }
        }
        T {
          visible: agenda.list.length > 7
          width: parent.width
          horizontalAlignment: Text.AlignLeft
          leftPadding: 4
          text: "+" + (agenda.list.length - 7) + " more"
          color: "#808080"
        }
      }
    }
  }
}
