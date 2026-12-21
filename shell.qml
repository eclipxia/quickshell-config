import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import Quickshell.Services.SystemTray
import Quickshell.Services.Pipewire
import Quickshell.Services.UPower
import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import QtQuick.Controls as QQC
import "SystemStatus.js" as SystemStatus

ShellRoot {
  id: root

  // industrial palette: black / steel grey. Colour only means something needs attention:
  // amber = warning / notice, red = fault. Everything else stays neutral.
  readonly property color cBg: "#000000"
  readonly property color cSurface: "#0f0f0f"
  readonly property color cFg: "#f2f2f2"
  readonly property color cCyan: "#cfcfcf"
  readonly property color cGreen: "#cfcfcf"
  readonly property color cOrange: "#ffb000"
  readonly property color cPink: "#cfcfcf"
  readonly property color cPurple: "#cfcfcf"
  readonly property color cRed: "#ff5555"
  readonly property color cYellow: "#cfcfcf"
  readonly property string fontFamily: "JetBrainsMono Nerd Font"

  KeepAwakeService { id: keepAwake }
  MediaService { id: mediaService }

  // ---- system stats (cpu / mem / temp) ----
  property int cpu: 0
  property int mem: 0
  property int temp: 0

  Process {
    id: statsProc
    command: [Quickshell.env("HOME") + "/.config/quickshell/stats.sh"]
    stdout: StdioCollector {
      onStreamFinished: {
        const p = text.trim().split(" ");
        if (p.length === 3) {
          root.cpu = parseInt(p[0]);
          root.mem = parseInt(p[1]);
          root.temp = parseInt(p[2]);
        }
      }
    }
  }
  Timer {
    interval: 12000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: statsProc.running = true
  }

  // ---- gpu (nvidia): util / vram / temp ----
  property bool gpuAvail: false
  property int gpu: 0
  property int gpuMemUsed: 0
  property int gpuMemTotal: 0
  property int gpuTemp: 0

  Process {
    id: gpuProc
    command: [Quickshell.env("HOME") + "/.config/quickshell/gpu.sh"]
    stdout: StdioCollector {
      onStreamFinished: {
        const p = text.trim().split(/\s+/);
        if (p.length === 4 && !isNaN(parseInt(p[0]))) {
          root.gpuAvail = true;
          root.gpu = parseInt(p[0]);
          root.gpuMemUsed = parseInt(p[1]);
          root.gpuMemTotal = parseInt(p[2]);
          root.gpuTemp = parseInt(p[3]);
        } else {
          root.gpuAvail = false;
        }
      }
    }
  }
  Timer {
    interval: 4000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: if (!gpuProc.running) gpuProc.running = true
  }

  // per-core cpu usage, polled only while the cpu tooltip is open
  property var cores: []
  property bool coresWanted: false
  Process {
    id: coresProc
    command: [Quickshell.env("HOME") + "/.config/quickshell/cores.sh"]
    stdout: StdioCollector {
      onStreamFinished: {
        const v = text.trim().split(" ").map(x => parseInt(x));
        if (v.length > 0 && !isNaN(v[0])) root.cores = v;
      }
    }
  }
  Timer {
    interval: 50
    running: root.coresWanted && !coresProc.running
    repeat: true
    onTriggered: coresProc.running = true
  }

  // disk usage + io, refreshed every 30s (and while the disk tooltip is open)
  property var diskMounts: []
  property var diskIo: []
  property bool diskWanted: false
  Process {
    id: diskProc
    command: [Quickshell.env("HOME") + "/.config/quickshell/disk.sh"]
    stdout: StdioCollector {
      onStreamFinished: {
        const m = [], d = [];
        for (const l of text.trim().split("\n")) {
          const p = l.split("\t");
          if (p[0] === "M") m.push({ mount: p[1], pct: parseInt(p[2]), used: parseFloat(p[3]), size: parseFloat(p[4]) });
          else if (p[0] === "D") d.push({ name: p[1], r: parseFloat(p[2]), w: parseFloat(p[3]), busy: parseInt(p[4]) });
        }
        root.diskMounts = m;
        root.diskIo = d;
      }
    }
  }
  Timer {
    interval: root.diskWanted ? 2000 : 30000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: if (!diskProc.running) diskProc.running = true
  }
  function sevColor(sev) { return sev >= 2 ? root.cRed : sev === 1 ? root.cOrange : root.cCyan; }
  readonly property var sysMetric: {
    const c = [
      { kind: "cpu", icon: "󰘚", reading: root.cpu, value: root.cpu + "%" },
      { kind: "memory", icon: "󰍛", reading: root.mem, value: root.mem + "%" },
      { kind: "temperature", icon: "󰔏", reading: root.temp, value: root.temp + "°C" }
    ];
    if (root.gpuAvail) {
      const vp = root.gpuMemTotal > 0 ? Math.round(root.gpuMemUsed * 100 / root.gpuMemTotal) : 0;
      c.push({ kind: "gpu", icon: "󰢮", reading: root.gpu, value: root.gpu + "%" });
      c.push({ kind: "vram", icon: "󰢮", reading: vp, value: "VRAM " + vp + "%" });
      c.push({ kind: "temperature", icon: "󰢮", reading: root.gpuTemp, value: root.gpuTemp + "°C" });
    }
    if (root.diskMounts.length > 0) c.push({ kind: "volume", icon: "󰋊", reading: root.diskMaxPct, value: root.diskMaxPct + "%" });
    const busy = root.diskIo.reduce((a, d) => Math.max(a, d.busy), 0);
    c.push({ kind: "diskIo", icon: "󰓅", reading: busy, value: busy + "%" });
    return SystemStatus.selectMetric(c);
  }
  readonly property int diskMaxPct: root.diskMounts.reduce((a, m) => Math.max(a, m.pct), 0)

  // all temperature sensors, polled only while the temp tooltip is open
  property var temps: []
  property bool tempsWanted: false
  Process {
    id: tempsProc
    command: [Quickshell.env("HOME") + "/.config/quickshell/temps.sh"]
    stdout: StdioCollector {
      onStreamFinished: {
        root.temps = text.trim().split("\n").filter(l => l.length > 0).map(l => {
          const p = l.split("\t");
          return { name: p[0], c: parseInt(p[1]) };
        });
      }
    }
  }
  Timer {
    interval: 2000
    running: root.tempsWanted
    repeat: true
    triggeredOnStart: true
    onTriggered: if (!tempsProc.running) tempsProc.running = true
  }

  // monitor brightness over DDC/CI (ddc.sh wraps ddcutil), read when the popup opens
  property var monitors: []
  property bool ddcWanted: false
  Process {
    id: ddcGet
    command: [Quickshell.env("HOME") + "/.config/quickshell/ddc.sh", "get"]
    stdout: StdioCollector {
      onStreamFinished: {
        root.monitors = text.trim().split("\n").filter(l => l.length > 0).map(l => {
          const p = l.split("\t");
          return { bus: p[0], name: p[1].split(":")[0], value: parseInt(p[2]), max: parseInt(p[3]) };
        });
      }
    }
  }
  Process { id: ddcSet }
  property var ddcPending: ({})
  function setBrightness(bus, v) {
    root.monitors = root.monitors.map(m => m.bus === bus ? Object.assign({}, m, { value: v }) : m);
    root.ddcPending[bus] = v;
    ddcDebounce.restart();
  }
  Timer {
    id: ddcDebounce
    interval: 250
    onTriggered: {
      if (ddcSet.running) { restart(); return; }
      const bus = Object.keys(root.ddcPending)[0];
      if (bus === undefined) return;
      const v = root.ddcPending[bus];
      delete root.ddcPending[bus];
      ddcSet.command = [Quickshell.env("HOME") + "/.config/quickshell/ddc.sh", "set", bus, "" + v];
      ddcSet.running = true;
      if (Object.keys(root.ddcPending).length > 0) restart();
    }
  }

  // top processes by cpu, polled only while the Processes tab is open
  property string sysTab: "overview"
  property var procs: []
  property bool sysOpen: false
  Process {
    id: procsProc
    command: [Quickshell.env("HOME") + "/.config/quickshell/procs.sh"]
    stdout: StdioCollector {
      onStreamFinished: {
        root.procs = text.trim().split("\n").filter(l => l.length > 0).map(l => {
          const p = l.split("\t");
          return { name: p[0], cpu: parseFloat(p[1]), mb: parseInt(p[2]) };
        });
      }
    }
  }
  Timer {
    interval: 2000
    running: root.sysOpen && root.sysTab === "processes"
    repeat: true
    triggeredOnStart: true
    onTriggered: if (!procsProc.running) procsProc.running = true
  }

  // top 3 memory-hungry apps, polled only while the ram tooltip is open
  property var topMem: []
  property bool topMemWanted: false
  Process {
    id: topMemProc
    command: [Quickshell.env("HOME") + "/.config/quickshell/topmem.sh"]
    stdout: StdioCollector {
      onStreamFinished: {
        root.topMem = text.trim().split("\n").filter(l => l.length > 0).map(l => {
          const p = l.split("\t");
          return { name: p[0], mb: parseInt(p[1]) };
        });
      }
    }
  }
  Timer {
    interval: 2000
    running: root.topMemWanted
    repeat: true
    triggeredOnStart: true
    onTriggered: if (!topMemProc.running) topMemProc.running = true
  }

  // ---- hung program detection ----
  // A window's process counts as hung when it sits in uninterruptible sleep (D)
  // for hungDPolls polls, or pegs a core (>= hungCpu %) for hungCpuPolls polls.
  readonly property int hungDPolls: 3
  readonly property int hungCpu: 95
  readonly property int hungCpuPolls: 12
  readonly property var hungIgnoreApps: ["gamescope", "steam_app_"]
  // Games use many cores flat out at launch, which looks like a hang, so they're matched by window title too
  readonly property var hungIgnoreTitles: ["Minecraft"]
  property var hungStreaks: ({})
  property var hungApps: []
  property var hungNotified: ({})
  property var hungIgnored: ({})

  IpcHandler {
    target: "hung"
    function ignore(pid: string): void {
      const ig = Object.assign({}, root.hungIgnored); ig[pid] = true;
      root.hungIgnored = ig;
      root.hungApps = root.hungApps.filter(a => a.pid !== pid);
    }
  }

  Process {
    id: hungProc
    command: [Quickshell.env("HOME") + "/.config/quickshell/hung.sh"]
    stdout: StdioCollector {
      onStreamFinished: {
        const old = root.hungStreaks;
        const now = {};
        for (const l of text.split("\n")) {
          const p = l.split("\t");
          if (p.length < 6) continue;
          const pid = p[0], app = p[1], title = p[4], wid = p[5];
          if (root.hungIgnoreApps.some(a => app.indexOf(a) === 0)) continue;
          if (root.hungIgnoreTitles.some(t => title.indexOf(t) === 0)) continue;
          const isD = p[2] === "D", busy = parseInt(p[3]) >= root.hungCpu;
          const prev = now[pid] || old[pid] || { d: 0, cpu: 0 };
          const base = now[pid] ? { d: prev.d, cpu: prev.cpu } : { d: isD ? prev.d + 1 : 0, cpu: busy ? prev.cpu + 1 : 0 };
          if (now[pid]) { // second window of the same process: keep the worse reading
            if (isD) base.d = Math.max(base.d, (old[pid] ? old[pid].d : 0) + 1);
            if (busy) base.cpu = Math.max(base.cpu, (old[pid] ? old[pid].cpu : 0) + 1);
          }
          now[pid] = { d: base.d, cpu: base.cpu, pid: pid, app: app, title: (now[pid] ? now[pid].title : title), wid: (now[pid] ? now[pid].wid : wid) };
        }
        const list = [];
        for (const pid in now) {
          const e = now[pid];
          if (root.hungIgnored[pid]) continue;
          const byD = e.d >= root.hungDPolls, byCpu = e.cpu >= root.hungCpuPolls;
          if (!byD && !byCpu) continue;
          e.reason = byD ? "stuck in uninterruptible sleep (I/O)" : "pinned at 100% CPU";
          e.name = e.app || e.title;
          list.push(e);
        }
        // notify once per newly hung pid (with actions); clear it when it recovers or exits
        const hn = Quickshell.env("HOME") + "/.config/quickshell/hung-notify.sh";
        const notified = {};
        for (const e of list) {
          notified[e.pid] = e.app;
          if (!(e.pid in root.hungNotified))
            Quickshell.execDetached([hn, "hung", e.pid, e.app, e.title, e.reason, e.wid]);
        }
        for (const pid in root.hungNotified)
          if (!(pid in notified)) Quickshell.execDetached([hn, "recover", pid, root.hungNotified[pid]]);
        root.hungNotified = notified;
        root.hungStreaks = now;
        root.hungApps = list;
      }
    }
  }
  Timer {
    interval: 5000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: if (!hungProc.running) hungProc.running = true
  }

  // ---- proton calendar (read-only ICS feed, see cal-events.py) ----
  property var calEvents: ({})
  property var calList: []
  property string calStatus: "ok"
  property string calMsg: ""

  Process {
    id: calProc
    command: [Quickshell.env("HOME") + "/.config/quickshell/cal-events.py"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          const d = JSON.parse(text);
          const m = {};
          for (const e of d.events) (m[e.date] = m[e.date] || []).push(e);
          root.calEvents = m;
          root.calList = d.calendars || [];
          root.calStatus = d.status;
          root.calMsg = d.message;
        } catch (e) { root.calStatus = "error"; root.calMsg = "could not read calendar"; }
      }
    }
  }
  Timer {
    interval: 20 * 60 * 1000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: if (!calProc.running) calProc.running = true
  }

  // ---- niri workspaces ----
  property var workspaces: []

  Process {
    id: wsProc
    command: ["niri", "msg", "--json", "workspaces"]
    stdout: StdioCollector {
      onStreamFinished: {
        try { root.workspaces = JSON.parse(text); } catch (e) {}
      }
    }
  }
  // ---- keyboard layout ----
  property var kbNames: []
  property int kbIdx: 0
  readonly property string kbName: kbNames[kbIdx] || ""
  readonly property string kbShort: /French/i.test(kbName) ? "FR" : "EN"

  Process {
    id: kbProc
    command: ["niri", "msg", "--json", "keyboard-layouts"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          const k = JSON.parse(text);
          root.kbNames = k.names;
          root.kbIdx = k.current_idx;
        } catch (e) {}
      }
    }
  }
  // ---- focused window floating state ----
  property bool focusedFloating: false
  // focused column width as a preset label ("" when floating / unknown)
  property string colPreset: ""
  // title of the focused window and the output it is on
  property string focusedTitle: ""
  property string focusedOutput: ""
  readonly property int layoutGap: 20
  readonly property var presetWidths: [[0.25, "1/4"], [0.33333, "1/3"], [0.5, "1/2"], [0.66667, "2/3"], [0.75, "3/4"], [1.0, "Full"]]

  function presetLabel(w) {
    if (!w || w.is_floating || !w.layout || !w.layout.tile_size) return "";
    const ws = root.workspaces.find(x => x.id === w.workspace_id);
    const scr = ws ? Quickshell.screens.find(x => x.name === ws.output) : null;
    if (!scr) return "";
    const g = root.layoutGap;
    const p = (w.layout.tile_size[0] + g) / (scr.width - g);
    for (const e of root.presetWidths)
      if (Math.abs(p - e[0]) < 0.01) return e[1];
    return Math.round(p * 100) + "%";
  }

  Process {
    id: fwProc
    command: ["niri", "msg", "--json", "focused-window"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          const w = JSON.parse(text);
          root.focusedFloating = !!(w && w.is_floating);
          root.colPreset = root.presetLabel(w);
          root.focusedTitle = (w && (w.title || w.app_id)) || "";
          const fws = w ? root.workspaces.find(x => x.id === w.workspace_id) : null;
          root.focusedOutput = fws ? fws.output : "";
        } catch (e) { root.focusedFloating = false; root.colPreset = ""; root.focusedTitle = ""; root.focusedOutput = ""; }
      }
    }
  }
  Process {
    running: true
    command: ["niri", "msg", "--json", "event-stream"]
    stdout: SplitParser {
      onRead: line => {
        if (line.indexOf("Workspace") !== -1 && !wsProc.running)
          wsProc.running = true;
        if (line.indexOf("KeyboardLayout") !== -1 && !kbProc.running)
          kbProc.running = true;
        if (/Window(FocusChanged|OpenedOrChanged|Closed|LayoutsChanged)|WorkspaceActivated/.test(line) && !fwProc.running)
          fwProc.running = true;
      }
    }
  }
  Component.onCompleted: { wsProc.running = true; fwProc.running = true; kbProc.running = true; }

  Lock {}

  NotifCenter { id: nc; theme: root }

  // ---- audio ----
  // bind every node: node.audio stays null for unbound nodes, which hid all but the default devices
  PwObjectTracker { objects: Pipewire.nodes.values }
  PwObjectTracker { objects: [Pipewire.defaultAudioSink, Pipewire.defaultAudioSource] }
  Process {
    id: audioRestart
    command: ["systemctl", "--user", "restart", "pipewire", "pipewire-pulse", "wireplumber"]
  }

  // ---- one bar per monitor ----
  Variants {
    model: Quickshell.screens

    PanelWindow {
      id: bar
      required property var modelData
      screen: modelData

      anchors { top: true; left: true; right: true }
      // scale with monitor height (1080p is the baseline)
      readonly property real s: screen.height / 1080
      implicitHeight: Math.round(33 * s)
      color: root.cBg

      // rounded module background, sized to its content
      component Pill: Rectangle {
        default property alias content: pillRow.data
        height: Math.round(25 * bar.s)
        radius: 0
        color: root.cSurface
        border.color: "#3a3a3a"
        border.width: 1
        implicitWidth: pillRow.implicitWidth + Math.round(20 * bar.s)
        Row {
          id: pillRow
          anchors.centerIn: parent
          spacing: 6
        }
      }

      // small square icon button used in the mixer rows (mute / make default)
      component MixerButton: Rectangle {
        id: mb
        property string label
        property bool active: false
        signal pressed()
        implicitWidth: Math.round(24 * bar.s)
        implicitHeight: Math.round(22 * bar.s)
        color: mbArea.containsMouse ? "#3a3a3a" : (active ? "#2a2a2a" : "transparent")
        Label {
          anchors.centerIn: parent
          text: mb.label
          color: mb.active ? root.cOrange : root.cFg
        }
        MouseArea { id: mbArea; anchors.fill: parent; hoverEnabled: true; onClicked: mb.pressed() }
      }

      // one audio node row: mute button, name, default marker, percent and a volume slider
      // (app streams go up to 200%, a mark shows where 100% is)
      component AudioRow: Column {
        id: ar
        property var node
        property string name
        property bool selectable: false
        property bool current: false
        signal picked()
        readonly property var a: node ? node.audio : null
        readonly property real limit: node && node.isStream ? 2 : 1
        readonly property real level: a ? Math.max(0, Math.min(limit, a.volume)) : 0
        spacing: Math.round(3 * bar.s)

        Row {
          width: ar.width
          spacing: Math.round(6 * bar.s)
          MixerButton {
            label: ar.a && ar.a.muted ? "󰖁" : "󰕾"
            active: ar.a && ar.a.muted
            onPressed: if (ar.a) ar.a.muted = !ar.a.muted
          }
          Label {
            width: ar.width - Math.round(24 * bar.s) * (ar.selectable ? 2 : 1) - Math.round(46 * bar.s) - Math.round(6 * bar.s) * (ar.selectable ? 3 : 2)
            anchors.verticalCenter: parent.verticalCenter
            elide: Text.ElideRight
            text: ar.name
            color: ar.a && ar.a.muted ? root.cOrange : root.cFg
          }
          MixerButton {
            visible: ar.selectable
            label: ar.current ? "●" : "○"
            active: ar.current
            onPressed: ar.picked()
          }
          Label {
            width: Math.round(46 * bar.s)
            anchors.verticalCenter: parent.verticalCenter
            horizontalAlignment: Text.AlignRight
            text: Math.round(ar.level * 100) + "%"
            color: "#808080"
          }
        }

        QQC.Slider {
          id: slider
          width: ar.width
          implicitHeight: Math.round(18 * bar.s)
          from: 0
          to: ar.limit
          stepSize: 0.01
          live: true
          // follow the node unless the user is dragging
          Binding on value { value: ar.level; when: !slider.pressed }
          onMoved: if (ar.a) ar.a.volume = value
          background: Rectangle {
            x: slider.leftPadding
            y: slider.topPadding + slider.availableHeight / 2 - height / 2
            width: slider.availableWidth
            height: 4
            color: "#3a3a3a"
            Rectangle {
              width: slider.visualPosition * parent.width
              height: parent.height
              color: ar.a && ar.a.muted ? root.cOrange : root.cFg
            }
            Rectangle {
              visible: slider.to > 1
              x: parent.width / slider.to - width / 2
              y: -3
              width: 2
              height: parent.height + 6
              color: "#808080"
            }
          }
          handle: Rectangle {
            x: slider.leftPadding + slider.visualPosition * (slider.availableWidth - width)
            y: slider.topPadding + slider.availableHeight / 2 - height / 2
            implicitWidth: 8
            implicitHeight: Math.round(14 * bar.s)
            color: root.cFg
          }
          WheelHandler {
            onWheel: event => { if (ar.a) ar.a.volume = Math.max(0, Math.min(ar.limit, ar.a.volume + (event.angleDelta.y > 0 ? 0.02 : -0.02))); }
          }
        }
      }

      // hover tooltip shown under a target item
      component Tip: PopupWindow {
        id: tp
        property Item target
        property bool show: false
        default property alias content: tipCol.data
        anchor.window: bar
        implicitWidth: tipCol.implicitWidth + Math.round(20 * bar.s)
        implicitHeight: tipCol.implicitHeight + Math.round(16 * bar.s)
        color: "transparent"
        onShowChanged: {
          if (show && target) {
            const p = target.mapToItem(null, target.width / 2, target.height);
            anchor.rect.x = Math.max(0, p.x - implicitWidth / 2);
            anchor.rect.y = p.y + 4;
          }
          visible = show;
        }
        Rectangle {
          anchors.fill: parent
          color: root.cSurface
          radius: 0
          border.color: "#3a3a3a"
          border.width: 1
          Column {
            id: tipCol
            anchors.centerIn: parent
            spacing: Math.round(4 * bar.s)
          }
        }
      }

      component Label: Text {
        color: root.cFg
        font.family: root.fontFamily
        font.pixelSize: Math.round(13 * bar.s)
        verticalAlignment: Text.AlignVCenter
      }

      // clickable row used in the tray popup
      component MenuRow: Rectangle {
        id: mr
        property string text
        property color tint: root.cFg
        signal clicked()
        height: Math.round(28 * bar.s)
        radius: 0
        color: mrArea.containsMouse && enabled ? "#3a3a3a" : "transparent"
        opacity: enabled ? 1 : 0.4
        Label {
          anchors.verticalCenter: parent.verticalCenter
          anchors.left: parent.left
          anchors.leftMargin: 8
          width: parent.width - 16
          text: mr.text
          color: mr.tint
          elide: Text.ElideRight
        }
        MouseArea {
          id: mrArea
          anchors.fill: parent
          hoverEnabled: true
          onClicked: if (mr.enabled) mr.clicked()
        }
      }

      // left: launcher + tray
      RowLayout {
        anchors.left: parent.left
        anchors.leftMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        spacing: 8

        Pill {
          Label {
            text: ""
            color: root.cCyan
            MouseArea {
              anchors.fill: parent
              onClicked: Quickshell.execDetached(["rofi", "-show", "drun"])
            }
          }
        }

        // clock
        Pill {
          Label {
            id: clock
            text: "  " + Qt.formatDateTime(clockTimer.now, "yyyy/MM/dd | HH:mm")
            MouseArea {
              anchors.fill: parent
              onClicked: {
                const p = clock.mapToItem(null, 0, clock.height);
                calPopup.ax = Math.max(0, p.x);
                calPopup.ay = p.y + 4;
                calPopup.visible = !calPopup.visible;
              }
            }
            Calendar { id: calPopup; theme: root; s: bar.s; parentWin: bar; events: root.calEvents; calendars: root.calList; status: root.calStatus; message: root.calMsg }
            Timer {
              id: clockTimer
              property date now: new Date()
              interval: 5000
              running: true
              repeat: true
              onTriggered: now = new Date()
            }
          }
        }

        // floating / tiled indicator for the focused window
        Pill {
          Label {
            text: root.focusedFloating ? "󰹙" : "󰕮"
            color: root.cGreen
          }
          Label { text: root.focusedFloating ? "Float" : "Tile" }
        }

        // column width preset of the focused tiled window
        // left-click: next preset, right-click: pick a width from the list
        Pill {
          id: presetPill
          visible: root.colPreset !== ""
          Label { text: "󰘖"; color: root.cPurple }
          Label { text: root.colPreset }
          MouseArea {
            parent: presetPill
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: mouse => {
              if (mouse.button === Qt.LeftButton) {
                Quickshell.execDetached(["niri", "msg", "action", "switch-preset-column-width"]);
                return;
              }
              const p = presetPill.mapToItem(null, 0, presetPill.height);
              presetPopup.anchor.rect.x = p.x;
              presetPopup.anchor.rect.y = p.y + 4;
              presetPopup.visible = !presetPopup.visible;
            }
          }

          PopupWindow {
            id: presetPopup
            anchor.window: bar
            implicitWidth: Math.round(130 * bar.s)
            implicitHeight: presetCol.implicitHeight + Math.round(10 * bar.s)
            color: "transparent"
            grabFocus: true

            Rectangle {
              anchors.fill: parent
              color: root.cSurface
              radius: 0
              border.color: "#3a3a3a"
              border.width: 1

              Column {
                id: presetCol
                anchors.fill: parent
                anchors.margins: Math.round(5 * bar.s)
                spacing: Math.round(2 * bar.s)

                Repeater {
                  model: root.presetWidths
                  delegate: Rectangle {
                    required property var modelData
                    readonly property bool current: root.colPreset === modelData[1]
                    width: presetCol.width
                    height: Math.round(28 * bar.s)
                    radius: 0
                    color: presetItem.containsMouse ? "#3a3a3a" : "transparent"
                    Label {
                      anchors { left: parent.left; leftMargin: 8; verticalCenter: parent.verticalCenter }
                      text: (parent.current ? "󰄬  " : "    ") + modelData[1]
                      color: parent.current ? root.cPurple : root.cFg
                      font.bold: parent.current
                    }
                    MouseArea {
                      id: presetItem
                      anchors.fill: parent
                      hoverEnabled: true
                      onClicked: {
                        presetPopup.visible = false;
                        Quickshell.execDetached(["niri", "msg", "action", "set-column-width", Math.round(modelData[0] * 100) + "%"]);
                      }
                    }
                  }
                }
              }
            }
          }
        }

        // KDE Connect: click to ring the paired phone
        Pill {
          id: ringPill
          Label { text: "󰄜"; color: ringArea.containsMouse ? root.cOrange : root.cFg }
          Label { text: "Ring" }
          MouseArea {
            id: ringArea
            parent: ringPill
            anchors.fill: parent
            hoverEnabled: true
            onClicked: Quickshell.execDetached(["kdeconnect-cli", "--ring", "-d", "2803a5c78d2f4c25812a39ba44a81aa3"])
          }
        }

        Rectangle {
          visible: SystemTray.items.values.length > 0
          height: Math.round(25 * bar.s)
          radius: 0
          color: root.cSurface
          border.color: "#3a3a3a"
          border.width: 1
          implicitWidth: trayRow.implicitWidth + Math.round(16 * bar.s)
        Row {
          id: trayRow
          anchors.centerIn: parent
          spacing: 8
          Repeater {
            model: SystemTray.items
            delegate: MouseArea {
              id: trayBtn
              required property var modelData
              width: Math.round(20 * bar.s); height: width
              acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
              onClicked: mouse => {
                if (mouse.button === Qt.LeftButton) modelData.activate();
                else if (mouse.button === Qt.MiddleButton) modelData.secondaryActivate();
                else {
                  const p = mapToItem(null, 0, height);
                  trayPopup.ax = p.x;
                  trayPopup.ay = p.y + 4;
                  trayPopup.visible = !trayPopup.visible;
                }
              }
              // tray icons are forced to greyscale
              IconImage {
                anchors.fill: parent
                source: modelData.icon
                layer.enabled: true
                layer.effect: MultiEffect { saturation: -1.0 }
              }

              // right-click menu: hover entries with a › to fly out their submenu
              TrayMenu {
                id: trayPopup
                theme: root
                s: bar.s
                menu: trayBtn.modelData.menu
                trayItem: trayBtn.modelData
                parentWin: bar
              }
            }
          }
        }
        }
      }

      // center: workspaces for this monitor (dots)
      // hairline rule along the bottom edge of the bar
      Rectangle {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: 1
        color: "#3a3a3a"
      }

      Column {
        anchors.centerIn: parent
        spacing: 0
        Label {
          anchors.horizontalCenter: parent.horizontalCenter
          width: Math.min(implicitWidth, Math.round(400 * bar.s))
          elide: Text.ElideRight
          font.pixelSize: Math.round(10 * bar.s)
          color: root.cFg
          opacity: 0.7
          text: root.focusedOutput === bar.screen.name ? root.focusedTitle : ""
        }
        Row {
          anchors.horizontalCenter: parent.horizontalCenter
          spacing: 4
          Repeater {
            model: root.workspaces
              .filter(w => w.output === bar.screen.name)
              .sort((a, b) => a.idx - b.idx)
            delegate: Label {
              required property var modelData
              topPadding: 0
              bottomPadding: 0
              leftPadding: 6
              rightPadding: 6
              text: modelData.is_active ? "■" : "□"
              color: modelData.is_urgent ? root.cRed : root.cFg
              MouseArea {
                anchors.fill: parent
                onClicked: Quickshell.execDetached(["niri", "msg", "action", "focus-workspace", String(modelData.idx)])
              }
            }
          }
        }
      }

      // right: status pills
      Row {
        anchors.right: parent.right
        anchors.rightMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        spacing: 8

        // hung program warning (only shown while something is not responding)
        Pill {
          id: hungPill
          visible: root.hungApps.length > 0
          Label { text: "󰀦"; color: root.cRed }
          Label { text: root.hungApps.length > 1 ? root.hungApps.length + " hung" : "Hung" ; color: root.cRed }
          SequentialAnimation on opacity {
            running: hungPill.visible
            loops: Animation.Infinite
            NumberAnimation { to: 0.45; duration: 700 }
            NumberAnimation { to: 1.0; duration: 700 }
          }
          MouseArea {
            parent: hungPill
            anchors.fill: parent
            onClicked: {
              const p = hungPill.mapToItem(null, hungPill.width, hungPill.height);
              hungPopup.anchor.rect.x = Math.max(0, p.x - hungPopup.implicitWidth);
              hungPopup.anchor.rect.y = p.y + 4;
              hungPopup.visible = !hungPopup.visible;
            }
          }

          PopupWindow {
            id: hungPopup
            anchor.window: bar
            implicitWidth: Math.round(360 * bar.s)
            implicitHeight: hungCol.implicitHeight + Math.round(10 * bar.s)
            color: "transparent"

            Timer {
              interval: 500
              running: hungPopup.visible && !hungHover.hovered && hungHover.everEntered
              onTriggered: hungPopup.visible = false
            }
            Timer {
              interval: 6000
              running: hungPopup.visible && !hungHover.everEntered
              onTriggered: hungPopup.visible = false
            }
            Connections {
              target: root
              function onHungAppsChanged() { if (root.hungApps.length === 0) hungPopup.visible = false; }
            }
            onVisibleChanged: if (!visible) hungHover.everEntered = false

            Rectangle {
              anchors.fill: parent
              color: root.cSurface
              radius: 0
              border.color: "#3a3a3a"
              border.width: 1

              HoverHandler {
                id: hungHover
                property bool everEntered: false
                onHoveredChanged: if (hovered) everEntered = true
              }

              Column {
                id: hungCol
                anchors.fill: parent
                anchors.margins: Math.round(5 * bar.s)
                spacing: Math.round(2 * bar.s)

                Repeater {
                  model: root.hungApps
                  delegate: Item {
                    required property var modelData
                    width: hungCol.width
                    height: Math.round(50 * bar.s)
                    Column {
                      anchors.left: parent.left
                      anchors.leftMargin: 8
                      anchors.right: btnRow.left
                      anchors.verticalCenter: parent.verticalCenter
                      Label { width: parent.width; elide: Text.ElideRight; text: modelData.name; color: root.cRed; font.bold: true }
                      Label { width: parent.width; elide: Text.ElideRight; text: modelData.reason; color: "#808080" }
                    }
                    Row {
                      id: btnRow
                      anchors.right: parent.right
                      anchors.rightMargin: 4
                      anchors.verticalCenter: parent.verticalCenter
                      spacing: 4
                      Repeater {
                        model: [
                          { icon: "󰜺", tip: "ignore", color: root.cCyan },
                          { icon: "󰅖", tip: "terminate", color: root.cCyan },
                          { icon: "󰯆", tip: "force kill", color: root.cRed }
                        ]
                        delegate: Rectangle {
                          required property var modelData
                          property var app: parent.parent.modelData
                          width: Math.round(28 * bar.s); height: width; radius: 0
                          color: btnArea.containsMouse ? "#3a3a3a" : "transparent"
                          Label { anchors.centerIn: parent; text: modelData.icon; color: modelData.color }
                          MouseArea {
                            id: btnArea
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: {
                              const pid = parent.app.pid;
                              if (modelData.tip === "ignore") {
                                const ig = Object.assign({}, root.hungIgnored); ig[pid] = true;
                                root.hungIgnored = ig;
                                root.hungApps = root.hungApps.filter(a => a.pid !== pid);
                              } else {
                                Quickshell.execDetached(["kill", modelData.tip === "force kill" ? "-KILL" : "-TERM", pid]);
                              }
                            }
                          }
                        }
                      }
                    }
                  }
                }
              }
            }
          }
        }

        Pill {
          id: volPill
          Label {
            id: vol
            readonly property var audio: Pipewire.defaultAudioSink ? Pipewire.defaultAudioSink.audio : null
            readonly property real level: audio ? audio.volume : 0
            color: audio && audio.muted ? root.cOrange : root.cPink
            text: (audio && audio.muted ? "󰖁" : level > 0.66 ? "󰕾" : level > 0.33 ? "󰖀" : "󰕿")
          }
          Label {
            text: vol.audio && vol.audio.muted ? "Mute" : Math.round(vol.level * 100) + "%"
          }
          MouseArea {
            id: volArea
            parent: volPill
            anchors.fill: parent
            hoverEnabled: true
            onEntered: {
              const p = volPill.mapToItem(null, volPill.width, volPill.height);
              volPopup.anchor.rect.x = Math.max(0, p.x - volPopup.implicitWidth);
              volPopup.anchor.rect.y = p.y + 4;
              volPopup.visible = true;
            }
            onClicked: if (vol.audio) vol.audio.muted = !vol.audio.muted
            onWheel: wheel => {
              if (!vol.audio) return;
              const d = wheel.angleDelta.y > 0 ? 0.02 : -0.02;
              vol.audio.volume = Math.max(0, Math.min(1, vol.audio.volume + d));
            }
          }

          // per-application volume mixer (left click the pill; right click mutes master)
          PopupWindow {
            id: volPopup
            anchor.window: bar
            implicitWidth: Math.round(320 * bar.s)
            implicitHeight: volCol.implicitHeight + Math.round(10 * bar.s)
            color: "transparent"

            // playback streams (one per application)
            readonly property var streams: Pipewire.nodes.values.filter(n => n.isStream && !n.isSink && n.audio)
            readonly property var devices: Pipewire.nodes.values.filter(n => !n.isStream && n.isSink && n.audio)
            PwObjectTracker { objects: volPopup.streams.concat(volPopup.devices) }

            // hover-driven: closes shortly after the pointer leaves both the pill and the popup
            Timer {
              interval: 500
              running: volPopup.visible && !volHover.hovered && !volArea.containsMouse
              onTriggered: volPopup.visible = false
            }

            Rectangle {
              anchors.fill: parent
              color: root.cSurface
              radius: 0
              border.color: "#3a3a3a"
              border.width: 1

              HoverHandler {
                id: volHover
                property bool everEntered: false
                onHoveredChanged: if (hovered) everEntered = true
              }

              Column {
                id: volCol
                anchors.fill: parent
                anchors.margins: Math.round(8 * bar.s)
                spacing: Math.round(8 * bar.s)

                Row {
                  width: volCol.width
                  Label { text: "󰕾 Mixer"; font.bold: true; width: parent.width - mixPct.implicitWidth }
                  Label { id: mixPct; text: vol.audio && vol.audio.muted ? "Mute" : Math.round(vol.level * 100) + "%"; color: "#808080" }
                }
                Label { text: "Outputs"; color: "#808080"; font.bold: true }
                Repeater {
                  model: volPopup.devices
                  delegate: AudioRow {
                    required property var modelData
                    width: volCol.width
                    node: modelData
                    name: modelData.description || modelData.nickname || modelData.name
                    selectable: true
                    current: modelData === Pipewire.defaultAudioSink
                    onPicked: Pipewire.preferredDefaultAudioSink = modelData
                  }
                }
                Rectangle { width: volCol.width; height: 1; color: "#3a3a3a" }
                Label { text: "Apps"; color: "#808080"; font.bold: true }
                Repeater {
                  model: volPopup.streams
                  delegate: AudioRow {
                    required property var modelData
                    width: volCol.width
                    node: modelData
                    name: modelData.properties["application.name"]
                      || modelData.nickname || modelData.description || modelData.name
                  }
                }
                Label { visible: volPopup.streams.length === 0; text: "No active app audio"; color: "#808080" }
                Rectangle {
                  width: volCol.width
                  height: Math.round(26 * bar.s)
                  color: restartMouse.containsMouse ? "#3a3a3a" : "transparent"
                  border.color: "#3a3a3a"
                  border.width: 1
                  Label {
                    anchors.centerIn: parent
                    text: audioRestart.running ? "Restarting…" : "󰑐  Restart audio"
                    color: audioRestart.running ? "#808080" : root.cFg
                  }
                  MouseArea {
                    id: restartMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    enabled: !audioRestart.running
                    onClicked: audioRestart.running = true
                  }
                }
              }
            }
          }
        }

        Pill {
          id: micPill
          visible: Pipewire.defaultAudioSource !== null
          Label {
            id: mic
            readonly property var audio: Pipewire.defaultAudioSource ? Pipewire.defaultAudioSource.audio : null
            color: audio && audio.muted ? root.cOrange : root.cCyan
            text: audio && audio.muted ? "󰍭" : "󰍬"
          }
          Label {
            text: mic.audio && mic.audio.muted ? "Mute" : Math.round((mic.audio ? mic.audio.volume : 0) * 100) + "%"
          }
          MouseArea {
            id: micArea
            parent: micPill
            anchors.fill: parent
            hoverEnabled: true
            onEntered: {
              const p = micPill.mapToItem(null, micPill.width, micPill.height);
              micPopup.anchor.rect.x = Math.max(0, p.x - micPopup.implicitWidth);
              micPopup.anchor.rect.y = p.y + 4;
              micPopup.visible = true;
            }
            onClicked: if (mic.audio) mic.audio.muted = !mic.audio.muted
            onWheel: wheel => {
              if (!mic.audio) return;
              const d = wheel.angleDelta.y > 0 ? 0.02 : -0.02;
              mic.audio.volume = Math.max(0, Math.min(1, mic.audio.volume + d));
            }
          }

          // microphone mixer: input device plus apps that are recording
          PopupWindow {
            id: micPopup
            anchor.window: bar
            implicitWidth: Math.round(320 * bar.s)
            implicitHeight: micCol.implicitHeight + Math.round(10 * bar.s)
            color: "transparent"

            readonly property var streams: Pipewire.nodes.values.filter(n => n.isStream && n.isSink && n.audio)
            readonly property var devices: Pipewire.nodes.values.filter(n => !n.isStream && !n.isSink && n.audio && n.properties["media.class"] === "Audio/Source")
            PwObjectTracker { objects: micPopup.streams.concat(micPopup.devices) }

            Timer {
              interval: 500
              running: micPopup.visible && !micHover.hovered && !micArea.containsMouse
              onTriggered: micPopup.visible = false
            }

            Rectangle {
              anchors.fill: parent
              color: root.cSurface
              radius: 0
              border.color: "#3a3a3a"
              border.width: 1

              HoverHandler {
                id: micHover
                property bool everEntered: false
                onHoveredChanged: if (hovered) everEntered = true
              }

              Column {
                id: micCol
                anchors.fill: parent
                anchors.margins: Math.round(8 * bar.s)
                spacing: Math.round(8 * bar.s)

                Row {
                  width: micCol.width
                  Label { text: "󰍬 Microphone"; font.bold: true; width: parent.width - micPct.implicitWidth }
                  Label { id: micPct; text: mic.audio && mic.audio.muted ? "Mute" : Math.round((mic.audio ? mic.audio.volume : 0) * 100) + "%"; color: "#808080" }
                }
                Label { text: "Inputs"; color: "#808080"; font.bold: true }
                Repeater {
                  model: micPopup.devices
                  delegate: AudioRow {
                    required property var modelData
                    width: micCol.width
                    node: modelData
                    name: modelData.description || modelData.nickname || modelData.name
                    selectable: true
                    current: modelData === Pipewire.defaultAudioSource
                    onPicked: Pipewire.preferredDefaultAudioSource = modelData
                  }
                }
                Rectangle { width: micCol.width; height: 1; color: "#3a3a3a" }
                Label { text: "Apps"; color: "#808080"; font.bold: true }
                Repeater {
                  model: micPopup.streams
                  delegate: AudioRow {
                    required property var modelData
                    width: micCol.width
                    node: modelData
                    name: modelData.properties["application.name"]
                      || modelData.nickname || modelData.description || modelData.name
                  }
                }
                Label { visible: micPopup.streams.length === 0; text: "No active app recording"; color: "#808080" }
              }
            }
          }
        }

        // system: one pill showing whichever metric is under the most pressure
        // (cpu / ram / temp / gpu / vram / disk usage / disk io); hover for the full breakdown
        Pill {
          id: sysPill
          readonly property var metric: root.sysMetric
          Label { text: sysPill.metric.icon; color: root.sevColor(sysPill.metric.severity) }
          Label { text: sysPill.metric.value; color: sysPill.metric.severity > 0 ? root.sevColor(sysPill.metric.severity) : root.cFg }
          MouseArea {
            id: sysHover
            parent: sysPill
            anchors.fill: parent
            hoverEnabled: true
            onEntered: {
              const p = sysPill.mapToItem(null, sysPill.width / 2, sysPill.height);
              sysPopup.anchor.rect.x = Math.max(0, p.x - sysPopup.implicitWidth / 2);
              sysPopup.anchor.rect.y = p.y + 4;
              sysPopup.visible = true;
            }
          }
          Binding { target: root; property: "sysOpen"; value: sysPopup.visible }
          Binding { target: root; property: "coresWanted"; value: sysPopup.visible && (root.sysTab === "overview" || root.sysTab === "cpu") }
          Binding { target: root; property: "topMemWanted"; value: sysPopup.visible && root.sysTab === "overview" }
          Binding { target: root; property: "tempsWanted"; value: sysPopup.visible && root.sysTab === "overview" }
          Binding { target: root; property: "diskWanted"; value: sysPopup.visible && (root.sysTab === "io" || root.sysTab === "disks") }

          // usage bar used by the system popup
          component SysBar: Rectangle {
            property real value: 0
            property color accent: root.cFg
            width: parent ? parent.width : 100
            height: Math.round(5 * bar.s)
            color: "#3a3a3a"
            Rectangle { width: parent.width * Math.max(0, Math.min(1, parent.value / 100)); height: parent.height; color: parent.accent }
          }
          // label / value row
          component SysRow: Row {
            id: sr
            property string label
            property string value
            property color tint: root.cFg
            property int labelWidth: Math.round(150 * bar.s)
            width: parent ? parent.width : 100
            Label { text: sr.label; width: sr.labelWidth; elide: Text.ElideRight; color: "#808080" }
            Label { text: sr.value; color: sr.tint; width: sr.width - sr.labelWidth; horizontalAlignment: Text.AlignRight; elide: Text.ElideRight }
          }
          // one metric: title row, value and a bar
          component SysMetric: Column {
            id: sm
            property string label
            property string value
            property real pct: 0
            property color tint: root.cFg
            width: parent ? parent.width : 100
            spacing: Math.round(3 * bar.s)
            SysRow { label: sm.label; value: sm.value; tint: sm.tint; width: sm.width }
            SysBar { value: sm.pct; accent: sm.tint; width: sm.width }
          }
          component SysTab: Rectangle {
            id: st
            property string label
            property string tab
            readonly property bool active: root.sysTab === tab
            implicitWidth: stLabel.implicitWidth + Math.round(16 * bar.s)
            implicitHeight: Math.round(24 * bar.s)
            color: active ? root.cFg : (stArea.containsMouse ? "#3a3a3a" : "transparent")
            border.color: "#3a3a3a"
            border.width: 1
            Label { id: stLabel; anchors.centerIn: parent; text: st.label; color: st.active ? root.cBg : root.cFg; font.bold: true }
            MouseArea { id: stArea; anchors.fill: parent; hoverEnabled: true; onClicked: root.sysTab = st.tab }
          }

          PopupWindow {
            id: sysPopup
            anchor.window: bar
            implicitWidth: Math.round(400 * bar.s)
            implicitHeight: sysCol.implicitHeight + Math.round(20 * bar.s)
            color: "transparent"

            Timer {
              interval: 500
              running: sysPopup.visible && !sysPopHover.hovered && !sysHover.containsMouse
              onTriggered: sysPopup.visible = false
            }

            Rectangle {
              anchors.fill: parent
              color: root.cSurface
              border.color: "#3a3a3a"
              border.width: 1
              HoverHandler { id: sysPopHover }

              Column {
                id: sysCol
                anchors.fill: parent
                anchors.margins: Math.round(10 * bar.s)
                spacing: Math.round(8 * bar.s)

                Row {
                  width: sysCol.width
                  Label { text: "System"; font.bold: true; width: parent.width - sysStatus.implicitWidth }
                  Label { id: sysStatus; text: ["Nominal", "Warning", "Critical"][sysPill.metric.severity]; color: root.sevColor(sysPill.metric.severity); font.bold: true }
                }
                Row {
                  spacing: Math.round(2 * bar.s)
                  SysTab { label: "Overview"; tab: "overview" }
                  SysTab { label: "CPU"; tab: "cpu" }
                  SysTab { label: "GPU"; tab: "gpu"; visible: root.gpuAvail }
                  SysTab { label: "I/O"; tab: "io" }
                  SysTab { label: "Disks"; tab: "disks" }
                  SysTab { label: "Processes"; tab: "processes" }
                }

                // ---- overview ----
                Column {
                  width: sysCol.width
                  visible: root.sysTab === "overview"
                  spacing: Math.round(8 * bar.s)
                  SysMetric { label: "CPU"; value: root.cpu + "%"; pct: root.cpu; tint: root.sevColor(SystemStatus.severity("cpu", root.cpu)) }
                  SysMetric { label: "Memory"; value: root.mem + "%"; pct: root.mem; tint: root.sevColor(SystemStatus.severity("memory", root.mem)) }
                  SysMetric { label: "CPU temperature"; value: root.temp + "°C"; pct: root.temp; tint: root.sevColor(SystemStatus.severity("temperature", root.temp)) }
                  SysMetric { visible: root.gpuAvail; label: "GPU"; value: root.gpu + "%"; pct: root.gpu; tint: root.sevColor(SystemStatus.severity("gpu", root.gpu)) }
                  SysMetric { visible: root.gpuAvail; label: "VRAM"; value: root.gpuMemUsed + " / " + root.gpuMemTotal + " MiB"; pct: root.gpuMemTotal > 0 ? root.gpuMemUsed * 100 / root.gpuMemTotal : 0; tint: root.sevColor(SystemStatus.severity("vram", root.gpuMemTotal > 0 ? root.gpuMemUsed * 100 / root.gpuMemTotal : 0)) }
                  SysMetric { visible: root.diskMounts.length > 0; label: "Fullest disk"; value: root.diskMaxPct + "%"; pct: root.diskMaxPct; tint: root.sevColor(SystemStatus.severity("volume", root.diskMaxPct)) }
                  Label { text: "Top memory"; color: "#808080"; font.bold: true }
                  Repeater {
                    model: root.topMem
                    delegate: SysRow {
                      required property var modelData
                      width: sysCol.width
                      label: modelData.name
                      value: modelData.mb >= 1024 ? (modelData.mb / 1024).toFixed(1) + " GiB" : modelData.mb + " MiB"
                    }
                  }
                  Label { text: "Temperatures"; color: "#808080"; font.bold: true }
                  Repeater {
                    model: root.temps
                    delegate: SysRow {
                      required property var modelData
                      width: sysCol.width
                      label: modelData.name
                      value: modelData.c + "°C"
                      tint: root.sevColor(SystemStatus.severity("temperature", modelData.c))
                    }
                  }
                }

                // ---- cpu ----
                Column {
                  width: sysCol.width
                  visible: root.sysTab === "cpu"
                  spacing: Math.round(8 * bar.s)
                  SysMetric { label: "Total"; value: root.cpu + "%"; pct: root.cpu; tint: root.sevColor(SystemStatus.severity("cpu", root.cpu)) }
                  Label { text: "Per core"; color: "#808080"; font.bold: true }
                  Grid {
                    columns: 2
                    columnSpacing: Math.round(18 * bar.s)
                    rowSpacing: Math.round(4 * bar.s)
                    Repeater {
                      model: root.cores
                      delegate: Row {
                        required property int modelData
                        required property int index
                        spacing: Math.round(6 * bar.s)
                        Label { text: ("" + index).padStart(2, " "); color: "#808080"; width: Math.round(20 * bar.s) }
                        Rectangle {
                          width: Math.round(80 * bar.s); height: Math.round(8 * bar.s)
                          anchors.verticalCenter: parent.verticalCenter
                          color: "#3a3a3a"
                          Rectangle {
                            width: parent.width * Math.min(100, modelData) / 100
                            height: parent.height
                            color: root.sevColor(SystemStatus.severity("cpu", modelData))
                          }
                        }
                        Label { text: ("" + modelData).padStart(3, " ") + "%"; width: Math.round(40 * bar.s) }
                      }
                    }
                  }
                }

                // ---- gpu ----
                Column {
                  width: sysCol.width
                  visible: root.sysTab === "gpu"
                  spacing: Math.round(8 * bar.s)
                  SysMetric { label: "GPU"; value: root.gpu + "%"; pct: root.gpu; tint: root.sevColor(SystemStatus.severity("gpu", root.gpu)) }
                  SysMetric { label: "VRAM"; value: root.gpuMemUsed + " / " + root.gpuMemTotal + " MiB"; pct: root.gpuMemTotal > 0 ? root.gpuMemUsed * 100 / root.gpuMemTotal : 0; tint: root.sevColor(SystemStatus.severity("vram", root.gpuMemTotal > 0 ? root.gpuMemUsed * 100 / root.gpuMemTotal : 0)) }
                  SysMetric { label: "Temperature"; value: root.gpuTemp + "°C"; pct: root.gpuTemp; tint: root.sevColor(SystemStatus.severity("temperature", root.gpuTemp)) }
                }

                // ---- disk io ----
                Column {
                  width: sysCol.width
                  visible: root.sysTab === "io"
                  spacing: Math.round(8 * bar.s)
                  Repeater {
                    model: root.diskIo
                    delegate: Column {
                      required property var modelData
                      width: sysCol.width
                      spacing: Math.round(3 * bar.s)
                      SysRow { width: sysCol.width; label: modelData.name; value: "R " + modelData.r.toFixed(1) + "  W " + modelData.w.toFixed(1) + " MiB/s   " + modelData.busy + "%"; tint: root.sevColor(SystemStatus.severity("diskIo", modelData.busy)) }
                      SysBar { width: sysCol.width; value: modelData.busy; accent: root.sevColor(SystemStatus.severity("diskIo", modelData.busy)) }
                    }
                  }
                }

                // ---- disks ----
                Column {
                  width: sysCol.width
                  visible: root.sysTab === "disks"
                  spacing: Math.round(8 * bar.s)
                  Repeater {
                    model: root.diskMounts
                    delegate: SysMetric {
                      required property var modelData
                      width: sysCol.width
                      label: modelData.mount.replace("/home/eclipxia", "~")
                      value: modelData.used.toFixed(0) + " / " + modelData.size.toFixed(0) + " GiB  " + modelData.pct + "%"
                      pct: modelData.pct
                      tint: root.sevColor(SystemStatus.severity("volume", modelData.pct))
                    }
                  }
                }

                // ---- processes ----
                Column {
                  width: sysCol.width
                  visible: root.sysTab === "processes"
                  spacing: Math.round(4 * bar.s)
                  Row {
                    width: sysCol.width
                    Label { text: "Name"; color: "#808080"; font.bold: true; width: sysCol.width - Math.round(150 * bar.s) }
                    Label { text: "CPU"; color: "#808080"; font.bold: true; width: Math.round(60 * bar.s); horizontalAlignment: Text.AlignRight }
                    Label { text: "Memory"; color: "#808080"; font.bold: true; width: Math.round(90 * bar.s); horizontalAlignment: Text.AlignRight }
                  }
                  Repeater {
                    model: root.procs
                    delegate: Row {
                      required property var modelData
                      width: sysCol.width
                      Label { text: modelData.name; width: sysCol.width - Math.round(150 * bar.s); elide: Text.ElideRight }
                      Label { text: modelData.cpu.toFixed(1) + "%"; width: Math.round(60 * bar.s); horizontalAlignment: Text.AlignRight; color: root.sevColor(SystemStatus.severity("cpu", modelData.cpu)) }
                      Label { text: modelData.mb >= 1024 ? (modelData.mb / 1024).toFixed(1) + " GiB" : modelData.mb + " MiB"; width: Math.round(90 * bar.s); horizontalAlignment: Text.AlignRight }
                    }
                  }
                }
              }
            }
          }
        }

        // monitor brightness: click for a slider per monitor, scroll to change all
        Pill {
          id: brightPill
          Label { text: "󰃟"; color: root.cCyan }
          Label { text: root.monitors.length ? Math.round(root.monitors.reduce((a, m) => a + m.value, 0) / root.monitors.length) + "%" : "--" }
          MouseArea {
            parent: brightPill
            anchors.fill: parent
            onClicked: {
              const p = brightPill.mapToItem(null, brightPill.width / 2, brightPill.height);
              brightPopup.anchor.rect.x = Math.max(0, p.x - brightPopup.implicitWidth / 2);
              brightPopup.anchor.rect.y = p.y + 4;
              if (!brightPopup.visible) ddcGet.running = true;
              brightPopup.visible = !brightPopup.visible;
            }
            onWheel: wheel => {
              for (const m of root.monitors)
                root.setBrightness(m.bus, Math.max(0, Math.min(m.max, m.value + (wheel.angleDelta.y > 0 ? 5 : -5))));
            }
          }
          Component.onCompleted: ddcGet.running = true

          PopupWindow {
            id: brightPopup
            anchor.window: bar
            implicitWidth: Math.round(260 * bar.s)
            implicitHeight: brightCol.implicitHeight + Math.round(16 * bar.s)
            color: "transparent"

            Timer {
              interval: 500
              running: brightPopup.visible && !brightHover.hovered && brightHover.everEntered
              onTriggered: brightPopup.visible = false
            }
            Timer {
              interval: 6000
              running: brightPopup.visible && !brightHover.everEntered
              onTriggered: brightPopup.visible = false
            }
            onVisibleChanged: if (!visible) brightHover.everEntered = false

            Rectangle {
              anchors.fill: parent
              color: root.cSurface
              radius: 0
              border.color: "#3a3a3a"
              border.width: 1

              HoverHandler {
                id: brightHover
                property bool everEntered: false
                onHoveredChanged: if (hovered) everEntered = true
              }

              Column {
                id: brightCol
                anchors.fill: parent
                anchors.margins: Math.round(8 * bar.s)
                spacing: Math.round(6 * bar.s)
                Label { text: "Brightness"; font.bold: true }
                Label { visible: root.monitors.length === 0; text: "No DDC monitors found"; color: root.cOrange }
                Repeater {
                  model: root.monitors
                  delegate: Column {
                    required property var modelData
                    width: brightCol.width
                    Label { text: modelData.name + "  " + modelData.value + "%" }
                    QQC.Slider {
                      width: parent.width
                      from: 0
                      to: modelData.max
                      stepSize: 1
                      value: modelData.value
                      onMoved: root.setBrightness(modelData.bus, Math.round(value))
                    }
                  }
                }
              }
            }
          }
        }

        // battery (only shown when a battery exists)
        Pill {
          id: batt
          readonly property var dev: UPower.displayDevice
          readonly property bool charging: dev && (dev.state === UPowerDeviceState.Charging || dev.state === UPowerDeviceState.FullyCharged)
          readonly property int pct: dev ? Math.round(dev.percentage * 100) : 0
          readonly property var dischIcons: ["󰁺","󰁻","󰁼","󰁽","󰁾","󰁿","󰂀","󰂁","󰂂","󰁹"]
          readonly property var chIcons: ["󰢜","󰂆","󰂇","󰂈","󰢝","󰂉","󰂉","󰂊","󰂋","󰂅"]
          visible: dev && dev.isPresent
          Label {
            text: (batt.charging ? batt.chIcons : batt.dischIcons)[Math.min(9, Math.floor(batt.pct / 10))]
            color: batt.charging ? root.cGreen : (batt.pct <= 15 ? root.cRed : batt.pct <= 30 ? root.cOrange : root.cYellow)
          }
          Label { text: batt.pct + "%" }
        }

        // media: now playing from any MPRIS player. click: play/pause, right-click: next, middle: previous
        Pill {
          id: mediaPill
          visible: mediaService.ready
          Label { text: mediaService.status === "Playing" ? "󰐊" : "󰏤"; color: root.cCyan }
          Label {
            text: (mediaService.artist ? mediaService.artist + " - " : "") + mediaService.title
            elide: Text.ElideRight
            width: Math.min(implicitWidth, Math.round(260 * bar.s))
          }
          MouseArea {
            id: mediaHover
            parent: mediaPill
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            onClicked: mouse => {
              if (mouse.button === Qt.RightButton) mediaService.run("next");
              else if (mouse.button === Qt.MiddleButton) mediaService.run("previous");
              else mediaService.run("play-pause");
            }
          }
          Tip { target: mediaPill; show: mediaHover.containsMouse; Label { text: mediaService.playerName + "\n" + mediaService.title + (mediaService.album ? "\n" + mediaService.album : "") } }
        }

        // keep awake: click to block idle/sleep via systemd-inhibit
        Pill {
          id: awakePill
          Label { text: keepAwake.enabled ? "󰅶" : "󰾪"; color: keepAwake.error ? root.cRed : (keepAwake.enabled ? root.cOrange : root.cCyan) }
          MouseArea {
            id: awakeHover
            parent: awakePill
            anchors.fill: parent
            hoverEnabled: true
            onClicked: keepAwake.enabled = !keepAwake.enabled
          }
          Tip { target: awakePill; show: awakeHover.containsMouse; Label { text: keepAwake.error ? keepAwake.error : (keepAwake.enabled ? "Keep awake: on" : "Keep awake: off") + "\nClick to toggle" } }
        }

        // keyboard layout: click to switch between the layouts
        Pill {
          id: kbPill
          visible: root.kbNames.length > 1
          Label { text: "󰌌"; color: root.cCyan }
          Label { text: root.kbShort }
          MouseArea {
            id: kbHover
            parent: kbPill
            anchors.fill: parent
            hoverEnabled: true
            onClicked: Quickshell.execDetached(["niri", "msg", "action", "switch-layout", "next"])
          }
          Tip { target: kbPill; show: kbHover.containsMouse; Label { text: "Keyboard: " + root.kbName + "\nClick to switch" } }
        }

        // notification center: click for the flyout, right-click discards everything
        Pill {
          id: bellPill
          readonly property int count: nc.all.values.length
          Label {
            text: bellPill.count > 0 ? "󰂚" : "󰂜"
            color: bellPill.count > 0 ? root.cOrange : root.cYellow
          }
          Label { visible: bellPill.count > 0; text: bellPill.count; color: root.cOrange }
          MouseArea {
            parent: bellPill
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: mouse => {
              if (mouse.button === Qt.RightButton) { nc.dismissAll(); return; }
              const p = bellPill.mapToItem(null, bellPill.width, bellPill.height);
              histPopup.anchor.rect.x = Math.max(0, p.x - histPopup.implicitWidth);
              histPopup.anchor.rect.y = p.y + 4;
              histPopup.visible = !histPopup.visible;
            }
          }

          PopupWindow {
            id: histPopup
            anchor.window: bar
            implicitWidth: Math.round(400 * bar.s)
            implicitHeight: Math.round(44 * bar.s)
                + (bellPill.count === 0 ? Math.round(40 * bar.s)
                   : Math.min(histList.contentHeight, Math.round(bar.screen.height * 0.6)))
            color: "transparent"

            Timer {
              interval: 800
              running: histPopup.visible && !histHover.hovered && histHover.everEntered
              onTriggered: histPopup.visible = false
            }
            Timer {
              interval: 6000
              running: histPopup.visible && !histHover.everEntered
              onTriggered: histPopup.visible = false
            }
            onVisibleChanged: if (!visible) histHover.everEntered = false

            Rectangle {
              anchors.fill: parent
              color: root.cBg
              radius: 0
              border.color: "#3a3a3a"
              border.width: 1

              HoverHandler {
                id: histHover
                property bool everEntered: false
                onHoveredChanged: if (hovered) everEntered = true
              }

              // header: title + discard all
              Item {
                id: histHead
                anchors { top: parent.top; left: parent.left; right: parent.right }
                height: Math.round(38 * bar.s)
                Label {
                  anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
                  text: "Notifications" + (bellPill.count > 0 ? "  (" + bellPill.count + ")" : "")
                  color: root.cYellow; font.bold: true
                }
                Rectangle {
                  visible: bellPill.count > 0
                  anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                  width: discardLbl.implicitWidth + Math.round(18 * bar.s)
                  height: Math.round(24 * bar.s)
                  radius: 0
                  color: discardArea.containsMouse ? "#3a3a3a" : "transparent"
                  border.color: discardArea.containsMouse ? root.cRed : "#3a3a3a"
                  border.width: 1
                  Label { id: discardLbl; anchors.centerIn: parent; text: "󰩺  Discard all"; color: root.cRed }
                  MouseArea {
                    id: discardArea
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: { nc.dismissAll(); histPopup.visible = false; }
                  }
                }
              }
              Rectangle { id: histSep; anchors { top: histHead.bottom; left: parent.left; right: parent.right } height: 1; color: "#3a3a3a" }

              Label {
                visible: bellPill.count === 0
                anchors { top: histSep.bottom; left: parent.left; right: parent.right; bottom: parent.bottom }
                horizontalAlignment: Text.AlignHCenter
                text: "No notifications"
                color: "#808080"
              }

              // scrollable list, newest first
              ListView {
                id: histList
                visible: bellPill.count > 0
                anchors { top: histSep.bottom; left: parent.left; right: parent.right; bottom: parent.bottom; margins: 1 }
                clip: true
                spacing: 2
                boundsBehavior: Flickable.StopAtBounds
                model: nc.all.values.slice().reverse()
                QQC.ScrollBar.vertical: QQC.ScrollBar { policy: QQC.ScrollBar.AsNeeded }
                delegate: NotifCard {
                  required property var modelData
                  notif: modelData
                  theme: root
                  s: bar.s
                  width: histList.width
                  expanded: !!nc.expandedIds[modelData.id]
                  arrived: nc.arrivals[modelData.id] || new Date()
                  onToggled: nc.toggleExpanded(modelData.id)
                }
              }
            }
          }
        }

        // power menu
        Pill {
          id: powerPill
          Label { text: "⏻"; color: root.cCyan }
          MouseArea {
            parent: powerPill
            anchors.fill: parent
            onClicked: {
              const p = powerPill.mapToItem(null, powerPill.width, powerPill.height);
              powerPopup.anchor.rect.x = p.x - powerPopup.implicitWidth;
              powerPopup.anchor.rect.y = p.y + 4;
              powerPopup.visible = !powerPopup.visible;
            }
          }

          PopupWindow {
            id: powerPopup
            anchor.window: bar
            implicitWidth: Math.round(150 * bar.s)
            implicitHeight: powerCol.implicitHeight + Math.round(10 * bar.s)
            color: "transparent"

            Timer {
              interval: 500
              running: powerPopup.visible && !powerHover.hovered && powerHover.everEntered
              onTriggered: powerPopup.visible = false
            }
            Timer {
              interval: 6000
              running: powerPopup.visible && !powerHover.everEntered
              onTriggered: powerPopup.visible = false
            }
            onVisibleChanged: if (!visible) powerHover.everEntered = false

            Rectangle {
              anchors.fill: parent
              color: root.cSurface
              radius: 0
              border.color: "#3a3a3a"
              border.width: 1

              HoverHandler {
                id: powerHover
                property bool everEntered: false
                onHoveredChanged: if (hovered) everEntered = true
              }

              Column {
                id: powerCol
                anchors.fill: parent
                anchors.margins: Math.round(5 * bar.s)

                Repeater {
                  model: [
                    { label: "󰌾  Lock", cmd: ["qs", "ipc", "call", "lock", "lock"], color: root.cFg },
                    { label: "󰤄  Suspend", cmd: ["systemctl", "suspend"], color: root.cCyan },
                    { label: "󰍃  Log out", cmd: ["niri", "msg", "action", "quit", "--skip-confirmation"], color: root.cCyan },
                    { label: "󰜉  Reboot", cmd: ["systemctl", "reboot"], color: root.cYellow },
                    { label: "⏻  Shutdown", cmd: ["systemctl", "poweroff"], color: root.cCyan }
                  ]
                  delegate: Rectangle {
                    required property var modelData
                    width: powerCol.width
                    height: Math.round(28 * bar.s)
                    radius: 0
                    color: powerItem.containsMouse ? "#3a3a3a" : "transparent"
                    Label {
                      anchors.verticalCenter: parent.verticalCenter
                      anchors.left: parent.left
                      anchors.leftMargin: 8
                      text: modelData.label
                      color: modelData.color
                    }
                    MouseArea {
                      id: powerItem
                      anchors.fill: parent
                      hoverEnabled: true
                      onClicked: {
                        powerPopup.visible = false;
                        Quickshell.execDetached(modelData.cmd);
                      }
                    }
                  }
                }
              }
            }
          }
        }
      }
    }
  }
}
