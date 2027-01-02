//@ pragma UseQApplication
//@ pragma IconTheme breeze-dark
pragma ComponentBehavior: Bound

import Quickshell
import Quickshell.Io
import Quickshell.Services.Notifications
import Quickshell.Services.SystemTray
import Quickshell.Services.UPower
import Quickshell.Wayland._IdleInhibitor
import Quickshell.Wayland._IdleNotify
import Quickshell.Wayland._WlrLayerShell
import Quickshell.Widgets
import QtCore
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "Format.js" as Format
import "NiriEvents.js" as NiriEvents
import "SystemStatus.js" as SystemStatus
import "Weather.js" as Weather

Scope {
  id: root

  property string niriMsgBin: Quickshell.shellDir + "/bin/niri-msg"
  property string metricsBin: Quickshell.shellDir + "/bin/metrics"
  property string workspaceThumbnailBin: Quickshell.shellDir + "/bin/workspace-thumbnail"
  readonly property int burnInSaverTimeoutMs: burnInSaverDemo ? 1000 : 15 * 60 * 1000
  // oxwc has a fixed set of numbered tags, so show them all as numbers.
  readonly property bool numberedTags: !!Quickshell.env("OXWC_SOCKET")
  readonly property bool burnInSaverDemo: Quickshell.env("QUICKSHELL_BURN_IN_SAVER_DEMO") === "1"
  property double burnInNowMs: Date.now()
  property string focusedOutputName: ""
  signal displayPopupRequested(string outputName)
  property var outputLastActiveMs: ({})
  property var currentDateTime: new Date()
  property string compactTime: Qt.formatDateTime(new Date(), "HH:mm")
  property string fullTime: Qt.formatDateTime(new Date(), "yy-MM-dd HH:mm:ss")
  property var workspaces: []
  property var windows: []
  property int workspaceThumbnailVersion: 0
  property var keyboardLayouts: ({
    "names": [],
    "current_idx": -1
  })
  property var metrics: ({
    "cpu": 0,
    "cpuModel": "",
    "cpuCores": [],
    "memoryUsed": 0,
    "memoryAvailable": 0,
    "memoryTotal": 0,
    "memoryAvailablePercent": 100,
    "temperature": -1,
    "diskIo": [],
    "disks": [],
    "diskPressure": 0,
    "diskPressureLabel": "--",
    "zfsPools": [],
    "zfsStatus": "Pool health unavailable",
    "zfsScans": [],
    "zfsSnapshotCount": 0,
    "gpus": []
  })
  property string systemInfoTab: "overview"
  readonly property var systemMetric: root.highestPressureMetric()
  property string processSort: "cpu-now"
  readonly property bool processMonitorActive: popupActivity.processesActive
  readonly property var processes: processService.state
  readonly property var media: ({
    "ready": mediaService.ready,
    "identity": mediaService.identity,
    "status": mediaService.status,
    "player": mediaService.playerName,
    "artist": mediaService.artist,
    "title": mediaService.title,
    "album": mediaService.album
  })
  property bool notificationsDnd: false
  readonly property int notificationToastTimeoutMs: 10000
  property double notificationToastNowMs: Date.now()
  property var notificationToasts: []
  property var weather: ({
    "ready": false,
    "tempC": null,
    "description": "",
    "feelsLikeC": null,
    "humidity": null,
    "windMetersPerSecond": null,
    "today": [],
    "days": []
  })
  property double weatherUpdatedAt: 0
  readonly property var volume: ({
    "ready": audioService.ready && audioService.defaultSink !== null && audioService.defaultSink.audio !== null,
    "volume": audioService.defaultSink && audioService.defaultSink.audio ? audioService.defaultSink.audio.volume : 0,
    "muted": audioService.defaultSink && audioService.defaultSink.audio ? audioService.defaultSink.audio.muted : false
  })
  readonly property var microphone: ({
    "ready": audioService.ready && audioService.defaultSource !== null && audioService.defaultSource.audio !== null,
    "volume": audioService.defaultSource && audioService.defaultSource.audio ? audioService.defaultSource.audio.volume : 0,
    "muted": audioService.defaultSource && audioService.defaultSource.audio ? audioService.defaultSource.audio.muted : false
  })
  property bool mixerDragging: false
  property var pendingMixerVolume: null
  property bool microphoneDragging: false
  property var pendingMicrophoneVolume: null
  readonly property var battery: UPower.displayDevice

  AudioService {
    id: audioService
    objectName: "audioService"
    playbackActive: popupActivity.volumeActive
    recordingActive: popupActivity.microphoneActive
  }

  AudioShareService { id: audioShare; objectName: "audioShare"; active: popupActivity.volumeActive }

  PopupActivity { id: popupActivity; objectName: "popupActivity" }

  DisplayService {
    id: displayService
    objectName: "displayService"
  }

  DisplayLayoutService {
    id: displayLayoutService
    objectName: "displayLayoutService"
    focusedOutputName: root.focusedOutputName
    onTopologyChanged: displayService.refresh(true)
  }

  IpcHandler {
    target: "display"
    function toggle(): void {
      if (Quickshell.screens.length === 0) return;
      root.displayPopupRequested(root.focusedOutputName || Quickshell.screens[0].name);
    }
  }

  KeepAwakeService {
    id: keepAwake
    onEnabledChanged: {
      for (const screen of Quickshell.screens) root.markOutputActive(screen.name);
      if (enabled) Quickshell.execDetached(["sh", root.niriMsgBin, "action", "power-on-monitors"]);
    }
  }

  PowerService { id: powerService; objectName: "powerService" }

  MediaService {
    id: mediaService
  }

  // palette for TrayMenu.qml and ClipboardMenu.qml
  QtObject {
    id: popupTheme
    readonly property color cBg: root.popupBackground
    readonly property color cSurface: root.popupBackground
    readonly property color cFg: root.popupText
    readonly property color cCyan: root.popupText
    readonly property color cPurple: root.popupText
    readonly property color cRed: root.urgent
    readonly property color cMuted: root.barMutedText
    readonly property color cHover: root.barHover
    readonly property color cLine: root.barHighlight
    readonly property string fontFamily: "JetBrainsMono Nerd Font"
  }

  Lock {
    id: sessionLock
    objectName: "sessionLock"
    cSurface: root.popupBackground
    cFg: root.popupText
    cPurple: root.barMutedText
    cPink: root.popupText
    cRed: root.urgent
  }

  HungService { id: hungService; objectName: "hungService" }

  ClipboardMenu {
    id: clipboardMenu
    objectName: "clipboardMenu"
    theme: popupTheme
  }

  Launcher {
    id: launcher
    objectName: "launcher"
    theme: popupTheme
    niriMsgBin: root.niriMsgBin
  }

  // niri binds Mod+Space to this
  IpcHandler {
    target: "launcher"
    function toggle(): void { launcher.toggle(root.focusedOutputName); }
  }

  // niri binds Mod+V to this
  IpcHandler {
    target: "clipboard"
    function toggle(): void { clipboardMenu.toggle(root.focusedOutputName); }
  }

  // ---- linked calendars (read-only ICS feeds, see cal-events.py) ----
  property var calEvents: ({})
  property var calList: []
  property string calStatus: "ok"
  property string calMsg: ""
  property string calSelected: ""
  property int calMonthOffset: 0
  property var calHidden: ({}) // calendar name -> true
  property string calLinkMessage: ""
  property bool calReloadPending: false

  function dateKey(date) {
    return Qt.formatDate(date, "yyyy-MM-dd");
  }
  function calendarColor(index) {
    return root.calList[index] ? root.calList[index].color : root.popupText;
  }
  function eventsOn(key) {
    return (root.calEvents[key] || []).filter(event => {
      const calendar = root.calList[event.cal];
      return !calendar || !root.calHidden[calendar.name];
    });
  }
  function eventColorsOn(key) {
    const calendars = root.eventsOn(key).map(event => event.cal);
    return calendars.filter((cal, index) => calendars.indexOf(cal) === index).slice(0, 3)
      .map(cal => root.calendarColor(cal));
  }
  function toggleCalendar(name) {
    const hidden = Object.assign({}, root.calHidden);
    if (hidden[name]) delete hidden[name];
    else hidden[name] = true;
    root.calHidden = hidden;
  }
  function reloadCalendar() {
    if (calProc.running) root.calReloadPending = true;
    else calProc.running = true;
  }
  function linkCalendar() {
    if (calLinkProc.running) return;
    root.calLinkMessage = "Checking link...";
    calLinkProc.running = true;
  }

  Process {
    id: calLinkProc
    command: [Quickshell.shellDir + "/link-calendar.sh"]
    stdout: StdioCollector {
      onStreamFinished: root.calLinkMessage = text.trim()
    }
    onExited: code => { if (code === 0) root.reloadCalendar(); }
  }

  Process {
    id: calProc
    command: [Quickshell.shellDir + "/cal-events.py"]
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
  Connections {
    target: calProc
    function onRunningChanged() {
      if (calProc.running || !root.calReloadPending) return;
      root.calReloadPending = false;
      calProc.running = true;
    }
  }

  // ---- focused window, column width preset ----
  readonly property var focusedWindow: root.windows.find(client => client.is_focused) || null
  readonly property string focusedOutputOfWindow: {
    const workspace = root.focusedWindow ? root.workspaces.find(w => w.id === root.focusedWindow.workspace_id) : null;
    return workspace ? workspace.output : "";
  }
  readonly property int layoutGap: 20
  readonly property var presetWidths: [[0.25, "1/4"], [0.33333, "1/3"], [0.5, "1/2"], [0.66667, "2/3"], [0.75, "3/4"], [1.0, "Full"]]
  readonly property string columnPreset: {
    const client = root.focusedWindow;
    if (!client || client.is_floating || !client.layout || !client.layout.tile_size) return "";
    const screen = Quickshell.screens.find(candidate => candidate.name === root.focusedOutputOfWindow);
    if (!screen) return "";
    const share = (client.layout.tile_size[0] + root.layoutGap) / (screen.width - root.layoutGap);
    const preset = root.presetWidths.find(entry => Math.abs(share - entry[0]) < 0.01);
    return preset ? preset[1] : Math.round(share * 100) + "%";
  }

  ProcessService {
    id: processService
    objectName: "processService"
    active: popupActivity.processesActive
    sort: root.processSort
  }

  function workspaceList(outputName) {
    const workspaces = root.workspaces.filter(workspace => workspace.output === outputName)
      .sort((left, right) => left.idx - right.idx);

    if (root.numberedTags) {
      return workspaces;
    }

    return workspaces.filter((workspace, index) => !root.trailingEmptyWorkspace(workspace, index, workspaces));
  }

  function focusWorkspace(workspace) {
    if (workspace) {
      Quickshell.execDetached(["sh", root.niriMsgBin, "action", "focus-workspace", String(workspace.idx)]);
    }
  }

  function workspaceThumbnailPath(workspace) {
    if (!workspace) {
      return "";
    }

    const runtimeDir = StandardPaths.writableLocation(StandardPaths.RuntimeLocation) || "/tmp";
    const output = String(workspace.output || "unknown").replace(/[^A-Za-z0-9_.-]/g, "_");
    const index = String(workspace.idx || "unknown").replace(/[^A-Za-z0-9_.-]/g, "_");
    return runtimeDir + "/quickshell-workspace-thumbnails/" + output + "-" + index + ".png";
  }

  function workspaceThumbnailSource(workspace) {
    if (!workspace) {
      return "";
    }

    const path = root.workspaceThumbnailPath(workspace);
    if (path === "") {
      return "";
    }

    return (path.indexOf("file:") === 0 ? path : "file://" + path) + "?v=" + root.workspaceThumbnailVersion;
  }

  function captureWorkspaceThumbnail(workspace) {
    if (!workspace || !workspace.is_active || root.workspaceThumbnailBin === "") {
      return;
    }

    root.workspaceThumbnailVersion += 1;
    Quickshell.execDetached(["sh", root.workspaceThumbnailBin, workspace.output || "unknown", String(workspace.idx)]);
    workspaceThumbnailRefreshTimer.restart();
  }

  function updateNiriWorkspaces(workspaces) {
    root.workspaces = workspaces;
    const focusedWorkspace = workspaces.find(workspace => workspace.is_focused);
    if (focusedWorkspace && focusedWorkspace.output) {
      root.noteFocusedOutput(focusedWorkspace.output);
    }
  }

  function handleNiriEvent(data) {
    const line = String(data || "").trim();
    if (line === "") {
      return;
    }

    try {
      const event = JSON.parse(line);
      const workspaces = NiriEvents.applyWorkspaces(root.workspaces, event);
      if (workspaces !== root.workspaces) {
        root.updateNiriWorkspaces(workspaces);
      }

      const windows = NiriEvents.applyWindows(root.windows, event);
      if (windows !== root.windows) {
        root.windows = windows;
      }

      const keyboardLayouts = NiriEvents.applyKeyboardLayouts(root.keyboardLayouts, event);
      if (keyboardLayouts !== root.keyboardLayouts) {
        root.keyboardLayouts = keyboardLayouts;
      }
    } catch (error) {
      console.warn("failed to parse niri event", error, line);
    }
  }

  function markOutputActive(outputName) {
    if (!outputName) {
      return;
    }

    root.burnInNowMs = Date.now();
    const updated = Object.assign({}, root.outputLastActiveMs);
    updated[outputName] = root.burnInNowMs;
    root.outputLastActiveMs = updated;
  }

  function markFocusedOutputActive() {
    root.markOutputActive(root.focusedOutputName);
  }

  function noteFocusedOutput(outputName) {
    if (!outputName) {
      return;
    }

    const previousOutputName = root.focusedOutputName;
    root.focusedOutputName = outputName;
    if (previousOutputName !== outputName || root.outputLastActiveMs[outputName] === undefined) {
      root.markOutputActive(outputName);
    }
  }

  function outputBurnInSaverActive(outputName) {
    if (keepAwake.enabled || !outputName) {
      return false;
    }

    const lastActive = root.outputLastActiveMs[outputName];
    if (lastActive === undefined) {
      return false;
    }

    return root.burnInNowMs - lastActive >= root.burnInSaverTimeoutMs;
  }

  function anyBurnInSaverActive() {
    for (let index = 0; index < Quickshell.screens.length; index += 1) {
      const screen = Quickshell.screens[index];
      if (root.outputBurnInSaverActive(screen.name)) {
        return true;
      }
    }

    return false;
  }

  function refreshWeather() {
    if (popupActivity.clockActive && !weatherProcess.running
        && (!root.weather.ready || Date.now() - root.weatherUpdatedAt >= 900000)) {
      weatherProcess.exec(weatherProcess.command);
    }
  }

  function refreshClock() {
    const now = new Date();
    root.currentDateTime = now;
    root.compactTime = Qt.formatDateTime(now, "HH:mm");
    root.fullTime = Qt.formatDateTime(now, "yy-MM-dd HH:mm:ss");
  }

  Connections {
    target: popupActivity
    function onClockActiveChanged() {
      root.refreshClock();
      if (popupActivity.clockActive) {
        root.calMonthOffset = 0;
        root.calSelected = root.dateKey(new Date());
        root.calLinkMessage = "";
        root.refreshWeather();
      }
      else weatherProcess.running = false;
    }
    function onWorkspaceActiveChanged() {
      if (!popupActivity.workspaceActive) workspaceThumbnailRefreshTimer.stop();
    }
  }

  function refreshMetrics(details) {
    if (root.metricsBin !== "" && !metricsProcess.running) {
      metricsProcess.command = details ? ["sh", root.metricsBin, "--details"] : ["sh", root.metricsBin];
      metricsProcess.exec(metricsProcess.command);
    }
  }

  function refreshProcesses() {
    processService.refresh(root.processSort);
  }

  function selectProcessSort(sort) {
    if (root.processSort === sort && root.processes.ready) {
      return;
    }

    root.processSort = sort;
    root.refreshProcesses();
  }

  function workspaceContainsWindow(workspace, client) {
    if (!workspace || !client) {
      return false;
    }

    if (client.workspace_id !== undefined && client.workspace_id === workspace.id) {
      return true;
    }
    if (client.workspace_idx !== undefined && client.workspace_idx === workspace.idx) {
      return true;
    }
    if (client.workspace !== undefined && (client.workspace === workspace.id || client.workspace === workspace.idx || client.workspace === workspace.name)) {
      return true;
    }

    return false;
  }

  function workspaceUrgent(workspace) {
    if (!workspace) {
      return false;
    }

    if (workspace.is_urgent || workspace.urgent || workspace.has_urgent) {
      return true;
    }

    return root.windows.some(client => (client.is_urgent || client.urgent) && root.workspaceContainsWindow(workspace, client));
  }

  function workspaceOccupied(workspace) {
    return root.windows.some(client => root.workspaceContainsWindow(workspace, client));
  }

  function workspaceWindows(workspace) {
    if (!workspace) {
      return [];
    }

    return root.windows.filter(client => root.workspaceContainsWindow(workspace, client));
  }

  function workspacePreviewTitle(workspace) {
    if (!workspace) {
      return "";
    }

    const name = workspace.name ? " " + workspace.name : "";
    return "Workspace " + workspace.idx + name;
  }

  function workspacePreviewSubtitle(workspace) {
    const clients = root.workspaceWindows(workspace);
    if (clients.length === 0) {
      return "No windows";
    }

    return clients.length + (clients.length === 1 ? " window" : " windows");
  }

  function workspacePreviewWindows(workspace) {
    const clients = root.workspaceWindows(workspace);
    if (clients.length === 0) {
      return "Empty workspace";
    }

    return clients.slice(0, 6).map(client => {
      const app = client.app_id || client.appId || client.app || "app";
      const title = client.title || client.name || "";
      return "• " + app + (title === "" ? "" : "  " + title);
    }).join("\n");
  }

  function trailingEmptyWorkspace(workspace, index, workspaces) {
    return index === workspaces.length - 1 && !workspace.is_active && !root.workspaceUrgent(workspace) && !root.workspaceOccupied(workspace);
  }

  function workspaceGlyph(workspace) {
    if (root.numberedTags) {
      return String(workspace.idx);
    }

    if (root.workspaceUrgent(workspace) || workspace.is_active) {
      return "●";
    }

    return root.workspaceOccupied(workspace) ? "○" : "·";
  }

  function workspaceColor(workspace) {
    if (root.workspaceUrgent(workspace)) {
      return root.urgent;
    }

    return root.workspaceOccupied(workspace) || workspace.is_active ? root.workspaceText : root.barMutedText;
  }

  function currentKeyboardName() {
    if (!keyboardLayouts || !Array.isArray(keyboardLayouts.names)) {
      return "";
    }

    const index = parseInt(keyboardLayouts.current_idx);
    if (isNaN(index) || index < 0 || index >= keyboardLayouts.names.length) {
      return "";
    }

    return keyboardLayouts.names[index] || "";
  }

  function currentKeyboardShortName() {
    const name = root.currentKeyboardName();
    const knownLayouts = {
      "English (US)": "US",
      "German": "DE",
      "French": "FR",
      "Korean": "KO",
      "Chinese": "CN"
    };

    if (knownLayouts[name] !== undefined) {
      return knownLayouts[name];
    }

    const match = name.match(/\(([A-Za-z0-9]+)\)/);
    if (match) {
      return match[1].slice(0, 3).toUpperCase();
    }

    return name === "" ? "--" : name.slice(0, 3).toUpperCase();
  }

  function switchKeyboardLayout(direction) {
    Quickshell.execDetached(["sh", root.niriMsgBin, "action", "switch-layout", direction]);
  }

  function calendarMonthTitle() {
    const now = root.currentDateTime;
    return Qt.formatDate(new Date(now.getFullYear(), now.getMonth() + root.calMonthOffset, 1), "MMMM yyyy");
  }

  function calendarCells() {
    const now = root.currentDateTime;
    const first = new Date(now.getFullYear(), now.getMonth() + root.calMonthOffset, 1);
    const year = first.getFullYear();
    const month = first.getMonth();
    const startOffset = (first.getDay() + 6) % 7;
    const start = new Date(year, month, 1 - startOffset);
    const cells = [];

    for (let index = 0; index < 42; index++) {
      const date = new Date(start.getFullYear(), start.getMonth(), start.getDate() + index);
      cells.push({
        day: date.getDate(),
        inMonth: date.getMonth() === month,
        today: root.dateKey(date) === root.dateKey(now),
        key: root.dateKey(date),
        weekend: index % 7 >= 5
      });
    }

    return cells;
  }

  function cpuPercent() {
    return Math.round(metrics.cpu);
  }

  function cpuCoreItems() {
    return metrics.cpuCores && Array.isArray(metrics.cpuCores) ? metrics.cpuCores : [];
  }

  function memoryPressurePercent() {
    return Math.round(metrics.memoryTotal > 0
      ? (metrics.memoryTotal - metrics.memoryAvailable) * 100 / metrics.memoryTotal
      : 0);
  }

  function memoryAvailableDetail() {
    return "Available " + root.formatGiB(root.metrics.memoryAvailable) + " / " + root.formatGiB(root.metrics.memoryTotal);
  }

  function temperatureValue() {
    return metrics.temperature >= 0 ? Math.round(metrics.temperature) : null;
  }

  function cpuTemperaturePercent() {
    const temp = root.temperatureValue();
    if (temp === null) {
      return 0;
    }

    return Math.max(0, Math.min(100, Math.round(temp * 100 / SystemStatus.thresholds.temperature.critical)));
  }

  function temperatureDetail() {
    const limits = SystemStatus.thresholds.temperature;
    return root.temperatureValue() !== null
      ? "CPU package  " + limits.warning + "°C warning  " + limits.critical + "°C critical"
      : "Sensor unavailable";
  }

  function systemInfoSeverity() {
    return root.systemMetric.severity;
  }

  function systemInfoStatus() {
    return ["Nominal", "Warning", "Critical"][root.systemInfoSeverity()];
  }

  function statusColor(severity, normalColor) {
    return severity >= 2 ? root.urgent : severity === 1 ? root.warning : normalColor;
  }

  function zfsUnhealthy() {
    if (!metrics.zfsPools || !Array.isArray(metrics.zfsPools)) {
      return false;
    }

    return metrics.zfsPools.some(pool => SystemStatus.healthSeverity(pool.health) >= 2);
  }

  function diskPressure() {
    const pressure = parseFloat(metrics.diskPressure);
    return isNaN(pressure) ? 0 : Math.round(pressure);
  }

  function diskPressureText() {
    let label = metrics.diskPressureLabel || "--";
    if (metrics.disks && Array.isArray(metrics.disks) && metrics.disks.length > 0) {
      const pressure = root.diskPressure();
      const disk = metrics.disks.find(candidate => Math.round(parseFloat(candidate.percent) || 0) === pressure);
      if (disk) {
        label = root.shortenMountpoint(disk.mountpoint);
      }
    }

    return label + " " + root.diskPressure() + "%";
  }

  function shortenMountpoint(mountpoint) {
    if (!mountpoint || mountpoint === "legacy") {
      return "--";
    }

    return mountpoint.replace(/^\/home\/[^/]+/, "~");
  }

  function formatGiB(valueMiB) {
    const value = parseFloat(valueMiB);
    if (isNaN(value)) {
      return "--";
    }

    const gib = value / 1024;
    if (gib >= 1024) {
      return (gib / 1024).toFixed(gib >= 10240 ? 0 : 1) + "T";
    }

    return gib.toFixed(gib >= 10 ? 0 : 1) + "G";
  }

  function diskDetailsText() {
    if (!metrics.disks || !Array.isArray(metrics.disks) || metrics.disks.length === 0) {
      return "Volumes unavailable";
    }

    const disks = metrics.disks.slice().sort((left, right) => root.shortenMountpoint(left.mountpoint).localeCompare(root.shortenMountpoint(right.mountpoint)));

    return disks.map(disk => {
      const label = root.shortenMountpoint(disk.mountpoint).padEnd(12, " ");
      const percent = Math.round(parseFloat(disk.percent) || 0);
      const used = root.formatGiB(disk.usedMiB).padStart(6, " ");
      const size = root.formatGiB(disk.sizeMiB).padEnd(6, " ");
      const available = root.formatGiB(disk.availableMiB).padStart(6, " ");
      const limit = disk.refquotaMiB > 0 ? " rq " + root.formatGiB(disk.refquotaMiB) : disk.quotaMiB > 0 ? " q " + root.formatGiB(disk.quotaMiB) : "";
      const reserve = disk.refreservationMiB > 0 ? " rr " + root.formatGiB(disk.refreservationMiB) : disk.reservationMiB > 0 ? " r " + root.formatGiB(disk.reservationMiB) : "";
      const snaps = disk.snapshotUsedMiB > 0 ? " snap " + root.formatGiB(disk.snapshotUsedMiB) : "";
      return label + " " + String(percent).padStart(3, " ") + "%  " + used + "/" + size + "  " + available + " free" + limit + reserve + snaps;
    }).join("\n");
  }

  function diskItems() {
    if (!metrics.disks || !Array.isArray(metrics.disks)) {
      return [];
    }

    return metrics.disks.slice().sort((left, right) => {
      const leftPercent = parseFloat(left.percent) || 0;
      const rightPercent = parseFloat(right.percent) || 0;
      if (leftPercent !== rightPercent) {
        return rightPercent - leftPercent;
      }

      return root.shortenMountpoint(left.mountpoint).localeCompare(root.shortenMountpoint(right.mountpoint));
    });
  }

  function diskIoItems() {
    if (!metrics.diskIo || !Array.isArray(metrics.diskIo)) {
      return [];
    }

    return metrics.diskIo.slice().sort((left, right) => {
      const leftBusy = parseFloat(left.busyPercent) || 0;
      const rightBusy = parseFloat(right.busyPercent) || 0;
      if (leftBusy !== rightBusy) {
        return rightBusy - leftBusy;
      }

      const leftRate = (parseFloat(left.readMiBps) || 0) + (parseFloat(left.writeMiBps) || 0);
      const rightRate = (parseFloat(right.readMiBps) || 0) + (parseFloat(right.writeMiBps) || 0);
      if (leftRate !== rightRate) {
        return rightRate - leftRate;
      }

      return String(left.name || "").localeCompare(String(right.name || ""));
    });
  }

  function formatMiBps(value) {
    const mibps = parseFloat(value);
    if (isNaN(mibps) || mibps < 0) {
      return "--";
    }

    if (mibps >= 1024) {
      const gibps = mibps / 1024;
      return gibps.toFixed(gibps >= 10 ? 1 : 2) + " GiB/s";
    }

    if (mibps >= 10) {
      return mibps.toFixed(1) + " MiB/s";
    }

    return mibps.toFixed(2) + " MiB/s";
  }

  function diskIoReadTotal() {
    return root.diskIoItems().reduce((sum, disk) => sum + (parseFloat(disk.readMiBps) || 0), 0);
  }

  function diskIoWriteTotal() {
    return root.diskIoItems().reduce((sum, disk) => sum + (parseFloat(disk.writeMiBps) || 0), 0);
  }

  function diskIoBusyPercent() {
    const disks = root.diskIoItems();
    if (disks.length === 0) {
      return 0;
    }

    return Math.round(Math.max(...disks.map(disk => parseFloat(disk.busyPercent) || 0)));
  }

  function diskIoText() {
    const disks = root.diskIoItems();
    if (disks.length === 0) {
      return "I/O unavailable";
    }

    return "R " + root.formatMiBps(root.diskIoReadTotal()) + "  W " + root.formatMiBps(root.diskIoWriteTotal());
  }

  function diskIoDetailText(disk) {
    if (!disk) {
      return "";
    }

    const model = String(disk.model || "").trim();
    const size = parseFloat(disk.sizeMiB);
    const parts = [
      "R " + root.formatMiBps(disk.readMiBps),
      "W " + root.formatMiBps(disk.writeMiBps)
    ];

    if (model !== "") {
      parts.push(model);
    }

    if (!isNaN(size) && size > 0) {
      parts.push(root.formatGiB(size));
    }

    return parts.join("  ");
  }

  function zfsPoolItems() {
    return metrics.zfsPools && Array.isArray(metrics.zfsPools) ? metrics.zfsPools : [];
  }

  function zfsScanItems() {
    return metrics.zfsScans && Array.isArray(metrics.zfsScans) ? metrics.zfsScans : [];
  }

  function gpuItems() {
    return metrics.gpus && Array.isArray(metrics.gpus) ? metrics.gpus : [];
  }

  function topGpu() {
    const gpus = root.gpuItems();
    if (gpus.length === 0) {
      return null;
    }

    return gpus.slice().sort((left, right) => root.gpuPercent(right) - root.gpuPercent(left))[0];
  }

  function gpuPercent(gpu) {
    if (!gpu) {
      return 0;
    }

    const percent = parseFloat(gpu.utilizationPercent);
    return isNaN(percent) || percent < 0 ? 0 : Math.round(percent);
  }

  function gpuMemoryPercent(gpu) {
    if (!gpu) {
      return 0;
    }

    const explicit = parseFloat(gpu.memoryUtilizationPercent);
    if (!isNaN(explicit) && explicit >= 0) {
      return Math.round(explicit);
    }

    const used = parseFloat(gpu.memoryUsedMiB);
    const total = parseFloat(gpu.memoryTotalMiB);
    return !isNaN(used) && !isNaN(total) && total > 0 ? Math.round(used * 100 / total) : 0;
  }

  function gpuTemperatureValue(gpu) {
    if (!gpu) {
      return null;
    }

    const temp = parseFloat(gpu.temperatureC);
    return isNaN(temp) || temp < 0 ? null : Math.round(temp);
  }

  function gpuPowerText(gpu) {
    if (!gpu) {
      return "";
    }

    const power = parseFloat(gpu.powerWatts);
    const limit = parseFloat(gpu.powerLimitWatts);
    if (!isNaN(power) && power >= 0 && !isNaN(limit) && limit > 0) {
      return Math.round(power) + "W / " + Math.round(limit) + "W";
    }

    if (!isNaN(power) && power >= 0) {
      return Math.round(power) + "W";
    }

    return "Power unavailable";
  }

  function gpuMemoryText(gpu) {
    if (!gpu) {
      return "VRAM unavailable";
    }

    const used = parseFloat(gpu.memoryUsedMiB);
    const total = parseFloat(gpu.memoryTotalMiB);
    if (!isNaN(used) && used >= 0 && !isNaN(total) && total > 0) {
      return root.formatGiB(used) + " / " + root.formatGiB(total) + " VRAM";
    }

    return "VRAM unavailable";
  }

  function gpuDetailText(gpu) {
    if (!gpu) {
      return "GPU unavailable";
    }

    const parts = [root.gpuMemoryText(gpu)];
    const temp = root.gpuTemperatureValue(gpu);
    if (temp !== null) {
      parts.push(temp + "°C");
    }

    const power = root.gpuPowerText(gpu);
    if (power !== "Power unavailable") {
      parts.push(power);
    }

    return parts.join("  ");
  }

  function topDisk() {
    const disks = root.diskItems();
    return disks.length > 0 ? disks[0] : null;
  }

  function diskLimitText(disk) {
    if (!disk) {
      return "";
    }

    const parts = [];
    if (disk.refquotaMiB > 0) {
      parts.push("refquota " + root.formatGiB(disk.refquotaMiB));
    } else if (disk.quotaMiB > 0) {
      parts.push("quota " + root.formatGiB(disk.quotaMiB));
    }

    if (disk.refreservationMiB > 0) {
      parts.push("refreservation " + root.formatGiB(disk.refreservationMiB));
    } else if (disk.reservationMiB > 0) {
      parts.push("reservation " + root.formatGiB(disk.reservationMiB));
    }

    if (disk.snapshotUsedMiB > 0) {
      parts.push("snapshots " + root.formatGiB(disk.snapshotUsedMiB));
    }

    return parts.join("  ");
  }

  function zfsPoolsText() {
    if (!metrics.zfsPools || !Array.isArray(metrics.zfsPools) || metrics.zfsPools.length === 0) {
      return "Pools unavailable";
    }

    return metrics.zfsPools.map(pool => {
      const name = String(pool.name || "--").padEnd(7, " ");
      const health = String(pool.health || "--").padEnd(8, " ");
      const capacity = String(Math.round(parseFloat(pool.capacityPercent) || 0)).padStart(3, " ") + "%";
      const used = root.formatGiB(pool.allocatedMiB).padStart(6, " ");
      const free = root.formatGiB(pool.freeMiB).padStart(6, " ");
      const frag = String(Math.round(parseFloat(pool.fragmentationPercent) || 0)).padStart(2, " ") + "% frag";
      return name + " " + health + " " + capacity + "  " + used + " used  " + free + " free  " + frag;
    }).join("\n");
  }

  function zfsHealthText() {
    const status = metrics.zfsStatus || "";
    return status === "ZFS unavailable" ? "Pool health unavailable" : status;
  }

  function zfsScansText() {
    if (!metrics.zfsScans || !Array.isArray(metrics.zfsScans) || metrics.zfsScans.length === 0) {
      return "No scrub data";
    }

    return metrics.zfsScans.map(scan => String(scan.pool || "--") + "  " + String(scan.summary || "")).join("\n");
  }

  function zfsSnapshotText() {
    const count = parseInt(metrics.zfsSnapshotCount);
    if (isNaN(count)) {
      return "Snapshots unavailable";
    }

    return count + (count === 1 ? " snapshot" : " snapshots");
  }

  function burnInSaverTabItems() {
    return [
      { key: "overview", label: "Overview", icon: "󰍛", width: 620, height: 650 }
    ];
  }

  function burnInSaverTab(index) {
    const tabs = root.burnInSaverTabItems();
    return tabs[index % tabs.length];
  }

  function burnInSaverRows(index) {
    const tab = root.burnInSaverTab(index).key;

    if (tab === "overview") {
      const temp = root.temperatureValue();
      const disk = root.topDisk();
      return [
        { label: "CPU", value: root.cpuPercent() + "%", detail: root.metrics.cpuModel || "model unavailable" },
        { label: "Memory", value: root.memoryPressurePercent() + "%", detail: root.memoryAvailableDetail() },
        { label: "Temp", value: temp !== null ? temp + "°C" : "--", detail: "CPU package" },
        { label: "Volume", value: disk ? Math.round(parseFloat(disk.percent) || 0) + "%" : "--", detail: disk ? root.shortenMountpoint(disk.mountpoint) + "  " + root.formatGiB(disk.availableMiB) + " free" : "unavailable" }
      ];
    }

    if (tab === "gpu") {
      const gpus = root.gpuItems();
      if (gpus.length === 0) {
        return [{ label: "GPU", value: "--", detail: "unavailable" }];
      }

      return gpus.slice(0, 3).map(gpu => ({
        label: String(gpu.name || gpu.vendor || "GPU"),
        value: root.gpuPercent(gpu) + "%",
        detail: root.gpuDetailText(gpu)
      }));
    }

    if (tab === "io") {
      const disks = root.diskIoItems();
      const rows = [{ label: "Total", value: root.diskIoBusyPercent() + "%", detail: root.diskIoText() }];
      disks.slice(0, 3).forEach(disk => rows.push({
        label: String(disk.name || "--"),
        value: Math.round(parseFloat(disk.busyPercent) || 0) + "%",
        detail: root.diskIoDetailText(disk)
      }));
      return rows;
    }

    if (tab === "zfs") {
      const rows = [{ label: "Health", value: root.zfsUnhealthy() ? "Attention" : "Nominal", detail: root.zfsHealthText() }];
      root.zfsPoolItems().slice(0, 3).forEach(pool => rows.push({
        label: String(pool.name || "--"),
        value: String(pool.health || "--"),
        detail: root.formatGiB(pool.allocatedMiB) + " used  " + root.formatGiB(pool.freeMiB) + " free  " + Math.round(parseFloat(pool.fragmentationPercent) || 0) + "% frag"
      }));
      return rows;
    }

    const disks = root.diskItems();
    if (disks.length === 0) {
      return [{ label: "Volumes", value: "--", detail: "unavailable" }];
    }

    return disks.slice(0, 4).map(disk => ({
      label: root.shortenMountpoint(disk.mountpoint),
      value: Math.round(parseFloat(disk.percent) || 0) + "%",
      detail: root.formatGiB(disk.usedMiB) + " used  " + root.formatGiB(disk.availableMiB) + " free"
    }));
  }

  function highestPressureMetric() {
    const temp = root.temperatureValue();
    const cpu = root.cpuPercent();
    const memUsed = root.memoryPressurePercent();

    const choices = [
      {
        kind: "cpu",
        icon: "",
        value: cpu + "%",
        reading: cpu
      },
      {
        kind: "memory",
        icon: "",
        value: memUsed + "%",
        reading: memUsed
      }
    ];

    if (temp !== null) {
      choices.push({
        kind: "temperature",
        icon: "",
        value: temp + "°C",
        reading: temp
      });
    }

    for (const gpu of root.gpuItems()) {
      choices.push({ kind: "gpu", icon: "󰢮", value: root.gpuPercent(gpu) + "%", reading: root.gpuPercent(gpu) });
      choices.push({ kind: "vram", icon: "󰢮", value: "VRAM " + root.gpuMemoryPercent(gpu) + "%", reading: root.gpuMemoryPercent(gpu) });
      const gpuTemp = root.gpuTemperatureValue(gpu);
      if (gpuTemp !== null) {
        choices.push({ kind: "temperature", icon: "󰢮", value: gpuTemp + "°C", reading: gpuTemp });
      }
    }

    for (const disk of root.diskIoItems()) {
      const busy = Math.round(parseFloat(disk.busyPercent) || 0);
      choices.push({ kind: "diskIo", icon: "󰓅", value: busy + "%", reading: busy });
    }

    for (const disk of root.diskItems()) {
      const used = Math.round(parseFloat(disk.percent) || 0);
      choices.push({ kind: "volume", icon: "󰋊", value: used + "%", reading: used });
    }

    for (const pool of root.zfsPoolItems()) {
      const used = Math.round(parseFloat(pool.capacityPercent) || 0);
      choices.push({ kind: "pool", icon: "󰋊", value: used + "%", reading: used });
      choices.push({ kind: "health", icon: "󰋊", value: pool.health || "--", reading: pool.health });
    }

    return SystemStatus.selectMetric(choices);
  }

  function mediaTitle() {
    return Format.mediaTitle(media);
  }

  function mediaShortText() {
    return Format.shorten(root.mediaTitle(), 28);
  }

  function mediaIcon() {
    return media.status === "Playing" ? "" : "";
  }

  function notificationIcon() {
    if (root.notificationsDnd) {
      return "󰂛";
    }

    return root.notificationCount() > 0 ? "󰂚" : "󰂜";
  }

  function notificationText() {
    if (root.notificationsDnd) {
      return "DND";
    }

    const count = root.notificationCount();
    return count > 0 ? String(count) : "0";
  }

  function notificationList() {
    return notificationServer.trackedNotifications.values || [];
  }

  function notificationVisibleList() {
    if (notificationDismissQueue.busy) return [];
    return root.notificationList().filter(notification => root.notificationVisible(notification));
  }

  function notificationCount() {
    // Filtered notifications are discarded before tracking, not hidden in history.
    return notificationDismissQueue.busy ? 0 : root.notificationList().length;
  }

  function latestNotification() {
    const notifications = root.notificationList();
    return notifications.length > 0 ? notifications[notifications.length - 1] : null;
  }

  function latestNotificationText() {
    const notification = root.latestNotification();
    if (!notification) {
      return "No notifications";
    }

    const summary = notification.summary || "";
    const body = notification.body || "";
    return body === "" ? summary : summary + "\n" + body;
  }

  function isScreenshotNotification(notification) {
    if (!notification) {
      return false;
    }

    const appName = (notification.appName || "").toLowerCase();
    const summary = (notification.summary || "").toLowerCase();
    const body = (notification.body || "").toLowerCase();
    return appName.indexOf("niri") >= 0
      && (summary.indexOf("screenshot") >= 0 || body.indexOf("screenshot") >= 0);
  }

  function notificationFiltered(notification) {
    return root.isScreenshotNotification(notification);
  }

  function notificationVisible(notification) {
    return !root.notificationFiltered(notification);
  }

  function showNotificationToast(notification) {
    const expiresAt = Date.now() + root.notificationToastTimeoutMs;
    const remaining = root.notificationToasts.filter(entry => entry.notification && entry.notification.id !== notification.id);
    root.notificationToastNowMs = Date.now();
    root.notificationToasts = [{
      "notification": notification,
      "expiresAt": expiresAt
    }].concat(remaining).slice(0, 4);
  }

  function removeNotificationToast(id) {
    if (root.notificationToasts.length === 0) return;
    const remaining = root.notificationToasts.filter(entry => entry.notification && entry.notification.id !== id);
    if (remaining.length !== root.notificationToasts.length) root.notificationToasts = remaining;
  }

  function notificationToastsForOutput(outputName) {
    if (outputName !== root.focusedOutputName) {
      return [];
    }

    return root.notificationToasts.slice(0, 4);
  }

  function pruneNotificationToasts() {
    const now = Date.now();
    const remaining = root.notificationToasts.filter(entry => entry.notification && entry.notification.tracked && entry.expiresAt > now);
    root.notificationToastNowMs = now;
    if (remaining.length !== root.notificationToasts.length) {
      root.notificationToasts = remaining;
    }
  }

  function dismissAllNotifications() {
    notificationDismissQueue.dismiss(root.notificationList());
  }

  function dismissVisibleNotifications() {
    notificationDismissQueue.dismiss(root.notificationVisibleList());
  }

  onNotificationsDndChanged: if (notificationsDnd) notificationToasts = []

  function weatherText() {
    if (!weather.ready || weather.tempC === null || weather.tempC === undefined) {
      return "Weather unavailable";
    }

    return Math.round(weather.tempC) + "°C  " + (weather.description || "").trim();
  }

  function weatherDetailsText() {
    if (!weather.ready) {
      return "";
    }

    const details = [];
    if (weather.feelsLikeC !== null && weather.feelsLikeC !== undefined) {
      details.push("Feels " + Math.round(weather.feelsLikeC) + "°C");
    }
    if (weather.humidity !== null && weather.humidity !== undefined) {
      details.push("Humidity " + Math.round(weather.humidity) + "%");
    }
    if (weather.windMetersPerSecond !== null && weather.windMetersPerSecond !== undefined) {
      details.push("Wind " + weather.windMetersPerSecond.toFixed(1) + " m/s");
    }

    return details.join("  ");
  }

  function weatherPointText(point) {
    if (!point) {
      return "";
    }

    const temp = point.tempC !== null && point.tempC !== undefined ? Math.round(point.tempC) + "°" : "--";
    const rain = point.rainChance !== null && point.rainChance !== undefined ? " " + Math.round(point.rainChance) + "% rain" : "";
    return point.label + " " + temp + rain;
  }

  function weatherIconText(description) {
    const text = (description || "").toLowerCase();
    if (text.indexOf("thunder") >= 0) return "󰖓";
    if (text.indexOf("snow") >= 0 || text.indexOf("sleet") >= 0) return "󰼶";
    if (text.indexOf("rain") >= 0 || text.indexOf("drizzle") >= 0 || text.indexOf("shower") >= 0) return "󰖗";
    if (text.indexOf("fog") >= 0 || text.indexOf("mist") >= 0) return "󰖑";
    if (text.indexOf("cloud") >= 0 || text.indexOf("overcast") >= 0) return "󰖐";
    if (text.indexOf("clear") >= 0) return "󰖔";
    return "󰖙";
  }

  function weatherTemperatureText(value, unit) {
    return value !== null && value !== undefined ? Math.round(value) + unit : "--";
  }

  function weatherRainText(value) {
    return value !== null && value !== undefined ? Math.round(value) + "%" : "--";
  }

  function weatherTodayText() {
    if (!weather.ready || !weather.today || !Array.isArray(weather.today) || weather.today.length === 0) {
      return "";
    }

    return weather.today.map(point => root.weatherPointText(point)).filter(text => text !== "").join("  |  ");
  }

  function weatherDayLabel(dateText, index) {
    if (index === 0) {
      return "Today";
    }
    if (index === 1) {
      return "Tomorrow";
    }

    const date = new Date(dateText + "T12:00:00");
    if (isNaN(date.getTime())) {
      return dateText || "--";
    }

    return Qt.formatDate(date, "ddd");
  }

  function weatherDaysText() {
    if (!weather.ready || !weather.days || !Array.isArray(weather.days) || weather.days.length === 0) {
      return "";
    }

    return weather.days.map((day, index) => {
      const label = root.weatherDayLabel(day.date, index).padEnd(8, " ");
      const low = day.minC !== null && day.minC !== undefined ? Math.round(day.minC) : "--";
      const high = day.maxC !== null && day.maxC !== undefined ? Math.round(day.maxC) : "--";
      const rain = day.rainChance !== null && day.rainChance !== undefined ? "  " + Math.round(day.rainChance) + "% rain" : "";
      const description = day.description ? "  " + day.description : "";
      return label + " " + low + "°/" + high + "°" + rain + description;
    }).join("\n");
  }

  function volumeIcon() {
    const level = volumeLevel();
    if (level < 0 || volume.muted) {
      return "";
    }

    if (level < 0.34) {
      return "";
    }
    if (level < 0.67) {
      return "";
    }
    return "";
  }

  function volumeLevel() {
    if (!volume.ready || volume.volume === undefined || volume.volume === null) {
      return -1;
    }

    return Format.clamp(volume.volume, 0, 1);
  }

  function volumeText() {
    const level = volumeLevel();
    if (level < 0) {
      return "--";
    }
    return Math.round(level * 100) + "%";
  }

  function microphoneIcon() {
    if (!microphone.ready || microphone.muted) {
      return "";
    }

    return "";
  }

  function microphoneLevel() {
    if (!microphone.ready || microphone.volume === undefined || microphone.volume === null) {
      return -1;
    }

    return Format.clamp(microphone.volume, 0, 1);
  }

  function microphoneText() {
    const level = microphoneLevel();
    if (level < 0) {
      return "--";
    }
    return Math.round(level * 100) + "%";
  }

  function previewVolume(delta) {
    const level = volumeLevel();
    if (level < 0) {
      return -1;
    }

    const nextLevel = Format.clamp(level + delta, 0, 1);
    audioService.setVolume({ "node": audioService.defaultSink }, nextLevel);

    return nextLevel;
  }

  function mixerItems(kind) {
    const items = kind === "stream" ? audioService.playbackStreams : audioService.sinks;
    return Array.isArray(items) ? items : [];
  }

  function microphoneItems(kind) {
    const items = kind === "stream" ? audioService.recordingStreams : audioService.sources;
    return Array.isArray(items) ? items : [];
  }

  function mixerItemLevel(item) {
    if (!item || !item.node || !item.node.audio || item.node.audio.volume === undefined || item.node.audio.volume === null) {
      return 0;
    }

    return Format.clamp(item.node.audio.volume, 0, audioService.volumeLimit(item));
  }

  function mixerItemPercent(item) {
    return Math.round(root.mixerItemLevel(item) * 100) + "%";
  }

  function mixerItemName(item) {
    if (!item) {
      return "";
    }

    return item.name || ("Audio " + item.id);
  }

  function microphoneItemLevel(item) {
    if (!item || !item.node || !item.node.audio || item.node.audio.volume === undefined || item.node.audio.volume === null) {
      return 0;
    }

    return Format.clamp(item.node.audio.volume, 0, audioService.volumeLimit(item));
  }

  function microphoneItemPercent(item) {
    return Math.round(root.microphoneItemLevel(item) * 100) + "%";
  }

  function microphoneItemName(item) {
    if (!item) {
      return "";
    }

    return item.name || ("Input " + item.id);
  }

  function audioItemMuted(item) {
    return Boolean(item && item.node && item.node.audio && item.node.audio.muted);
  }

  function microphoneMuteIcon(item) {
    return root.audioItemMuted(item) ? "" : "";
  }

  function mixerMuteIcon(item) {
    return root.audioItemMuted(item) ? "" : "";
  }

  function setMixerVolume(item, level) {
    if (!item || !item.node) {
      return;
    }

    const nextLevel = Format.clamp(level, 0, audioService.volumeLimit(item));
    root.pendingMixerVolume = {
      "item": item,
      "volume": nextLevel
    };
    mixerVolumeCommitTimer.restart();
  }

  function commitPendingMixerVolume() {
    if (!root.pendingMixerVolume || !root.pendingMixerVolume.item) {
      return;
    }

    audioService.setVolume(root.pendingMixerVolume.item, root.pendingMixerVolume.volume);
  }

  function finishMixerDrag() {
    root.mixerDragging = false;
    mixerVolumeCommitTimer.stop();
    root.commitPendingMixerVolume();
    root.pendingMixerVolume = null;
  }

  function toggleMixerMute(item) {
    audioService.toggleMute(item);
  }

  function setDefaultSink(item) {
    audioService.setDefaultSink(item);
  }

  function setMicrophoneVolume(item, level) {
    if (!item || !item.node) {
      return;
    }

    const nextLevel = Format.clamp(level, 0, audioService.volumeLimit(item));
    root.pendingMicrophoneVolume = {
      "item": item,
      "volume": nextLevel
    };
    microphoneVolumeCommitTimer.restart();
  }

  function commitPendingMicrophoneVolume() {
    if (!root.pendingMicrophoneVolume || !root.pendingMicrophoneVolume.item) {
      return;
    }

    audioService.setVolume(root.pendingMicrophoneVolume.item, root.pendingMicrophoneVolume.volume);
  }

  function finishMicrophoneDrag() {
    root.microphoneDragging = false;
    microphoneVolumeCommitTimer.stop();
    root.commitPendingMicrophoneVolume();
    root.pendingMicrophoneVolume = null;
  }

  function toggleMicrophoneMute(item) {
    audioService.toggleMute(item);
  }

  function setDefaultSource(item) {
    audioService.setDefaultSource(item);
  }

  function runPowerAction(action) {
    if (action === "lock") {
      sessionLock.engage();
    } else if (action === "suspend") {
      if (!keepAwake.enabled) powerService.run(action);
      return false;
    } else if (action === "logout") {
      Quickshell.execDetached(["sh", root.niriMsgBin, "action", "quit", "--skip-confirmation"]);
    } else if (action === "reboot" || action === "shutdown") {
      powerService.run(action);
      return false;
    }
    return true;
  }

  function batteryIcon() {
    if (!root.hasBattery()) {
      return "󰂑";
    }

    const percentage = batteryPercent();
    if (battery.state === UPowerDeviceState.Charging || battery.state === UPowerDeviceState.PendingCharge) {
      if (percentage >= 95) return "󰂅";
      if (percentage >= 75) return "󰂋";
      if (percentage >= 50) return "󰢝";
      if (percentage >= 25) return "󰂇";
      return "󰢜";
    }
    if (battery.state === UPowerDeviceState.FullyCharged) return "󰁹";
    if (percentage <= 10) return "󰂎";
    if (percentage <= 20) return "󰁺";
    if (percentage <= 40) return "󰁼";
    if (percentage <= 60) return "󰁾";
    if (percentage <= 80) return "󰂀";
    return "󰁹";
  }

  function batteryPercent() {
    if (!root.hasBattery() || battery.percentage === undefined || battery.percentage === null) {
      return -1;
    }

    const percentage = parseFloat(battery.percentage);
    if (isNaN(percentage)) {
      return -1;
    }

    return percentage <= 1 ? percentage * 100 : percentage;
  }

  function batteryText() {
    const percentage = batteryPercent();
    return percentage < 0 ? "--" : Math.round(percentage) + "%";
  }

  function batteryColor() {
    if (!root.hasBattery()) return root.barMutedText;
    if (battery.state === UPowerDeviceState.Charging || battery.state === UPowerDeviceState.PendingCharge) return root.barHover;
    if (battery.state === UPowerDeviceState.FullyCharged) return root.barHover;
    if (batteryPercent() <= 15) return root.urgent;
    return root.barHover;
  }

  function hasBattery() {
    return battery && battery.ready && battery.powerSupply && battery.isPresent;
  }

  function trayOverrideGlyph(item) {
    if (!item) {
      return "";
    }

    const id = (item.id || "").toLowerCase();
    const title = (item.title || "").toLowerCase();
    const icon = (item.icon || "").toLowerCase();

    if (id === "blueman" || title.indexOf("bluetooth") >= 0 || icon.indexOf("blueman") >= 0 || icon.indexOf("bluetooth") >= 0) {
      return "󰂯";
    }

    if (id === "nm-applet" || title === "network" || icon.indexOf("nm-") >= 0 || icon.indexOf("network") >= 0) {
      return icon.indexOf("wired") >= 0 || icon.indexOf("ethernet") >= 0 ? "󰈀" : "󰤨";
    }

    return "";
  }

  readonly property color barBackground: "#242528"
  readonly property color barHighlight: "#3a3b3f"
  readonly property color barShadow: "#08090a"
  readonly property color barText: "#f4f4f2"
  readonly property color barMutedText: "#aeb0b3"
  readonly property color barHover: "#333438"
  readonly property color popupBackground: "#242528"
  readonly property color popupText: "#f4f4f2"
  readonly property color workspaceText: "#f4f4f2"
  readonly property color urgent: "#d21f1b"
  readonly property color warning: "#d9ad52"

  component BrutalBlock: Rectangle {
    id: block

    default property alias content: content.data
    property color fill: "transparent"
    property color ink: "transparent"
    property color hoverFill: root.barHover
    property bool hoverable: true
    property int padX: 8
    property int padY: 4

    color: hoverable && blockHover.hovered ? hoverFill : fill
    border.color: ink
    border.width: 0
    radius: 0
    implicitWidth: Math.max(22, content.implicitWidth + padX * 2)
    implicitHeight: Math.max(24, content.implicitHeight + padY * 2)

    RowLayout {
      id: content
      anchors.fill: parent
      anchors.leftMargin: parent.padX
      anchors.rightMargin: parent.padX
      anchors.topMargin: parent.padY
      anchors.bottomMargin: parent.padY
      spacing: 6
    }

    HoverHandler {
      id: blockHover
    }
  }

  component BrutalText: Text {
    color: root.barText
    // other fonts claim the icon code points too and draw them blank
    font.family: /[\ue000-\uf8ff\udb80-\udbff]/.test(text) ? "JetBrainsMono Nerd Font" : "Inter"
    font.pixelSize: 12
    font.weight: Font.Medium
    font.capitalization: Font.MixedCase
    verticalAlignment: Text.AlignVCenter
  }

  component BarIconValue: RowLayout {
    id: iconValue

    required property string icon
    required property string value
    property color foreground: root.barText

    spacing: 4

    BrutalText {
      text: iconValue.icon
      color: iconValue.foreground
      font.pixelSize: 13
      Layout.alignment: Qt.AlignVCenter
    }

    BrutalText {
      text: iconValue.value
      color: iconValue.foreground
      Layout.alignment: Qt.AlignVCenter
    }
  }

  component SystemTabButton: Rectangle {
    id: systemTabButton

    required property string label
    required property string tab
    readonly property bool active: root.systemInfoTab === tab
    readonly property bool hovered: tabHover.containsMouse

    signal pressed()

    color: active ? root.popupText : hovered ? root.barHover : "transparent"
    border.color: root.barHighlight
    border.width: 1
    radius: 0
    implicitWidth: tabLabel.implicitWidth + 18
    implicitHeight: 24

    BrutalText {
      id: tabLabel

      anchors.centerIn: parent
      text: systemTabButton.label
      color: systemTabButton.active ? root.popupBackground : root.popupText
      font.pixelSize: 11
      font.weight: Font.DemiBold
    }

    MouseArea {
      id: tabHover

      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: {
        root.systemInfoTab = systemTabButton.tab;
        systemTabButton.pressed();
      }
    }
  }

  component SystemUsageBar: Rectangle {
    id: systemUsageBar

    property real value: 0
    property color accent: root.popupText

    Layout.fillWidth: true
    implicitHeight: 5
    color: root.barHighlight
    radius: 0

    Rectangle {
      width: parent.width * Math.max(0, Math.min(1, systemUsageBar.value / 100))
      height: parent.height
      color: systemUsageBar.accent
      radius: 0
    }
  }

  component SystemMetricTile: Rectangle {
    id: systemMetricTile

    required property string icon
    required property string label
    required property string value
    property real percent: 0
    property string detail: ""
    property int severity: 0
    readonly property color accent: root.statusColor(severity, root.popupText)

    color: "#1d1e21"
    border.color: severity > 0 ? accent : root.barHighlight
    border.width: 1
    radius: 0
    Layout.fillWidth: true
    Layout.preferredWidth: 210
    implicitHeight: tileContent.implicitHeight + 18

    ColumnLayout {
      id: tileContent

      anchors.fill: parent
      anchors.margins: 9
      spacing: 6

      RowLayout {
        Layout.fillWidth: true
        spacing: 7

        BrutalText {
          text: systemMetricTile.icon
          color: systemMetricTile.accent
          font.pixelSize: 14
        }

        BrutalText {
          text: systemMetricTile.label
          color: root.barMutedText
          font.pixelSize: 11
          font.weight: Font.DemiBold
          Layout.fillWidth: true
        }

        BrutalText {
          text: systemMetricTile.value
          color: systemMetricTile.accent
          font.pixelSize: 13
          font.weight: Font.DemiBold
        }
      }

      SystemUsageBar {
        value: systemMetricTile.percent
        accent: systemMetricTile.accent
      }

      BrutalText {
        text: systemMetricTile.detail
        visible: text !== ""
        color: root.barMutedText
        font.pixelSize: 11
        elide: Text.ElideRight
        Layout.fillWidth: true
      }
    }
  }

  component SystemDetailRow: Rectangle {
    id: systemDetailRow

    required property string title
    required property string value
    property string detail: ""
    property real percent: -1
    property int severity: 0

    color: "transparent"
    border.color: root.barHighlight
    border.width: 1
    radius: 0
    Layout.fillWidth: true
    Layout.preferredWidth: 436
    implicitHeight: rowContent.implicitHeight + 16

    ColumnLayout {
      id: rowContent

      anchors.fill: parent
      anchors.margins: 8
      spacing: 5

      RowLayout {
        Layout.fillWidth: true

        BrutalText {
          text: systemDetailRow.title
          color: root.popupText
          elide: Text.ElideRight
          Layout.fillWidth: true
        }

        BrutalText {
          text: systemDetailRow.value
          color: root.statusColor(systemDetailRow.severity, root.barMutedText)
          font.weight: Font.DemiBold
        }
      }

      SystemUsageBar {
        visible: systemDetailRow.percent >= 0
        value: systemDetailRow.percent
        accent: root.statusColor(systemDetailRow.severity, root.popupText)
      }

      BrutalText {
        text: systemDetailRow.detail
        visible: text !== ""
        color: root.barMutedText
        font.pixelSize: 11
        elide: Text.ElideRight
        Layout.fillWidth: true
      }
    }
  }

  component SystemCoreRow: Rectangle {
    id: systemCoreRow

    required property var core
    readonly property real percent: Math.round(parseFloat(core.percent) || 0)
    readonly property int severity: SystemStatus.severity("cpu", percent)

    color: "transparent"
    border.color: root.barHighlight
    border.width: 1
    radius: 0
    Layout.fillWidth: true
    Layout.preferredWidth: 210
    implicitHeight: 24

    RowLayout {
      anchors.fill: parent
      anchors.leftMargin: 7
      anchors.rightMargin: 7
      spacing: 7

      BrutalText {
        text: "CPU " + core.index
        color: root.barMutedText
        font.pixelSize: 11
        Layout.preferredWidth: 42
      }

      SystemUsageBar {
        value: systemCoreRow.percent
        accent: root.statusColor(systemCoreRow.severity, root.popupText)
        Layout.fillWidth: true
      }

      BrutalText {
        text: systemCoreRow.percent + "%"
        color: root.statusColor(systemCoreRow.severity, root.popupText)
        font.pixelSize: 11
        font.weight: Font.DemiBold
        horizontalAlignment: Text.AlignRight
        Layout.preferredWidth: 34
      }
    }
  }

  component SystemInfoTabBody: ColumnLayout {
    id: systemInfoTabBody

    required property string tab
    property int contentWidth: 436
    property int maxVolumeHeight: 420

    Layout.fillWidth: true
    spacing: 0

    ColumnLayout {
      visible: systemInfoTabBody.tab === "overview"
      Layout.fillWidth: true
      spacing: 9

      GridLayout {
        Layout.fillWidth: true
        columns: 2
        columnSpacing: 8
        rowSpacing: 8

        SystemMetricTile {
          icon: ""
          label: "CPU"
          value: root.cpuPercent() + "%"
          percent: root.cpuPercent()
          detail: root.metrics.cpuModel || "CPU model unavailable"
          severity: SystemStatus.severity("cpu", percent)
        }

        SystemMetricTile {
          icon: ""
          label: "Memory"
          value: root.memoryPressurePercent() + "%"
          percent: root.memoryPressurePercent()
          detail: root.memoryAvailableDetail()
          severity: SystemStatus.severity("memory", percent)
        }

        SystemMetricTile {
          icon: ""
          label: "Temperature"
          value: root.temperatureValue() !== null ? root.temperatureValue() + "°C" : "--"
          percent: root.cpuTemperaturePercent()
          detail: root.temperatureDetail()
          severity: SystemStatus.severity("temperature", root.temperatureValue())
        }

        SystemMetricTile {
          icon: "󰢮"
          label: "GPU"
          value: root.topGpu() ? root.gpuPercent(root.topGpu()) + "%" : "--"
          percent: root.topGpu() ? root.gpuPercent(root.topGpu()) : 0
          detail: root.topGpu() ? String(root.topGpu().name || root.topGpu().vendor || "GPU") : "GPU unavailable"
          severity: SystemStatus.severity("gpu", percent)
        }

        SystemMetricTile {
          icon: "󰋊"
          label: "Volume Pressure"
          value: root.diskPressure() + "%"
          percent: root.diskPressure()
          detail: root.diskPressureText()
          severity: SystemStatus.severity("volume", percent)
        }

        SystemMetricTile {
          icon: "󰓅"
          label: "Disk I/O"
          value: root.diskIoBusyPercent() + "%"
          percent: root.diskIoBusyPercent()
          detail: root.diskIoText()
          severity: SystemStatus.severity("diskIo", percent)
        }
      }

      BrutalText {
        text: "Per-Core CPU"
        color: root.barMutedText
        font.pixelSize: 11
        font.weight: Font.DemiBold
      }

      GridLayout {
        Layout.fillWidth: true
        columns: 2
        columnSpacing: 8
        rowSpacing: 6

        Repeater {
          model: root.cpuCoreItems()

          SystemCoreRow {
            required property var modelData

            core: modelData
          }
        }
      }

      SystemDetailRow {
        title: "Pool health"
        value: root.zfsHealthText()
        detail: root.zfsSnapshotText()
        severity: root.zfsUnhealthy() ? 2 : 0
      }

      SystemDetailRow {
        title: root.topDisk() ? root.shortenMountpoint(root.topDisk().mountpoint) : "Volume"
        value: root.topDisk() ? root.formatGiB(root.topDisk().availableMiB) + " free" : "unavailable"
        detail: root.topDisk() ? root.formatGiB(root.topDisk().usedMiB) + " used of " + root.formatGiB(root.topDisk().sizeMiB) : ""
        percent: root.topDisk() ? Math.round(parseFloat(root.topDisk().percent) || 0) : -1
        severity: SystemStatus.severity("volume", percent)
      }
    }

    ColumnLayout {
      visible: systemInfoTabBody.tab === "gpu"
      Layout.fillWidth: true
      spacing: 8

      Repeater {
        model: root.gpuItems()

        ColumnLayout {
          id: gpuGroup

          required property var modelData

          Layout.fillWidth: true
          spacing: 7

          SystemDetailRow {
            title: String(gpuGroup.modelData.name || gpuGroup.modelData.vendor || "GPU")
            value: root.gpuPercent(gpuGroup.modelData) + "%"
            detail: root.gpuDetailText(gpuGroup.modelData)
            percent: root.gpuPercent(gpuGroup.modelData)
            severity: SystemStatus.severity("gpu", percent)
          }

          SystemDetailRow {
            title: "VRAM"
            value: root.gpuMemoryPercent(gpuGroup.modelData) + "%"
            detail: root.gpuMemoryText(gpuGroup.modelData)
            percent: root.gpuMemoryPercent(gpuGroup.modelData)
            severity: SystemStatus.severity("vram", percent)
          }

          SystemDetailRow {
            title: "GPU temperature"
            value: root.gpuTemperatureValue(gpuGroup.modelData) !== null ? root.gpuTemperatureValue(gpuGroup.modelData) + "°C" : "--"
            detail: root.gpuPowerText(gpuGroup.modelData)
            percent: root.gpuTemperatureValue(gpuGroup.modelData) !== null ? Math.min(100, root.gpuTemperatureValue(gpuGroup.modelData) * 100 / SystemStatus.thresholds.temperature.critical) : -1
            severity: SystemStatus.severity("temperature", root.gpuTemperatureValue(gpuGroup.modelData))
          }
        }
      }

      BrutalText {
        visible: root.gpuItems().length === 0
        text: "GPU unavailable"
        color: root.barMutedText
        Layout.alignment: Qt.AlignHCenter
      }
    }

    ColumnLayout {
      visible: systemInfoTabBody.tab === "io"
      Layout.fillWidth: true
      spacing: 8

      SystemDetailRow {
        title: "Total disk I/O"
        value: root.diskIoBusyPercent() + "%"
        detail: root.diskIoText()
        percent: root.diskIoItems().length > 0 ? root.diskIoBusyPercent() : -1
        severity: SystemStatus.severity("diskIo", percent)
      }

      Repeater {
        model: root.diskIoItems()

        SystemDetailRow {
          required property var modelData

          title: modelData.name || "--"
          value: Math.round(parseFloat(modelData.busyPercent) || 0) + "%"
          detail: root.diskIoDetailText(modelData)
          percent: Math.round(parseFloat(modelData.busyPercent) || 0)
          severity: SystemStatus.severity("diskIo", percent)
        }
      }

      BrutalText {
        visible: root.diskIoItems().length === 0
        text: "Disk I/O unavailable"
        color: root.barMutedText
        Layout.alignment: Qt.AlignHCenter
      }
    }

    ColumnLayout {
      visible: systemInfoTabBody.tab === "zfs"
      Layout.fillWidth: true
      spacing: 8

      BrutalText {
        text: root.zfsHealthText()
        color: root.zfsUnhealthy() ? root.urgent : root.popupText
        font.weight: Font.DemiBold
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
      }

      Repeater {
        model: root.zfsPoolItems()

        SystemDetailRow {
          required property var modelData

          title: modelData.name || "--"
          value: modelData.health || "--"
          detail: root.formatGiB(modelData.allocatedMiB) + " used  " + root.formatGiB(modelData.freeMiB) + " free  " + Math.round(parseFloat(modelData.fragmentationPercent) || 0) + "% frag"
          percent: Math.round(parseFloat(modelData.capacityPercent) || 0)
          severity: Math.max(SystemStatus.healthSeverity(modelData.health), SystemStatus.severity("pool", percent))
        }
      }

      BrutalText {
        text: root.zfsSnapshotText()
        color: root.barMutedText
      }

      Rectangle {
        Layout.fillWidth: true
        implicitHeight: 1
        color: root.barHighlight
        opacity: 0.7
      }

      Repeater {
        model: root.zfsScanItems()

        SystemDetailRow {
          required property var modelData

          title: modelData.pool || "--"
          value: "Scrub"
          detail: modelData.summary || "No scrub data"
        }
      }
    }

    ColumnLayout {
      visible: systemInfoTabBody.tab === "disks"
      Layout.fillWidth: true
      spacing: 8

      ScrollView {
        clip: true
        Layout.fillWidth: true
        Layout.preferredHeight: Math.min(systemInfoTabBody.maxVolumeHeight, diskListContent.implicitHeight)

        ColumnLayout {
          id: diskListContent

          width: systemInfoTabBody.contentWidth
          spacing: 7

          Repeater {
            model: root.diskItems()

            SystemDetailRow {
              required property var modelData

              title: root.shortenMountpoint(modelData.mountpoint)
              value: Math.round(parseFloat(modelData.percent) || 0) + "%"
              detail: root.formatGiB(modelData.usedMiB) + " used  " + root.formatGiB(modelData.availableMiB) + " free  " + root.diskLimitText(modelData)
              percent: Math.round(parseFloat(modelData.percent) || 0)
              severity: SystemStatus.severity("volume", percent)
            }
          }

          BrutalText {
            visible: root.diskItems().length === 0
            text: "Volumes unavailable"
            color: root.barMutedText
            Layout.alignment: Qt.AlignHCenter
          }
        }
      }
    }
  }

  // small click menu for the column width and hung program widgets
  component ActionMenu: PopupWindow {
    id: actionMenu
    property var entries: []
    signal chosen(var entry)

    anchor.edges: Edges.Bottom
    anchor.gravity: Edges.Bottom
    anchor.margins.top: 6
    color: "transparent"
    grabFocus: true
    implicitWidth: actionColumn.implicitWidth + 16
    implicitHeight: actionColumn.implicitHeight + 16

    Rectangle {
      anchors.fill: parent
      color: root.popupBackground
      border.width: 1
      border.color: root.barHighlight

      ColumnLayout {
        id: actionColumn
        anchors.centerIn: parent
        spacing: 2

        Repeater {
          model: actionMenu.entries

          Rectangle {
            id: actionRow
            required property var modelData
            Layout.fillWidth: true
            implicitWidth: actionLabel.implicitWidth + 20
            implicitHeight: 26
            color: actionArea.containsMouse ? root.barHover : "transparent"

            BrutalText {
              id: actionLabel
              anchors.left: parent.left
              anchors.leftMargin: 10
              anchors.verticalCenter: parent.verticalCenter
              text: actionRow.modelData.label
              color: actionRow.modelData.destructive ? root.urgent : root.popupText
            }

            MouseArea {
              id: actionArea
              anchors.fill: parent
              hoverEnabled: true
              onClicked: {
                actionMenu.visible = false;
                actionMenu.chosen(actionRow.modelData);
              }
            }
          }
        }
      }
    }
  }

  component LauncherWidget: BrutalBlock {
    id: launcherWidget

    BrutalText {
      text: "\uf135"
      font.pixelSize: 14
    }

    MouseArea {
      parent: launcherWidget
      anchors.fill: parent
      onClicked: launcher.toggle(launcherWidget.QsWindow.window.screen.name)
    }
  }

  // floating / tiled and the column width: left click cycles, right click picks
  component ColumnWidget: BrutalBlock {
    id: columnWidget

    visible: root.focusedWindow !== null

    BarIconValue {
      icon: root.focusedWindow && root.focusedWindow.is_floating ? "󰹙" : "󰕮"
      value: root.focusedWindow && root.focusedWindow.is_floating ? "Float" : root.columnPreset || "Tile"
    }

    MouseArea {
      parent: columnWidget
      anchors.fill: parent
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      onClicked: event => {
        if (event.button === Qt.RightButton) presetMenu.visible = !presetMenu.visible;
        else Quickshell.execDetached(["sh", root.niriMsgBin, "action", "switch-preset-column-width"]);
      }
    }

    ActionMenu {
      id: presetMenu
      anchor.item: columnWidget
      entries: root.presetWidths.map(entry => ({ "label": entry[1], "width": entry[0] }))
      onChosen: entry => Quickshell.execDetached(["sh", root.niriMsgBin, "action", "set-column-width", Math.round(entry.width * 100) + "%"])
    }
  }

  component RingWidget: BrutalBlock {
    id: ringWidget

    BarIconValue {
      icon: "󰄜"
      value: "Ring"
    }

    MouseArea {
      parent: ringWidget
      anchors.fill: parent
      onClicked: Quickshell.execDetached(["kdeconnect-cli", "--ring", "-d", "2803a5c78d2f4c25812a39ba44a81aa3"])
    }
  }

  component ClipboardWidget: BrutalBlock {
    id: clipboardWidget

    BrutalText {
      text: "\uf0ea"
      font.pixelSize: 13
    }

    MouseArea {
      parent: clipboardWidget
      anchors.fill: parent
      onClicked: clipboardMenu.toggle(clipboardWidget.QsWindow.window.screen.name)
    }
  }

  // only shown while something is not responding
  component HungWidget: BrutalBlock {
    id: hungWidget

    property var target: null

    visible: hungService.hungApps.length > 0
    fill: root.urgent
    hoverFill: root.urgent

    BarIconValue {
      icon: "󰀦"
      value: hungService.hungApps.length > 1 ? hungService.hungApps.length + " hung" : "Hung"
    }

    MouseArea {
      parent: hungWidget
      anchors.fill: parent
      onClicked: hungMenu.visible = !hungMenu.visible
    }

    ActionMenu {
      id: hungMenu
      anchor.item: hungWidget
      entries: hungService.hungApps.reduce((all, app) => all.concat([
        { "label": "Focus " + app.name, "app": app, "action": "focus" },
        { "label": "Terminate " + app.name, "app": app, "action": "term" },
        { "label": "Force kill " + app.name, "app": app, "action": "kill", "destructive": true },
        { "label": "Ignore " + app.name, "app": app, "action": "ignore" }
      ]), [])
      onChosen: entry => {
        if (entry.action === "focus") Quickshell.execDetached(["sh", root.niriMsgBin, "action", "focus-window", "--id", entry.app.wid]);
        else if (entry.action === "ignore") hungService.ignore(entry.app.pid);
        else Quickshell.execDetached(["kill", entry.action === "kill" ? "-KILL" : "-TERM", entry.app.pid]);
      }
    }
  }

  component TrayWidget: BrutalBlock {
    id: trayWidget

    required property var parentWindow

    fill: "transparent"

    Repeater {
      model: SystemTray.items

      MouseArea {
        id: trayMouse

        required property var modelData

        implicitWidth: 18
        implicitHeight: 18
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton

        function displayMenu() {
          const point = trayMouse.mapToItem(null, 0, trayMouse.height);
          trayMenu.ax = point.x;
          trayMenu.ay = point.y + 6;
          trayMenu.visible = !trayMenu.visible;
        }

        TrayMenu {
          id: trayMenu
          theme: popupTheme
          menu: trayMouse.modelData.menu
          trayItem: trayMouse.modelData
          parentWin: trayWidget.parentWindow
        }

        onClicked: event => {
          event.accepted = true;

          if (event.button === Qt.RightButton || event.button === Qt.LeftButton && modelData.onlyMenu) {
            if (modelData.hasMenu) {
              displayMenu();
            }
          } else if (event.button === Qt.MiddleButton) {
            modelData.secondaryActivate();
          } else if (event.button === Qt.LeftButton) {
            modelData.activate();
          }
        }

        IconImage {
          id: trayIcon

          anchors.centerIn: parent
          implicitSize: 16
          visible: root.trayOverrideGlyph(parent.modelData) === ""
          source: parent.modelData.icon
        }

        Text {
          anchors.centerIn: parent
          visible: root.trayOverrideGlyph(parent.modelData) !== "" || trayIcon.status === Image.Error || trayIcon.status === Image.Null
          text: root.trayOverrideGlyph(parent.modelData) || "?"
          color: root.barText
          font.family: "Inter"
          font.pixelSize: 14
          font.weight: Font.DemiBold
        }
      }
    }
  }

  component WorkspaceWidget: BrutalBlock {
    id: workspaceBlock

    required property string outputName
    property bool open: false
    property var hoveredWorkspace: null
    signal entered()
    signal exited()

    fill: "transparent"
    ink: "transparent"
    padX: 0

    Repeater {
      model: root.workspaceList(outputName)

      MouseArea {
        required property var modelData

        implicitWidth: 22
        implicitHeight: 22
        hoverEnabled: true
        onClicked: root.focusWorkspace(modelData)
        onEntered: {
          workspaceBlock.hoveredWorkspace = modelData;
          workspaceBlock.open = true;
          root.captureWorkspaceThumbnail(modelData);
          workspaceBlock.entered();
        }
        onExited: workspaceBlock.exited()

        Text {
          anchors.centerIn: parent
          text: root.workspaceGlyph(modelData)
          color: root.workspaceColor(modelData)
          font.family: "Inter"
          font.pixelSize: root.numberedTags ? 14 : 18
          font.weight: Font.DemiBold
        }

        Rectangle {
          visible: root.numberedTags && modelData.is_active
          anchors.horizontalCenter: parent.horizontalCenter
          anchors.bottom: parent.bottom
          width: 10
          height: 2
          color: root.workspaceColor(modelData)
        }
      }
    }
  }

  component SystemInfoWidget: BrutalBlock {
    id: systemInfo

    property bool open: false
    readonly property var metric: root.systemMetric
    signal entered()
    signal exited()

    fill: root.statusColor(metric.severity, "transparent")
    hoverFill: root.statusColor(metric.severity, root.barHover)

    BarIconValue {
      icon: systemInfo.metric.icon
      value: systemInfo.metric.value
      foreground: systemInfo.metric.severity === 1 ? root.popupBackground : root.barText
    }

    MouseArea {
      parent: systemInfo
      anchors.fill: parent
      hoverEnabled: true
      onEntered: {
        systemInfo.open = true;
        root.refreshMetrics(true);
        systemInfo.entered();
      }
      onExited: systemInfo.exited()
    }

  }

  component MediaWidget: BrutalBlock {
    id: mediaWidget

    property bool open: false
    signal entered()
    signal exited()

    visible: root.media.ready
    fill: "transparent"

    BarIconValue {
      icon: root.mediaIcon()
      value: root.mediaShortText()
    }

    MouseArea {
      parent: mediaWidget
      anchors.fill: parent
      hoverEnabled: true
      acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
      onEntered: {
        mediaWidget.open = true;
        mediaWidget.entered();
      }
      onExited: mediaWidget.exited()
      onClicked: event => {
        event.accepted = true;
        if (event.button === Qt.RightButton) {
          mediaService.run("next");
        } else if (event.button === Qt.MiddleButton) {
          mediaService.run("previous");
        } else {
          mediaService.run("play-pause");
        }
      }
    }
  }

  component NotificationWidget: BrutalBlock {
    id: notificationWidget

    property bool open: false
    signal entered()
    signal exited()

    fill: root.notificationCount() > 0 ? root.barHover : "transparent"

    BarIconValue {
      icon: root.notificationIcon()
      value: root.notificationText()
    }

    MouseArea {
      parent: notificationWidget
      anchors.fill: parent
      hoverEnabled: true
      acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
      onEntered: {
        notificationWidget.open = true;
        notificationWidget.entered();
      }
      onExited: notificationWidget.exited()
      onClicked: event => {
        event.accepted = true;
        if (event.button === Qt.RightButton) {
          root.notificationsDnd = !root.notificationsDnd;
        } else if (event.button === Qt.MiddleButton) {
          root.dismissAllNotifications();
        } else {
          notificationWidget.open = !notificationWidget.open;
        }
      }
    }
  }

  component KeyboardWidget: BrutalBlock {
    id: keyboardWidget

    fill: "transparent"

    BarIconValue {
      icon: "󰌌"
      value: root.currentKeyboardShortName()
    }

    MouseArea {
      parent: keyboardWidget
      anchors.fill: parent
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      onClicked: event => {
        event.accepted = true;
        root.switchKeyboardLayout(event.button === Qt.RightButton ? "prev" : "next");
      }
      onWheel: event => {
        root.switchKeyboardLayout(event.angleDelta.y > 0 ? "prev" : "next");
      }
    }
  }

  component MixerButton: Rectangle {
    id: mixerButton

    required property string label
    property bool active: false
    signal pressed()

    implicitWidth: 24
    implicitHeight: 22
    color: active ? root.barHighlight : "transparent"
    border.color: root.barHighlight
    border.width: 1
    radius: 0

    BrutalText {
      anchors.centerIn: parent
      text: mixerButton.label
      color: mixerButton.active ? root.popupText : root.barMutedText
      font.pixelSize: 12
      font.weight: Font.DemiBold
    }

    MouseArea {
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onEntered: parent.color = mixerButton.active ? root.barHighlight : root.barHover
      onExited: parent.color = mixerButton.active ? root.barHighlight : "transparent"
      onClicked: mixerButton.pressed()
    }
  }

  component MixerRow: ColumnLayout {
    id: mixerRow

    required property var item
    property bool canDefault: false
    property real sliderLevel: root.mixerItemLevel(item)

    spacing: 5
    Layout.fillWidth: true

    RowLayout {
      Layout.fillWidth: true
      spacing: 8

      MixerButton {
        label: root.mixerMuteIcon(mixerRow.item)
        active: root.audioItemMuted(mixerRow.item)
        onPressed: root.toggleMixerMute(mixerRow.item)
      }

      BrutalText {
        text: root.mixerItemName(mixerRow.item)
        color: root.popupText
        elide: Text.ElideRight
        Layout.fillWidth: true
      }

      MixerButton {
        visible: mixerRow.canDefault
        label: ""
        active: mixerRow.item !== null && mixerRow.item !== undefined && mixerRow.item.default === true
        onPressed: root.setDefaultSink(mixerRow.item)
      }

      BrutalText {
        objectName: "mixerPercent"
        text: Math.round(mixerRow.sliderLevel * 100) + "%"
        color: root.barMutedText
        horizontalAlignment: Text.AlignRight
        Layout.preferredWidth: 38
      }
    }

    Slider {
      id: mixerSlider
      objectName: "mixerSlider"

      from: 0
      to: audioService.volumeLimit(mixerRow.item)
      value: mixerRow.sliderLevel
      stepSize: 0.01
      live: true
      Layout.fillWidth: true
      implicitHeight: 18
      onMoved: {
        if (pressed) {
          mixerRow.sliderLevel = value;
          root.setMixerVolume(mixerRow.item, value);
        } else {
          audioService.setVolume(mixerRow.item, value);
        }
      }
      onPressedChanged: {
        if (pressed) {
          root.mixerDragging = true;
          mixerRow.sliderLevel = root.mixerItemLevel(mixerRow.item);
        } else if (root.mixerDragging) {
          root.setMixerVolume(mixerRow.item, mixerRow.sliderLevel);
          root.finishMixerDrag();
        }
      }

      background: Rectangle {
        x: mixerSlider.leftPadding
        y: mixerSlider.topPadding + mixerSlider.availableHeight / 2 - height / 2
        width: mixerSlider.availableWidth
        height: 4
        color: root.barHighlight
        radius: 0

        Rectangle {
          width: mixerSlider.visualPosition * parent.width
          height: parent.height
          color: root.popupText
          radius: 0
        }

        Rectangle {
          objectName: "mixerUnityMark"
          visible: mixerSlider.to > 1
          x: parent.width / mixerSlider.to - width / 2
          y: -3
          width: 2
          height: parent.height + 6
          color: root.barMutedText
        }
      }

      handle: Rectangle {
        x: mixerSlider.leftPadding + mixerSlider.visualPosition * (mixerSlider.availableWidth - width)
        y: mixerSlider.topPadding + mixerSlider.availableHeight / 2 - height / 2
        implicitWidth: 8
        implicitHeight: 14
        color: root.popupText
        radius: 0
      }
    }

    Binding {
      target: mixerRow
      property: "sliderLevel"
      value: root.mixerItemLevel(mixerRow.item)
      when: !mixerSlider.pressed
    }
  }

  component MicrophoneRow: ColumnLayout {
    id: microphoneRow

    required property var item
    property bool canDefault: false
    property real sliderLevel: root.microphoneItemLevel(item)

    spacing: 5
    Layout.fillWidth: true

    RowLayout {
      Layout.fillWidth: true
      spacing: 8

      MixerButton {
        label: root.microphoneMuteIcon(microphoneRow.item)
        active: root.audioItemMuted(microphoneRow.item)
        onPressed: root.toggleMicrophoneMute(microphoneRow.item)
      }

      BrutalText {
        text: root.microphoneItemName(microphoneRow.item)
        color: root.popupText
        elide: Text.ElideRight
        Layout.fillWidth: true
      }

      MixerButton {
        visible: microphoneRow.canDefault
        label: ""
        active: microphoneRow.item !== null && microphoneRow.item !== undefined && microphoneRow.item.default === true
        onPressed: root.setDefaultSource(microphoneRow.item)
      }

      BrutalText {
        objectName: "microphonePercent"
        text: Math.round(microphoneRow.sliderLevel * 100) + "%"
        color: root.barMutedText
        horizontalAlignment: Text.AlignRight
        Layout.preferredWidth: 38
      }
    }

    Slider {
      id: microphoneSlider
      objectName: "microphoneSlider"

      from: 0
      to: audioService.volumeLimit(microphoneRow.item)
      value: microphoneRow.sliderLevel
      stepSize: 0.01
      live: true
      Layout.fillWidth: true
      implicitHeight: 18
      onMoved: {
        if (pressed) {
          microphoneRow.sliderLevel = value;
          root.setMicrophoneVolume(microphoneRow.item, value);
        } else {
          audioService.setVolume(microphoneRow.item, value);
        }
      }
      onPressedChanged: {
        if (pressed) {
          root.microphoneDragging = true;
          microphoneRow.sliderLevel = root.microphoneItemLevel(microphoneRow.item);
        } else if (root.microphoneDragging) {
          root.setMicrophoneVolume(microphoneRow.item, microphoneRow.sliderLevel);
          root.finishMicrophoneDrag();
        }
      }

      background: Rectangle {
        x: microphoneSlider.leftPadding
        y: microphoneSlider.topPadding + microphoneSlider.availableHeight / 2 - height / 2
        width: microphoneSlider.availableWidth
        height: 4
        color: root.barHighlight
        radius: 0

        Rectangle {
          width: microphoneSlider.visualPosition * parent.width
          height: parent.height
          color: root.popupText
          radius: 0
        }

        Rectangle {
          objectName: "microphoneUnityMark"
          visible: microphoneSlider.to > 1
          x: parent.width / microphoneSlider.to - width / 2
          y: -3
          width: 2
          height: parent.height + 6
          color: root.barMutedText
        }
      }

      handle: Rectangle {
        x: microphoneSlider.leftPadding + microphoneSlider.visualPosition * (microphoneSlider.availableWidth - width)
        y: microphoneSlider.topPadding + microphoneSlider.availableHeight / 2 - height / 2
        implicitWidth: 8
        implicitHeight: 14
        color: root.popupText
        radius: 0
      }
    }

    Binding {
      target: microphoneRow
      property: "sliderLevel"
      value: root.microphoneItemLevel(microphoneRow.item)
      when: !microphoneSlider.pressed
    }
  }

  component DisplayWidget: BrutalBlock {
    id: displayWidget
    property bool open: false
    signal entered()
    signal exited()
    fill: "transparent"
    BarIconValue {
      icon: "󰃠"
      value: {
        const displays = displayService.displays.filter(item => item.available);
        return displays.length ? Math.round(displays.reduce((sum, item) => sum + item.brightness, 0) / displays.length) + "%" : "--";
      }
    }
    MouseArea {
      parent: displayWidget
      anchors.fill: parent
      hoverEnabled: true
      onEntered: { displayWidget.open = true; displayWidget.entered(); }
      onExited: displayWidget.exited()
      onClicked: displayWidget.open = !displayWidget.open
      onWheel: event => displayService.request("brightness-step", [event.angleDelta.y > 0 ? "up" : "down"])
    }
  }

  component VolumeWidget: BrutalBlock {
    id: volumeWidget

    property bool open: false
    signal entered()
    signal exited()

    fill: "transparent"

    BarIconValue {
      icon: root.volumeIcon()
      value: root.volumeText()
    }

    MouseArea {
      parent: volumeWidget
      anchors.fill: parent
      hoverEnabled: true
      onEntered: {
        volumeWidget.open = true;
        volumeWidget.entered();
      }
      onExited: volumeWidget.exited()
      onClicked: {
        if (root.volume.ready) {
          audioService.toggleMute({ "node": audioService.defaultSink });
        }
      }
      onWheel: event => {
        if (root.volume.ready) {
          const volumeStep = event.angleDelta.y > 0 ? 0.02 : -0.02;
          root.previewVolume(volumeStep);
        }
      }
    }
  }

  component MicrophoneWidget: BrutalBlock {
    id: microphoneWidget

    property bool open: false
    signal entered()
    signal exited()

    visible: root.microphone.ready
    fill: root.microphone.muted ? root.barHover : "transparent"

    BarIconValue {
      icon: root.microphoneIcon()
      value: root.microphoneText()
    }

    MouseArea {
      parent: microphoneWidget
      anchors.fill: parent
      hoverEnabled: true
      onEntered: {
        microphoneWidget.open = true;
        microphoneWidget.entered();
      }
      onExited: microphoneWidget.exited()
      onClicked: {
        if (root.microphone.ready) {
          audioService.toggleMute({ "node": audioService.defaultSource });
        }
      }
      onWheel: event => {
        if (root.microphone.ready) {
          const volumeStep = event.angleDelta.y > 0 ? 0.02 : -0.02;
          const currentLevel = root.microphoneLevel();
          const nextLevel = currentLevel < 0 ? -1 : Format.clamp(currentLevel + volumeStep, 0, 1);
          if (nextLevel >= 0) {
            audioService.setVolume({ "node": audioService.defaultSource }, nextLevel);
          }
        }
      }
    }
  }

  component BatteryWidget: BrutalBlock {
    visible: root.hasBattery()
    fill: "transparent"

    BarIconValue {
      icon: root.batteryIcon()
      value: root.batteryText()
    }
  }

  component PowerWidget: BrutalBlock {
    id: powerWidget

    property bool open: false
    signal entered()
    signal exited()

    fill: "transparent"
    padX: 7

    BrutalText {
      text: "⏻"
      font.pixelSize: 14
      font.weight: Font.DemiBold
    }

    MouseArea {
      parent: powerWidget
      anchors.fill: parent
      hoverEnabled: true
      onEntered: {
        powerWidget.open = true;
        powerWidget.entered();
      }
      onExited: powerWidget.exited()
    }
  }

  component PowerActionRow: Rectangle {
    id: powerAction
    objectName: "powerAction-" + action

    required property string icon
    required property string label
    required property string action
    property bool destructive: false

    signal selected()

    Layout.fillWidth: true
    implicitHeight: 32
    enabled: !powerService.busy
    opacity: enabled ? 1 : 0.4
    color: powerHover.hovered ? root.barHover : "transparent"
    radius: 0

    RowLayout {
      anchors.fill: parent
      anchors.leftMargin: 8
      anchors.rightMargin: 8
      spacing: 9

      BrutalText {
        text: powerAction.icon
        color: powerAction.destructive ? root.urgent : root.popupText
        font.pixelSize: 14
        horizontalAlignment: Text.AlignHCenter
        Layout.preferredWidth: 18
      }

      BrutalText {
        text: powerAction.label + (powerService.busy && powerService.action === powerAction.action ? "..." : "")
        color: powerAction.destructive ? root.urgent : root.popupText
        Layout.fillWidth: true
      }
    }

    HoverHandler {
      id: powerHover
    }

    MouseArea {
      anchors.fill: parent
      cursorShape: Qt.PointingHandCursor
      onClicked: {
        if (root.runPowerAction(powerAction.action)) powerAction.selected();
      }
    }
  }

  component ClockWidget: BrutalBlock {
    id: clockWidget

    property bool open: false
    signal entered()
    signal exited()

    fill: "transparent"

    BrutalText {
      text: root.compactTime
    }

    MouseArea {
      parent: clockWidget
      anchors.fill: parent
      hoverEnabled: true
      onEntered: {
        clockWidget.open = true;
        root.refreshWeather();
        clockWidget.entered();
      }
      onExited: clockWidget.exited()
    }

  }

  component BurnInSaverWindow: PanelWindow {
    id: saverWindow

    required property var modelData

    property int phaseCounter: 0

    screen: modelData
    visible: root.outputBurnInSaverActive(modelData.name)
    color: "transparent"
    implicitHeight: 1
    exclusiveZone: 0
    exclusionMode: ExclusionMode.Ignore
    focusable: false
    aboveWindows: true

    anchors {
      top: true
      left: true
      right: true
      bottom: true
    }

    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    WlrLayershell.namespace: "quickshell-burn-in-saver"

    Component.onCompleted: root.markOutputActive(modelData.name)

    onVisibleChanged: {
      if (visible) {
        saverWindow.phaseCounter = 0;
        saverMotion.start();
      } else {
        saverMotion.stop();
      }
    }

    Timer {
      id: saverMotion

      interval: 33
      repeat: true
      running: saverWindow.visible
      onTriggered: {
        saverWindow.phaseCounter += 1;
        latentCanvas.requestPaint();
      }
    }

    Rectangle {
      id: saverPulse

      anchors.fill: parent
      color: "#07080a"
      opacity: 1

      SequentialAnimation on color {
        running: saverWindow.visible
        loops: Animation.Infinite
        ColorAnimation { to: "#101116"; duration: 2400; easing.type: Easing.InOutSine }
        ColorAnimation { to: "#050609"; duration: 2600; easing.type: Easing.InOutSine }
      }
    }

    Canvas {
      id: latentCanvas

      anchors.fill: parent
      opacity: 0.92
      renderTarget: Canvas.FramebufferObject

      readonly property int particleCount: 2600
      readonly property var clusterSeeds: [
        { x: 0.17, y: 0.26, rx: 0.090, ry: 0.035, angle: -0.50, hue: "103,196,255" },
        { x: 0.31, y: 0.20, rx: 0.052, ry: 0.028, angle: 0.82, hue: "88,224,176" },
        { x: 0.52, y: 0.23, rx: 0.105, ry: 0.032, angle: 0.22, hue: "255,142,202" },
        { x: 0.73, y: 0.20, rx: 0.060, ry: 0.042, angle: -0.16, hue: "246,213,116" },
        { x: 0.87, y: 0.36, rx: 0.050, ry: 0.030, angle: 0.58, hue: "177,142,255" },
        { x: 0.20, y: 0.54, rx: 0.075, ry: 0.046, angle: 0.36, hue: "255,118,118" },
        { x: 0.40, y: 0.47, rx: 0.115, ry: 0.038, angle: -0.72, hue: "127,231,151" },
        { x: 0.62, y: 0.52, rx: 0.082, ry: 0.034, angle: 0.95, hue: "124,178,255" },
        { x: 0.78, y: 0.63, rx: 0.070, ry: 0.030, angle: -0.44, hue: "255,178,91" },
        { x: 0.29, y: 0.77, rx: 0.120, ry: 0.036, angle: 0.12, hue: "191,151,255" },
        { x: 0.51, y: 0.80, rx: 0.056, ry: 0.044, angle: -0.80, hue: "105,219,226" },
        { x: 0.72, y: 0.82, rx: 0.092, ry: 0.032, angle: 0.48, hue: "232,240,128" }
      ]

      function fract(value) {
        return value - Math.floor(value);
      }

      function hash(index, salt) {
        return fract(Math.sin(index * 127.1 + salt * 311.7) * 43758.5453123);
      }

      function smoothstep(edge0, edge1, value) {
        const t = Math.max(0, Math.min(1, (value - edge0) / (edge1 - edge0)));
        return t * t * (3 - 2 * t);
      }

      function organization(time) {
        const cycle = time % 38;
        const form = smoothstep(1.5, 10.5, cycle);
        const dissolve = 1 - smoothstep(28, 36, cycle);
        return Math.min(form, dissolve);
      }

      function cluster(index, time) {
        const seed = clusterSeeds[index % clusterSeeds.length];
        const peer = clusterSeeds[(index + 5) % clusterSeeds.length];
        const interpolation = Math.max(0, Math.sin(time * 0.120 + index * 0.81) - 0.52) / 0.48;
        const driftX = Math.sin(time * 0.175 + index * 1.7) * 0.025 + Math.sin(time * 0.070 + index * 0.4) * 0.018;
        const driftY = Math.cos(time * 0.162 + index * 1.2) * 0.024 + Math.sin(time * 0.080 + index * 0.9) * 0.018;

        return {
          x: seed.x * (1 - interpolation * 0.42) + peer.x * interpolation * 0.42 + driftX,
          y: seed.y * (1 - interpolation * 0.42) + peer.y * interpolation * 0.42 + driftY,
          rx: seed.rx * (1 - interpolation * 0.32) + peer.rx * interpolation * 0.32,
          ry: seed.ry * (1 - interpolation * 0.32) + peer.ry * interpolation * 0.32,
          angle: seed.angle + Math.sin(time * 0.095 + index) * 0.32,
          hue: seed.hue,
          interpolation: interpolation
        };
      }

      function latentPoint(index, time) {
        const organized = organization(time);
        const clusterIndex = Math.floor(hash(index, 4) * clusterSeeds.length);
        const center = cluster(clusterIndex, time);
        const peer = cluster(clusterIndex + 1 + Math.floor(hash(index, 33) * 4), time);
        const bridge = Math.pow(hash(index, 41), 7.0);
        const lobe = Math.floor(hash(index, 12) * 4);
        const u = hash(index, 8) + hash(index, 18) + hash(index, 28) - 1.5;
        const v = hash(index, 9) + hash(index, 19) + hash(index, 29) - 1.5;
        const lobeAngle = lobe * Math.PI * 0.72 + center.angle + Math.sin(time * 0.102 + lobe + clusterIndex) * 0.22;
        const lobeOffset = 0.45 + hash(index, 13) * 0.9;
        const localU = u + Math.cos(lobeAngle) * lobeOffset;
        const localV = v * (0.72 + hash(index, 14) * 0.55) + Math.sin(localU * 2.2 + time * 0.06 + clusterIndex) * 0.28;
        const cosA = Math.cos(center.angle);
        const sinA = Math.sin(center.angle);
        const warpedU = localU * (0.72 + Math.sin(time * 0.150 + clusterIndex) * 0.16);
        const warpedV = localV * (0.82 + Math.cos(time * 0.142 + clusterIndex) * 0.14);
        let baseX = center.x + (warpedU * center.rx * cosA - warpedV * center.ry * sinA);
        let baseY = center.y + (warpedU * center.rx * sinA + warpedV * center.ry * cosA);

        if (bridge > 0.985) {
          const t = (hash(index, 44) + Math.sin(time * 0.105 + index) * 0.10 + 1) % 1;
          const curve = Math.sin(t * Math.PI) * (hash(index, 45) - 0.5) * 0.20;
          baseX = center.x * (1 - t) + peer.x * t + curve;
          baseY = center.y * (1 - t) + peer.y * t - curve * 0.55;
        }

        const inputX = 0.5 + Math.sin(time * 0.17) * 0.30 + Math.sin(time * 0.051) * 0.09;
        const inputY = 0.5 + Math.cos(time * 0.14) * 0.27 + Math.sin(time * 0.073) * 0.08;
        const dx = baseX - inputX;
        const dy = baseY - inputY;
        const distance = Math.sqrt(dx * dx + dy * dy);
        const influence = Math.max(0, 1 - distance / 0.24);
        const bend = influence * influence * 0.060;
        const swirledX = baseX + (-dy * bend) + Math.sin(time * 0.34 + index * 0.13) * influence * 0.012;
        const swirledY = baseY + (dx * bend) + Math.cos(time * 0.31 + index * 0.17) * influence * 0.012;
        const scatterX = hash(index, 61) + Math.sin(time * 0.035 + index * 0.23) * 0.030 + Math.cos(time * 0.019 + index * 0.41) * 0.018;
        const scatterY = hash(index, 67) + Math.cos(time * 0.031 + index * 0.29) * 0.030 + Math.sin(time * 0.021 + index * 0.37) * 0.018;
        const mixedX = scatterX * (1 - organized) + swirledX * organized;
        const mixedY = scatterY * (1 - organized) + swirledY * organized;

        return {
          x: mixedX * width,
          y: mixedY * height,
          alpha: bridge > 0.985 ? 0.12 + organized * 0.10 : 0.12 + organized * (0.12 + hash(index, 17) * 0.28) + influence * 0.18,
          size: bridge > 0.985 ? 0.9 + organized * 1.1 : 0.45 + hash(index, 19) * 1.10 + organized * 0.55 + influence * 0.75,
          hue: center.hue,
          influence: influence
        };
      }

      function drawGlow(ctx, x, y, radius, alpha, hue) {
        const gradient = ctx.createRadialGradient(x, y, 0, x, y, radius);
        gradient.addColorStop(0, "rgba(" + hue + "," + alpha + ")");
        gradient.addColorStop(0.45, "rgba(" + hue + "," + (alpha * 0.26) + ")");
        gradient.addColorStop(1, "rgba(" + hue + ",0)");
        ctx.fillStyle = gradient;
        ctx.beginPath();
        ctx.arc(x, y, radius, 0, Math.PI * 2);
        ctx.fill();
      }

      onPaint: {
        const ctx = getContext("2d");
        const time = saverWindow.phaseCounter / 60;
        const breath = (Math.sin(time * 0.55) + 1) / 2;
        const organized = organization(time);
        const points = [];

        ctx.clearRect(0, 0, width, height);

        const bg = ctx.createLinearGradient(0, 0, width, height);
        bg.addColorStop(0, "#040509");
        bg.addColorStop(0.42, "#090b12");
        bg.addColorStop(1, "#020306");
        ctx.fillStyle = bg;
        ctx.fillRect(0, 0, width, height);

        const inputX = (0.5 + Math.sin(time * 0.17) * 0.30 + Math.sin(time * 0.051) * 0.09) * width;
        const inputY = (0.5 + Math.cos(time * 0.14) * 0.27 + Math.sin(time * 0.073) * 0.08) * height;
        drawGlow(ctx, inputX, inputY, Math.min(width, height) * (0.18 + breath * 0.03), 0.025, "244,244,242");

        for (let c = 0; c < clusterSeeds.length; c += 1) {
          const center = cluster(c, time);
          ctx.save();
          ctx.translate(center.x * width, center.y * height);
          ctx.rotate(center.angle);
          ctx.scale(Math.max(1, width * center.rx * 4.0), Math.max(1, height * center.ry * 5.8));
          const halo = ctx.createRadialGradient(0, 0, 0, 0, 0, 1);
          halo.addColorStop(0, "rgba(" + center.hue + "," + ((0.034 + center.interpolation * 0.018) * organized) + ")");
          halo.addColorStop(0.62, "rgba(" + center.hue + "," + ((0.014 + breath * 0.006) * organized) + ")");
          halo.addColorStop(1, "rgba(" + center.hue + ",0)");
          ctx.fillStyle = halo;
          ctx.beginPath();
          ctx.arc(0, 0, 1, 0, Math.PI * 2);
          ctx.fill();
          ctx.restore();
        }

        for (let i = 0; i < particleCount; i += 1) {
          points.push(latentPoint(i, time));
        }

        ctx.lineCap = "round";
        for (let i = 0; i < particleCount; i += 13) {
          const point = points[i];
          const neighbor = points[(i + 5 + Math.floor(hash(i, 22) * 24)) % particleCount];
          const dx = point.x - neighbor.x;
          const dy = point.y - neighbor.y;
          const distance = Math.sqrt(dx * dx + dy * dy);
          if (organized > 0.35 && distance < Math.min(width, height) * 0.040) {
            ctx.strokeStyle = "rgba(" + point.hue + "," + (organized * Math.max(0, 0.035 - distance / Math.min(width, height) * 0.55)) + ")";
            ctx.lineWidth = 0.45 + point.influence * 0.35;
            ctx.beginPath();
            ctx.moveTo(point.x, point.y);
            ctx.lineTo(neighbor.x, neighbor.y);
            ctx.stroke();
          }
        }

        for (let i = 0; i < particleCount; i += 1) {
          const point = points[i];
          ctx.fillStyle = "rgba(" + point.hue + "," + point.alpha + ")";
          ctx.beginPath();
          ctx.arc(point.x, point.y, point.size, 0, Math.PI * 2);
          ctx.fill();

          if (point.influence > 0.72 && i % 23 === 0) {
            drawGlow(ctx, point.x, point.y, 11 + point.influence * 18, 0.035 + point.influence * 0.035, point.hue);
          }
        }
      }

      Component.onCompleted: requestPaint()
      onWidthChanged: requestPaint()
      onHeightChanged: requestPaint()
    }

    Repeater {
      model: root.burnInSaverTabItems()

      Rectangle {
        id: saverSystemCard

        required property var modelData
        required property int index

        readonly property real cardWidth: modelData.width || 520
        readonly property real cardHeight: modelData.height || 480
        readonly property real cardScale: Math.min(parent.width < 1700 ? 0.74 : 0.88, (parent.width - 96) / cardWidth, (parent.height - 96) / cardHeight)
        readonly property real travelX: Math.max(0, parent.width - cardWidth * cardScale - 96)
        readonly property real travelY: Math.max(0, parent.height - cardHeight * cardScale - 96)
        readonly property real angle: saverWindow.phaseCounter / (125 + index * 19) + index * 1.35
        readonly property int bodyWidth: Math.max(0, Math.round(cardWidth - 26))

        x: 48 + travelX * ((Math.sin(angle) + 1) / 2)
        y: 48 + travelY * ((Math.cos(angle * 0.83 + index) + 1) / 2)
        width: cardWidth
        height: cardHeight
        scale: cardScale
        transformOrigin: Item.TopLeft
        color: root.popupBackground
        opacity: 0.88
        border.width: 1
        border.color: root.barHighlight
        radius: 0
        clip: true

        Rectangle {
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: parent.top
          height: 2
          color: root.popupText
          opacity: 0.9
        }

        ColumnLayout {
          anchors.fill: parent
          anchors.margins: 13
          spacing: 10

          RowLayout {
            Layout.fillWidth: true

            BrutalText {
              text: saverSystemCard.modelData.icon + " " + saverSystemCard.modelData.label
              color: root.popupText
              font.pixelSize: 14
              font.weight: Font.DemiBold
              Layout.fillWidth: true
            }

            BrutalText {
              text: root.systemInfoStatus()
              color: root.statusColor(root.systemInfoSeverity(), root.barMutedText)
              font.weight: Font.DemiBold
            }
          }

          RowLayout {
            Layout.fillWidth: true
            spacing: 6

            Repeater {
              model: root.burnInSaverTabItems()

              Rectangle {
                required property var modelData
                required property int index

                Layout.fillWidth: true
                implicitHeight: 5
                color: modelData.key === saverSystemCard.modelData.key ? root.popupText : root.barHighlight
                opacity: modelData.key === saverSystemCard.modelData.key ? 0.92 : 0.72
                radius: 0
              }
            }
          }

          Rectangle {
            Layout.fillWidth: true
            implicitHeight: 1
            color: root.barHighlight
            opacity: 0.8
          }

          ScrollView {
            clip: true
            Layout.fillWidth: true
            Layout.fillHeight: true

            SystemInfoTabBody {
              tab: saverSystemCard.modelData.key
              contentWidth: saverSystemCard.bodyWidth
              maxVolumeHeight: Math.max(240, saverSystemCard.cardHeight - 118)
              width: saverSystemCard.bodyWidth
            }
          }
        }
      }
    }

    MouseArea {
      anchors.fill: parent
      hoverEnabled: true
      acceptedButtons: Qt.AllButtons
      propagateComposedEvents: true
      onEntered: root.markOutputActive(modelData.name)
      onPositionChanged: {
        if (containsMouse) {
          root.markOutputActive(modelData.name);
        }
      }
      onPressed: mouse => {
        root.markOutputActive(modelData.name);
        mouse.accepted = false;
      }
      onWheel: wheel => {
        root.markOutputActive(modelData.name);
        wheel.accepted = false;
      }
    }
  }

  component NotificationToastCard: Rectangle {
    id: notificationToastCard

    required property var entry
    readonly property var notification: entry.notification
    readonly property real remainingFraction: Math.max(0, Math.min(1, (entry.expiresAt - root.notificationToastNowMs) / root.notificationToastTimeoutMs))

    color: root.popupBackground
    border.width: 1
    border.color: notification.urgency === NotificationUrgency.Critical ? root.urgent : root.barHighlight
    radius: 0
    implicitHeight: notificationToastContent.implicitHeight + 22

    RowLayout {
      id: notificationToastContent

      anchors.fill: parent
      anchors.margins: 11
      spacing: 10

      Item {
        Layout.preferredWidth: 36
        Layout.preferredHeight: 36
        Layout.alignment: Qt.AlignTop

        IconImage {
          id: notificationToastIcon

          anchors.fill: parent
          source: notificationToastCard.notification.image || (notificationToastCard.notification.appIcon ? Quickshell.iconPath(notificationToastCard.notification.appIcon, "dialog-information") : "")
        }

        BrutalText {
          anchors.centerIn: parent
          visible: notificationToastIcon.status === Image.Null || notificationToastIcon.status === Image.Error
          text: "󰂚"
          color: root.popupText
          font.pixelSize: 22
        }
      }

      ColumnLayout {
        Layout.fillWidth: true
        spacing: 4

        RowLayout {
          Layout.fillWidth: true
          spacing: 8

          BrutalText {
            text: notificationToastCard.notification.appName || "Notification"
            color: root.barMutedText
            font.pixelSize: 10
            Layout.fillWidth: true
            elide: Text.ElideRight
          }

          BrutalText {
            text: "×"
            color: root.popupText
            font.pixelSize: 15
            font.weight: Font.DemiBold

            MouseArea {
              anchors.fill: parent
              anchors.margins: -6
              onClicked: notificationToastCard.notification.dismiss()
            }
          }
        }

        BrutalText {
          text: notificationToastCard.notification.summary || ""
          color: root.popupText
          font.pixelSize: 12
          font.weight: Font.DemiBold
          Layout.fillWidth: true
          elide: Text.ElideRight
        }

        Text {
          text: notificationToastCard.notification.body || ""
          color: root.barMutedText
          font.family: "Inter"
          font.pixelSize: 11
          wrapMode: Text.Wrap
          maximumLineCount: 4
          elide: Text.ElideRight
          visible: text !== ""
          Layout.fillWidth: true
        }

        RowLayout {
          visible: notificationToastCard.notification.actions && notificationToastCard.notification.actions.length > 0
          spacing: 6

          Repeater {
            model: notificationToastCard.notification.actions || []

            Rectangle {
              id: toastAction

              required property var modelData

              color: "transparent"
              border.color: root.barHighlight
              border.width: 1
              radius: 0
              implicitWidth: Math.min(150, toastActionLabel.implicitWidth + 18)
              implicitHeight: 22

              BrutalText {
                id: toastActionLabel

                anchors.fill: parent
                anchors.leftMargin: 9
                anchors.rightMargin: 9
                text: toastAction.modelData.text
                color: root.popupText
                font.pixelSize: 10
                font.weight: Font.DemiBold
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
              }

              MouseArea {
                anchors.fill: parent
                onClicked: toastAction.modelData.invoke()
              }
            }
          }
        }
      }
    }

    Rectangle {
      anchors.left: parent.left
      anchors.bottom: parent.bottom
      width: parent.width * notificationToastCard.remainingFraction
      height: 2
      color: notificationToastCard.notification.urgency === NotificationUrgency.Critical ? root.urgent : root.popupText
      opacity: 0.9
    }
  }

  Variants {
    model: Quickshell.screens

    PanelWindow {
      id: barWindow
      objectName: "bar-" + modelData.name

      required property var modelData

      readonly property var popupState: ({
        "system": visible && systemInfoWidget.open,
        "processes": visible && systemInfoWidget.open && root.systemInfoTab === "processes",
        "clock": visible && clockWidget.open,
        "volume": visible && volumeWidget.open && root.volume.ready,
        "microphone": visible && microphoneWidget.open && root.microphone.ready,
        "workspace": visible && workspaceWidget.open && workspaceWidget.hoveredWorkspace !== null
      })
      onPopupStateChanged: popupActivity.update(modelData.name, popupState)
      Component.onCompleted: popupActivity.update(modelData.name, popupState)
      Component.onDestruction: popupActivity.remove(modelData.name)

      screen: modelData
      visible: !root.outputBurnInSaverActive(modelData.name)
      implicitHeight: 34

      IdleInhibitor {
        window: barWindow
        enabled: keepAwake.enabled
      }

      anchors {
        top: true
        left: true
        right: true
      }

      Rectangle {
        anchors.fill: parent
        color: root.barBackground
        border.width: 0

        Rectangle {
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: parent.top
          height: 1
          color: root.barHighlight
          opacity: 0.55
        }

        Rectangle {
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.bottom: parent.bottom
          height: 1
          color: root.barShadow
          opacity: 0.75
        }

        Item {
          anchors.fill: parent
          anchors.leftMargin: 10
          anchors.rightMargin: 10

          RowLayout {
            id: leftItems
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8

            PowerWidget {
              id: powerWidget
              objectName: "powerWidget"

              onEntered: closePowerPopup.stop()
              onExited: closePowerPopup.restart()
            }
            LauncherWidget {}
            TrayWidget {
              parentWindow: barWindow
            }
            ColumnWidget {}
            RingWidget {}
            MediaWidget {
              id: mediaWidget
              objectName: "mediaWidget"

              onEntered: closeMediaPopup.stop()
              onExited: closeMediaPopup.restart()
            }
          }

          // focused window title, in the room left of the workspaces
          BrutalText {
            anchors.right: workspaceWidget.left
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(0, Math.min(implicitWidth, 320, workspaceWidget.x - leftItems.width - 24))
            elide: Text.ElideRight
            color: root.barMutedText
            text: root.focusedWindow && root.focusedOutputOfWindow === modelData.name
              ? root.focusedWindow.title || root.focusedWindow.app_id || "" : ""
          }

          WorkspaceWidget {
            id: workspaceWidget
            objectName: "workspaceWidget"

            outputName: modelData.name
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.verticalCenter: parent.verticalCenter

            onEntered: closeWorkspacePreview.stop()
            onExited: closeWorkspacePreview.restart()
          }

          RowLayout {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8

            HungWidget {}
            SystemInfoWidget {
              id: systemInfoWidget
              objectName: "systemInfoWidget"

              onEntered: closeSystemPopup.stop()
              onExited: closeSystemPopup.restart()
            }
            NotificationWidget {
              id: notificationWidget
              objectName: "notificationWidget"

              onEntered: closeNotificationPopup.stop()
              onExited: closeNotificationPopup.restart()
            }
            ClipboardWidget {}
            KeyboardWidget {}
            DisplayWidget {
              id: displayWidget
              objectName: "displayWidget"
              onEntered: closeDisplayPopup.stop()
              onExited: closeDisplayPopup.restart()
            }
            VolumeWidget {
              id: volumeWidget
              objectName: "volumeWidget"

              onEntered: closeVolumePopup.stop()
              onExited: closeVolumePopup.restart()
            }
            MicrophoneWidget {
              id: microphoneWidget
              objectName: "microphoneWidget"

              onEntered: closeMicrophonePopup.stop()
              onExited: closeMicrophonePopup.restart()
            }
            BatteryWidget {}
            ClockWidget {
              id: clockWidget
              objectName: "clockWidget"

              onEntered: closeClockPopup.stop()
              onExited: closeClockPopup.restart()
            }
          }
        }
      }

      Timer {
        id: closeWorkspacePreview

        interval: 180
        onTriggered: workspaceWidget.open = false
      }

      Timer {
        id: closeSystemPopup

        interval: 180
        onTriggered: systemInfoWidget.open = false
      }

      Timer {
        id: closeClockPopup

        interval: 180
        onTriggered: clockWidget.open = false
      }

      Timer {
        id: closeMediaPopup

        interval: 180
        onTriggered: mediaWidget.open = false
      }

      Timer {
        id: closeNotificationPopup

        interval: 180
        onTriggered: notificationWidget.open = false
      }

      Timer {
        id: closeDisplayPopup
        interval: 180
        onTriggered: {
          if (displayPopupLoader.item && displayPopupLoader.item.dragging) return;
          displayWidget.open = false;
        }
      }

      Connections {
        target: root
        function onDisplayPopupRequested(outputName) {
          closeDisplayPopup.stop();
          displayWidget.open = outputName === modelData.name && !displayWidget.open;
        }
      }

      LazyLoader {
        id: displayPopupLoader
        objectName: "displayPopupLoader"
        active: barWindow.visible && displayWidget.open

        DisplayPopup {
          visible: displayWidget.open
          anchor.item: displayWidget
          service: displayService
          layoutService: displayLayoutService
          backgroundColor: root.popupBackground
          textColor: root.popupText
          mutedColor: root.barMutedText
          highlightColor: root.barHighlight
          shadowColor: root.barShadow
          onEntered: closeDisplayPopup.stop()
          onExited: closeDisplayPopup.restart()
        }
      }

      Timer {
        id: closeVolumePopup

        interval: 180
        onTriggered: volumeWidget.open = false
      }

      Timer {
        id: closeMicrophonePopup

        interval: 180
        onTriggered: microphoneWidget.open = false
      }

      Timer {
        id: closePowerPopup

        interval: 180
        onTriggered: powerWidget.open = false
      }

      Connections {
        target: powerService
        function onFinished(action, success) {
          if (success) powerWidget.open = false;
        }
      }

      LazyLoader {
        objectName: "workspacePopupLoader"
        active: barWindow.visible && workspaceWidget.open && workspaceWidget.hoveredWorkspace !== null

        PopupWindow {
          visible: workspaceWidget.open && workspaceWidget.hoveredWorkspace !== null
          anchor.item: workspaceWidget
          anchor.edges: Edges.Bottom
          anchor.gravity: Edges.Bottom
          anchor.margins.top: 6
          color: "transparent"
          implicitWidth: workspacePreviewFrame.implicitWidth + 10
          implicitHeight: workspacePreviewFrame.implicitHeight + 10
          onVisibleChanged: if (visible) anchor.updateAnchor()

          Rectangle {
            x: 2
            y: 3
            width: workspacePreviewFrame.width
            height: workspacePreviewFrame.height
            color: root.barShadow
            opacity: 0.42
            radius: 0
          }

          Rectangle {
            id: workspacePreviewFrame

            color: root.popupBackground
            border.width: 0
            radius: 0
            implicitWidth: 294
            implicitHeight: workspacePreviewContent.implicitHeight + 24

            ColumnLayout {
              id: workspacePreviewContent

              anchors.fill: parent
              anchors.margins: 13
              spacing: 7

              RowLayout {
                Layout.fillWidth: true

                BrutalText {
                  text: root.workspacePreviewTitle(workspaceWidget.hoveredWorkspace)
                  color: root.popupText
                  font.pixelSize: 14
                  font.weight: Font.DemiBold
                  Layout.fillWidth: true
                }

                BrutalText {
                  text: root.workspacePreviewSubtitle(workspaceWidget.hoveredWorkspace)
                  color: root.barMutedText
                }
              }

              Rectangle {
                color: "#111214"
                border.color: root.barHighlight
                border.width: 1
                radius: 0
                clip: true
                Layout.fillWidth: true
                Layout.preferredHeight: 150

                Image {
                  id: workspacePreviewImage

                  anchors.fill: parent
                  anchors.margins: 1
                  source: root.workspaceThumbnailSource(workspaceWidget.hoveredWorkspace)
                  fillMode: Image.PreserveAspectCrop
                  asynchronous: true
                  cache: false
                }

                Text {
                  anchors.centerIn: parent
                  width: parent.width - 22
                  visible: workspacePreviewImage.status !== Image.Ready
                  text: root.workspacePreviewWindows(workspaceWidget.hoveredWorkspace)
                  color: root.barMutedText
                  font.family: "Inter"
                  font.pixelSize: 12
                  wrapMode: Text.Wrap
                  horizontalAlignment: Text.AlignHCenter
                }
              }
            }

            MouseArea {
              anchors.fill: parent
              hoverEnabled: true
              acceptedButtons: Qt.NoButton
              onEntered: {
                closeWorkspacePreview.stop();
                workspaceWidget.open = true;
              }
              onExited: closeWorkspacePreview.restart()
            }
          }
        }
      }

      LazyLoader {
        objectName: "systemPopupLoader"
        active: barWindow.visible && systemInfoWidget.open

        PopupWindow {
          visible: systemInfoWidget.open
          anchor.item: systemInfoWidget
          anchor.edges: Edges.Bottom | Edges.Right
          anchor.gravity: Edges.Bottom | Edges.Left
          anchor.margins.top: 6
          color: "transparent"
          implicitWidth: systemPopupFrame.implicitWidth + 10
          implicitHeight: systemPopupFrame.implicitHeight + 10
          onVisibleChanged: {
            if (visible) {
              anchor.updateAnchor();
            }
          }

          Rectangle {
            x: 2
            y: 3
            width: systemPopupFrame.width
            height: systemPopupFrame.height
            color: root.barShadow
            opacity: 0.42
            radius: 0
          }

          Rectangle {
            id: systemPopupFrame

            color: root.popupBackground
            border.width: 0
            radius: 0
            implicitWidth: 462
            implicitHeight: systemPopupContent.implicitHeight + 24

            ColumnLayout {
              id: systemPopupContent

              anchors.fill: parent
              anchors.margins: 13
              spacing: 10
              width: 436

              RowLayout {
                Layout.fillWidth: true

                BrutalText {
                  text: "󰍛 System"
                  color: root.popupText
                  font.pixelSize: 14
                  font.weight: Font.DemiBold
                  Layout.fillWidth: true
                }

                BrutalText {
                  text: root.systemInfoStatus()
                  color: root.statusColor(root.systemInfoSeverity(), root.barMutedText)
                  font.weight: Font.DemiBold
                }
              }

              RowLayout {
                Layout.fillWidth: true
                spacing: 6

                SystemTabButton { label: "Overview"; tab: "overview" }
                SystemTabButton { label: "GPU"; tab: "gpu" }
                SystemTabButton { label: "I/O"; tab: "io" }
                SystemTabButton { label: "Pools"; tab: "zfs" }
                SystemTabButton { label: "Volumes"; tab: "disks" }
                SystemTabButton { label: "Processes"; tab: "processes" }
              }

              Rectangle {
                Layout.fillWidth: true
                implicitHeight: 1
                color: root.barHighlight
                opacity: 0.8
              }

              ProcessPanel {
                objectName: "processPanel"
                visible: root.systemInfoTab === "processes"
                Layout.fillWidth: true
                service: processService
                sort: root.processSort
                textColor: root.popupText
                mutedColor: root.barMutedText
                highlightColor: root.barHighlight
                hoverColor: root.barHover
                errorColor: root.urgent
                onSortRequested: value => root.selectProcessSort(value)
              }

              ColumnLayout {
                visible: root.systemInfoTab === "overview"
                Layout.fillWidth: true
                spacing: 9

                GridLayout {
                  Layout.fillWidth: true
                  columns: 2
                  columnSpacing: 8
                  rowSpacing: 8

                  SystemMetricTile {
                    icon: ""
                    label: "CPU"
                    value: root.cpuPercent() + "%"
                    percent: root.cpuPercent()
                    detail: root.metrics.cpuModel || "CPU model unavailable"
                    severity: SystemStatus.severity("cpu", percent)
                  }

                  SystemMetricTile {
                    icon: ""
                    label: "Memory"
                    value: root.memoryPressurePercent() + "%"
                    percent: root.memoryPressurePercent()
                    detail: root.memoryAvailableDetail()
                    severity: SystemStatus.severity("memory", percent)
                  }

                  SystemMetricTile {
                    icon: ""
                    label: "Temperature"
                    value: root.temperatureValue() !== null ? root.temperatureValue() + "°C" : "--"
                    percent: root.cpuTemperaturePercent()
                    detail: root.temperatureDetail()
                    severity: SystemStatus.severity("temperature", root.temperatureValue())
                  }

                  SystemMetricTile {
                    icon: "󰢮"
                    label: "GPU"
                    value: root.topGpu() ? root.gpuPercent(root.topGpu()) + "%" : "--"
                    percent: root.topGpu() ? root.gpuPercent(root.topGpu()) : 0
                    detail: root.topGpu() ? String(root.topGpu().name || root.topGpu().vendor || "GPU") : "GPU unavailable"
                    severity: SystemStatus.severity("gpu", percent)
                  }

                  SystemMetricTile {
                    icon: "󰋊"
                    label: "Volume Pressure"
                    value: root.diskPressure() + "%"
                    percent: root.diskPressure()
                    detail: root.diskPressureText()
                    severity: SystemStatus.severity("volume", percent)
                  }

                  SystemMetricTile {
                    icon: "󰓅"
                    label: "Disk I/O"
                    value: root.diskIoBusyPercent() + "%"
                    percent: root.diskIoBusyPercent()
                    detail: root.diskIoText()
                    severity: SystemStatus.severity("diskIo", percent)
                  }
                }

                BrutalText {
                  text: "Per-Core CPU"
                  color: root.barMutedText
                  font.pixelSize: 11
                  font.weight: Font.DemiBold
                }

                GridLayout {
                  Layout.fillWidth: true
                  columns: 2
                  columnSpacing: 8
                  rowSpacing: 6

                  Repeater {
                    model: root.cpuCoreItems()

                    SystemCoreRow {
                      required property var modelData

                      core: modelData
                    }
                  }
                }

                SystemDetailRow {
                  title: "Pool health"
                  value: root.zfsHealthText()
                  detail: root.zfsSnapshotText()
                  severity: root.zfsUnhealthy() ? 2 : 0
                }

                SystemDetailRow {
                  title: root.topDisk() ? root.shortenMountpoint(root.topDisk().mountpoint) : "Volume"
                  value: root.topDisk() ? root.formatGiB(root.topDisk().availableMiB) + " free" : "unavailable"
                  detail: root.topDisk() ? root.formatGiB(root.topDisk().usedMiB) + " used of " + root.formatGiB(root.topDisk().sizeMiB) : ""
                  percent: root.topDisk() ? Math.round(parseFloat(root.topDisk().percent) || 0) : -1
                  severity: SystemStatus.severity("volume", percent)
                }
              }

              ColumnLayout {
                visible: root.systemInfoTab === "gpu"
                Layout.fillWidth: true
                spacing: 8

                Repeater {
                  model: root.gpuItems()

                  ColumnLayout {
                    id: gpuGroup

                    required property var modelData

                    Layout.fillWidth: true
                    spacing: 7

                    SystemDetailRow {
                      title: String(gpuGroup.modelData.name || gpuGroup.modelData.vendor || "GPU")
                      value: root.gpuPercent(gpuGroup.modelData) + "%"
                      detail: root.gpuDetailText(gpuGroup.modelData)
                      percent: root.gpuPercent(gpuGroup.modelData)
                      severity: SystemStatus.severity("gpu", percent)
                    }

                    SystemDetailRow {
                      title: "VRAM"
                      value: root.gpuMemoryPercent(gpuGroup.modelData) + "%"
                      detail: root.gpuMemoryText(gpuGroup.modelData)
                      percent: root.gpuMemoryPercent(gpuGroup.modelData)
                      severity: SystemStatus.severity("vram", percent)
                    }

                    SystemDetailRow {
                      title: "GPU temperature"
                      value: root.gpuTemperatureValue(gpuGroup.modelData) !== null ? root.gpuTemperatureValue(gpuGroup.modelData) + "°C" : "--"
                      detail: root.gpuPowerText(gpuGroup.modelData)
                      percent: root.gpuTemperatureValue(gpuGroup.modelData) !== null ? Math.min(100, root.gpuTemperatureValue(gpuGroup.modelData) * 100 / SystemStatus.thresholds.temperature.critical) : -1
                      severity: SystemStatus.severity("temperature", root.gpuTemperatureValue(gpuGroup.modelData))
                    }
                  }
                }

                BrutalText {
                  visible: root.gpuItems().length === 0
                  text: "GPU unavailable"
                  color: root.barMutedText
                  Layout.alignment: Qt.AlignHCenter
                }
              }

              ColumnLayout {
                visible: root.systemInfoTab === "io"
                Layout.fillWidth: true
                spacing: 8

                SystemDetailRow {
                  title: "Total disk I/O"
                  value: root.diskIoBusyPercent() + "%"
                  detail: root.diskIoText()
                  percent: root.diskIoItems().length > 0 ? root.diskIoBusyPercent() : -1
                  severity: SystemStatus.severity("diskIo", percent)
                }

                Repeater {
                  model: root.diskIoItems()

                  SystemDetailRow {
                    required property var modelData

                    title: modelData.name || "--"
                    value: Math.round(parseFloat(modelData.busyPercent) || 0) + "%"
                    detail: root.diskIoDetailText(modelData)
                    percent: Math.round(parseFloat(modelData.busyPercent) || 0)
                    severity: SystemStatus.severity("diskIo", percent)
                  }
                }

                BrutalText {
                  visible: root.diskIoItems().length === 0
                  text: "Disk I/O unavailable"
                  color: root.barMutedText
                  Layout.alignment: Qt.AlignHCenter
                }
              }

              ColumnLayout {
                visible: root.systemInfoTab === "zfs"
                Layout.fillWidth: true
                spacing: 8

                BrutalText {
                  text: root.zfsHealthText()
                  color: root.zfsUnhealthy() ? root.urgent : root.popupText
                  font.weight: Font.DemiBold
                  Layout.fillWidth: true
                  wrapMode: Text.WordWrap
                }

                Repeater {
                  model: root.zfsPoolItems()

                  SystemDetailRow {
                    required property var modelData

                    title: modelData.name || "--"
                    value: modelData.health || "--"
                    detail: root.formatGiB(modelData.allocatedMiB) + " used  " + root.formatGiB(modelData.freeMiB) + " free  " + Math.round(parseFloat(modelData.fragmentationPercent) || 0) + "% frag"
                    percent: Math.round(parseFloat(modelData.capacityPercent) || 0)
                    severity: Math.max(SystemStatus.healthSeverity(modelData.health), SystemStatus.severity("pool", percent))
                  }
                }

                BrutalText {
                  text: root.zfsSnapshotText()
                  color: root.barMutedText
                }

                Rectangle {
                  Layout.fillWidth: true
                  implicitHeight: 1
                  color: root.barHighlight
                  opacity: 0.7
                }

                Repeater {
                  model: root.zfsScanItems()

                  SystemDetailRow {
                    required property var modelData

                    title: modelData.pool || "--"
                    value: "Scrub"
                    detail: modelData.summary || "No scrub data"
                  }
                }
              }

              ColumnLayout {
                visible: root.systemInfoTab === "disks"
                Layout.fillWidth: true
                spacing: 8

                ScrollView {
                  clip: true
                  Layout.fillWidth: true
                  Layout.preferredHeight: Math.min(420, diskListContent.implicitHeight)

                  ColumnLayout {
                    id: diskListContent

                    width: 436
                    spacing: 7

                    Repeater {
                      model: root.diskItems()

                      SystemDetailRow {
                        required property var modelData

                        title: root.shortenMountpoint(modelData.mountpoint)
                        value: Math.round(parseFloat(modelData.percent) || 0) + "%"
                        detail: root.formatGiB(modelData.usedMiB) + " used  " + root.formatGiB(modelData.availableMiB) + " free  " + root.diskLimitText(modelData)
                        percent: Math.round(parseFloat(modelData.percent) || 0)
                        severity: SystemStatus.severity("volume", percent)
                      }
                    }

                    BrutalText {
                      visible: root.diskItems().length === 0
                      text: "Volumes unavailable"
                      color: root.barMutedText
                      Layout.alignment: Qt.AlignHCenter
                    }
                  }
                }
              }
            }

            HoverHandler {
              onHoveredChanged: {
                if (hovered) {
                  closeSystemPopup.stop();
                  systemInfoWidget.open = true;
                  root.refreshMetrics(true);
                } else {
                  closeSystemPopup.restart();
                }
              }
            }
          }
        }
      }

      LazyLoader {
        objectName: "mediaPopupLoader"
        active: barWindow.visible && mediaWidget.open && root.media.ready

        PopupWindow {
          visible: mediaWidget.open && root.media.ready
          anchor.item: mediaWidget
          anchor.edges: Edges.Bottom | Edges.Right
          anchor.gravity: Edges.Bottom | Edges.Left
          anchor.margins.top: 6
          color: "transparent"
          implicitWidth: mediaPopupFrame.implicitWidth + 10
          implicitHeight: mediaPopupFrame.implicitHeight + 10
          onVisibleChanged: if (visible) anchor.updateAnchor()

          Rectangle {
            x: 2
            y: 3
            width: mediaPopupFrame.width
            height: mediaPopupFrame.height
            color: root.barShadow
            opacity: 0.42
            radius: 0
          }

          Rectangle {
            id: mediaPopupFrame

            color: root.popupBackground
            border.width: 0
            radius: 0
            implicitWidth: mediaPopupContent.implicitWidth + 26
            implicitHeight: mediaPopupContent.implicitHeight + 24

            ColumnLayout {
              id: mediaPopupContent

              anchors.fill: parent
              anchors.margins: 13
              spacing: 7

              BrutalText { text: "󰝚 Media"; color: root.popupText; font.pixelSize: 14; font.weight: Font.DemiBold }
              BrutalText { text: root.mediaTitle(); color: root.popupText }
              BrutalText { text: (root.media.album || root.media.player || ""); color: root.barMutedText; visible: text !== "" }
              BrutalText { text: root.media.status || ""; color: root.barMutedText }
            }

            MouseArea {
              anchors.fill: parent
              hoverEnabled: true
              acceptedButtons: Qt.NoButton
              onEntered: {
                closeMediaPopup.stop();
                mediaWidget.open = true;
              }
              onExited: closeMediaPopup.restart()
            }
          }
        }
      }

      LazyLoader {
        objectName: "volumePopupLoader"
        active: barWindow.visible && volumeWidget.open && root.volume.ready

        PopupWindow {
          id: volumePopup
          property bool layoutReady: false
          // Polish bound device rows before the native popup's first frame.
          Timer {
            interval: 16
            running: audioService.mixerReady && !volumePopup.layoutReady
            onTriggered: volumePopup.layoutReady = true
          }
          visible: volumeWidget.open && root.volume.ready && layoutReady
          anchor.item: volumeWidget
          anchor.edges: Edges.Bottom | Edges.Right
          anchor.gravity: Edges.Bottom | Edges.Left
          anchor.margins.top: 6
          color: "transparent"
          implicitWidth: volumePopupFrame.implicitWidth + 10
          implicitHeight: volumePopupFrame.implicitHeight + 10
          onVisibleChanged: if (visible) anchor.updateAnchor()

          Rectangle {
            x: 2
            y: 3
            width: volumePopupFrame.width
            height: volumePopupFrame.height
            color: root.barShadow
            opacity: 0.42
            radius: 0
          }

          Rectangle {
            id: volumePopupFrame

            color: root.popupBackground
            border.width: 0
            radius: 0
            implicitWidth: 360
            implicitHeight: volumePopupContent.implicitHeight + 24

            ColumnLayout {
              id: volumePopupContent

              anchors.fill: parent
              anchors.margins: 13
              spacing: 10

              RowLayout {
                Layout.fillWidth: true

                BrutalText {
                  text: " Mixer"
                  color: root.popupText
                  font.pixelSize: 14
                  font.weight: Font.DemiBold
                  Layout.fillWidth: true
                }

                BrutalText {
                  text: root.volumeText()
                  color: root.barMutedText
                }
              }

              ColumnLayout {
                Layout.fillWidth: true
                spacing: 9

                BrutalText {
                  text: "Outputs"
                  color: root.barMutedText
                  font.pixelSize: 11
                  font.weight: Font.DemiBold
                }

                Repeater {
                  model: root.mixerItems("sink")

                  MixerRow {
                    required property var modelData

                    item: modelData
                    canDefault: true
                  }
                }
              }

              ColumnLayout {
                visible: audioShare.available
                Layout.fillWidth: true
                spacing: 6
                RowLayout {
                  Layout.fillWidth: true
                  BrutalText {
                    text: "Share audio with " + audioShare.peer
                    color: root.popupText
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                  }
                  Switch {
                    id: sharingSwitch
                    checked: audioShare.enabled
                    enabled: !audioShare.pending || audioShare.enabled
                    onClicked: audioShare.setEnabled(checked)
                    padding: 0
                    implicitWidth: 32
                    implicitHeight: 18
                    indicator: Rectangle {
                      implicitWidth: 32
                      implicitHeight: 18
                      color: sharingSwitch.checked ? root.popupText : root.barHighlight
                      opacity: sharingSwitch.enabled ? 1 : 0.45
                      Rectangle {
                        x: sharingSwitch.checked ? parent.width - width - 3 : 3
                        y: 3
                        width: 12
                        height: 12
                        color: sharingSwitch.checked ? root.popupBackground : root.popupText
                      }
                    }
                  }
                }
                BrutalText {
                  visible: audioShare.pending || audioShare.error !== ""
                  text: audioShare.error || (audioShare.enabled ? "Connecting..." : "Disconnecting...")
                  color: root.barMutedText
                  wrapMode: Text.Wrap
                  Layout.fillWidth: true
                }
              }

              Rectangle {
                Layout.fillWidth: true
                implicitHeight: 1
                color: root.barHighlight
                opacity: 0.7
              }

              ColumnLayout {
                Layout.fillWidth: true
                spacing: 9

                BrutalText {
                  text: "Apps"
                  color: root.barMutedText
                  font.pixelSize: 11
                  font.weight: Font.DemiBold
                }

                Repeater {
                  objectName: "playbackApps"
                  model: root.mixerItems("stream")

                  MixerRow {
                    required property var modelData

                    item: modelData
                  }
                }

                BrutalText {
                  visible: root.mixerItems("stream").length === 0
                  text: "No active app audio"
                  color: root.barMutedText
                }
              }
            }

            MouseArea {
              anchors.fill: parent
              hoverEnabled: true
              acceptedButtons: Qt.NoButton
              onEntered: {
                closeVolumePopup.stop();
                volumeWidget.open = true;
              }
              onExited: closeVolumePopup.restart()
            }
          }
        }
      }

      LazyLoader {
        objectName: "notificationPopupLoader"
        active: barWindow.visible && notificationWidget.open

        PopupWindow {
          id: notificationPopup
          property bool layoutReady: false
          Timer {
            interval: 16
            running: !notificationPopup.layoutReady
            onTriggered: {
              notificationListView.forceLayout();
              notificationPopup.layoutReady = true;
            }
          }
          visible: notificationWidget.open && layoutReady
          anchor.item: notificationWidget
          anchor.edges: Edges.Bottom | Edges.Right
          anchor.gravity: Edges.Bottom | Edges.Left
          anchor.margins.top: 6
          color: "transparent"
          implicitWidth: notificationPopupFrame.implicitWidth + 10
          implicitHeight: notificationPopupFrame.implicitHeight + 10
          onVisibleChanged: if (visible) anchor.updateAnchor()

          Rectangle {
            x: 2
            y: 3
            width: notificationPopupFrame.width
            height: notificationPopupFrame.height
            color: root.barShadow
            opacity: 0.42
            radius: 0
          }

          Rectangle {
            id: notificationPopupFrame

            color: root.popupBackground
            border.width: 0
            radius: 0
            implicitWidth: 382
            implicitHeight: notificationPopupContent.implicitHeight + 24

            ColumnLayout {
              id: notificationPopupContent

              anchors.fill: parent
              anchors.margins: 13
              spacing: 7

              RowLayout {
                Layout.fillWidth: true

                BrutalText {
                  text: "󰂚 Notifications"
                  color: root.popupText
                  font.pixelSize: 14
                  font.weight: Font.DemiBold
                  Layout.fillWidth: true
                }

                BrutalText {
                  text: notificationDismissQueue.busy ? "Clearing…" : root.notificationsDnd ? "DND" : root.notificationCount() + " active"
                  color: root.barMutedText
                }
              }

              RowLayout {
                Layout.fillWidth: true
                spacing: 6

                Rectangle {
                  color: root.notificationsDnd ? root.popupText : "transparent"
                  border.color: root.barHighlight
                  border.width: 1
                  radius: 0
                  implicitWidth: 74
                  implicitHeight: 24

                  BrutalText {
                    anchors.centerIn: parent
                    text: "DND"
                    color: root.notificationsDnd ? root.popupBackground : root.popupText
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                  }

                  MouseArea {
                    anchors.fill: parent
                    onClicked: root.notificationsDnd = !root.notificationsDnd
                  }
                }

                Rectangle {
                  color: "transparent"
                  border.color: root.barHighlight
                  border.width: 1
                  radius: 0
                  implicitWidth: 86
                  implicitHeight: 24

                  BrutalText {
                    anchors.centerIn: parent
                    text: "Clear all"
                    color: root.popupText
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                  }

                  MouseArea {
                    anchors.fill: parent
                    enabled: !notificationDismissQueue.busy
                    onClicked: root.dismissVisibleNotifications()
                  }
                }
              }

              Rectangle {
                color: root.barHighlight
                opacity: 0.8
                implicitHeight: 1
                Layout.fillWidth: true
              }

              ScrollView {
                clip: true
                Layout.fillWidth: true
                // Keep the native popup size stable during bulk dismissal and new arrivals.
                Layout.preferredHeight: 360

                ListView {
                  id: notificationListView
                  objectName: "notificationListView"

                  model: root.notificationVisibleList()
                  clip: true
                  spacing: 7

                  BrutalText {
                    parent: notificationListView
                    anchors.centerIn: parent
                    text: "No notifications"
                    color: root.barMutedText
                    visible: root.notificationCount() === 0 && !notificationDismissQueue.busy
                  }

                  delegate: Rectangle {
                    id: notificationCard

                    required property var modelData

                    color: "#1d1e21"
                    border.color: modelData.urgency === NotificationUrgency.Critical ? root.urgent : root.barHighlight
                    border.width: 1
                    radius: 0
                    width: ListView.view.width
                    height: implicitHeight
                    implicitHeight: notificationRowContent.implicitHeight + 20

                    ColumnLayout {
                      id: notificationRowContent

                      anchors.fill: parent
                      anchors.margins: 10
                      spacing: 5

                      RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        BrutalText {
                          text: notificationCard.modelData.appName || "Notification"
                          color: root.barMutedText
                          font.pixelSize: 10
                          Layout.fillWidth: true
                          elide: Text.ElideRight
                        }

                        BrutalText {
                          text: "×"
                          color: root.popupText
                          font.pixelSize: 14
                          font.weight: Font.DemiBold

                          MouseArea {
                            anchors.fill: parent
                            onClicked: notificationCard.modelData.dismiss()
                          }
                        }
                      }

                      BrutalText {
                        text: notificationCard.modelData.summary || ""
                        color: root.popupText
                        font.pixelSize: 12
                        font.weight: Font.DemiBold
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                      }

                      Text {
                        text: notificationCard.modelData.body || ""
                        color: root.barMutedText
                        font.family: "Inter"
                        font.pixelSize: 11
                        wrapMode: Text.Wrap
                        visible: text !== ""
                        Layout.fillWidth: true
                      }

                      RowLayout {
                        visible: notificationCard.modelData.actions && notificationCard.modelData.actions.length > 0
                        spacing: 6

                        Repeater {
                          model: notificationCard.modelData.actions || []

                          Rectangle {
                            id: notificationAction

                            required property var modelData

                            color: "transparent"
                            border.color: root.barHighlight
                            border.width: 1
                            radius: 0
                            implicitWidth: actionLabel.implicitWidth + 18
                            implicitHeight: 22

                            BrutalText {
                              id: actionLabel

                              anchors.centerIn: parent
                              text: notificationAction.modelData.text
                              color: root.popupText
                              font.pixelSize: 10
                              font.weight: Font.DemiBold
                            }

                            MouseArea {
                              anchors.fill: parent
                              onClicked: notificationAction.modelData.invoke()
                            }
                          }
                        }
                      }
                    }
                  }
                }
              }
            }

            MouseArea {
              anchors.fill: parent
              hoverEnabled: true
              acceptedButtons: Qt.NoButton
              onEntered: {
                closeNotificationPopup.stop();
                notificationWidget.open = true;
              }
              onExited: closeNotificationPopup.restart()
            }
          }
        }
      }

      LazyLoader {
        objectName: "microphonePopupLoader"
        active: barWindow.visible && microphoneWidget.open && root.microphone.ready

        PopupWindow {
          id: microphonePopup
          property bool layoutReady: false
          // Polish bound device rows before the native popup's first frame.
          Timer {
            interval: 16
            running: audioService.mixerReady && !microphonePopup.layoutReady
            onTriggered: microphonePopup.layoutReady = true
          }
          visible: microphoneWidget.open && root.microphone.ready && layoutReady
          anchor.item: microphoneWidget
          anchor.edges: Edges.Bottom | Edges.Right
          anchor.gravity: Edges.Bottom | Edges.Left
          anchor.margins.top: 6
          color: "transparent"
          implicitWidth: microphonePopupFrame.implicitWidth + 10
          implicitHeight: microphonePopupFrame.implicitHeight + 10
          onVisibleChanged: if (visible) anchor.updateAnchor()

          Rectangle {
            x: 2
            y: 3
            width: microphonePopupFrame.width
            height: microphonePopupFrame.height
            color: root.barShadow
            opacity: 0.42
            radius: 0
          }

          Rectangle {
            id: microphonePopupFrame

            color: root.popupBackground
            border.width: 0
            radius: 0
            implicitWidth: 360
            implicitHeight: microphonePopupContent.implicitHeight + 24

            ColumnLayout {
              id: microphonePopupContent

              anchors.fill: parent
              anchors.margins: 13
              spacing: 10

              RowLayout {
                Layout.fillWidth: true

                BrutalText {
                  text: " Microphone"
                  color: root.popupText
                  font.pixelSize: 14
                  font.weight: Font.DemiBold
                  Layout.fillWidth: true
                }

                BrutalText {
                  text: root.microphoneText()
                  color: root.barMutedText
                }
              }

              ColumnLayout {
                Layout.fillWidth: true
                spacing: 9

                BrutalText {
                  text: "Inputs"
                  color: root.barMutedText
                  font.pixelSize: 11
                  font.weight: Font.DemiBold
                }

                Repeater {
                  model: root.microphoneItems("source")

                  MicrophoneRow {
                    required property var modelData

                    item: modelData
                    canDefault: true
                  }
                }
              }

              Rectangle {
                Layout.fillWidth: true
                implicitHeight: 1
                color: root.barHighlight
                opacity: 0.7
              }

              ColumnLayout {
                Layout.fillWidth: true
                spacing: 9

                BrutalText {
                  text: "Apps"
                  color: root.barMutedText
                  font.pixelSize: 11
                  font.weight: Font.DemiBold
                }

                Repeater {
                  objectName: "recordingApps"
                  model: root.microphoneItems("stream")

                  MicrophoneRow {
                    required property var modelData

                    item: modelData
                  }
                }

                BrutalText {
                  visible: root.microphoneItems("stream").length === 0
                  text: "No active recording apps"
                  color: root.barMutedText
                }
              }
            }

            MouseArea {
              anchors.fill: parent
              hoverEnabled: true
              acceptedButtons: Qt.NoButton
              onEntered: {
                closeMicrophonePopup.stop();
                microphoneWidget.open = true;
              }
              onExited: closeMicrophonePopup.restart()
            }
          }
        }
      }

      LazyLoader {
        objectName: "powerPopupLoader"
        active: barWindow.visible && powerWidget.open

        PopupWindow {
          visible: powerWidget.open
          anchor.item: powerWidget
          anchor.edges: Edges.Bottom | Edges.Right
          anchor.gravity: Edges.Bottom | Edges.Left
          anchor.margins.top: 6
          color: "transparent"
          implicitWidth: powerPopupFrame.implicitWidth + 10
          implicitHeight: powerPopupFrame.implicitHeight + 10
          onVisibleChanged: if (visible) anchor.updateAnchor()

          Rectangle {
            x: 2
            y: 3
            width: powerPopupFrame.width
            height: powerPopupFrame.height
            color: root.barShadow
            opacity: 0.42
            radius: 0
          }

          Rectangle {
            id: powerPopupFrame

            color: root.popupBackground
            border.width: 0
            radius: 0
            implicitWidth: 196
            implicitHeight: powerPopupContent.implicitHeight + 24

            ColumnLayout {
              id: powerPopupContent

              anchors.fill: parent
              anchors.margins: 13
              spacing: 7

              BrutalText {
                text: "⏻ Session"
                color: root.popupText
                font.pixelSize: 14
                font.weight: Font.DemiBold
              }

              BrutalText {
                objectName: "powerError"
                Layout.fillWidth: true
                Layout.maximumWidth: 320
                visible: powerService.error !== ""
                text: powerService.error
                color: root.urgent
                wrapMode: Text.WordWrap
              }

              PowerActionRow {
                icon: ""
                label: "Lock"
                action: "lock"
                onSelected: powerWidget.open = false
              }

              CheckBox {
                id: keepAwakeToggle

                Layout.fillWidth: true
                implicitHeight: 32
                padding: 8
                text: "Keep awake"
                checked: keepAwake.enabled
                enabled: !keepAwake.stopping
                hoverEnabled: true
                opacity: enabled ? 1 : 0.4
                onToggled: keepAwake.enabled = checked

                background: Rectangle {
                  color: keepAwakeToggle.hovered ? root.barHover : "transparent"
                  border.width: keepAwakeToggle.visualFocus ? 1 : 0
                  border.color: root.barMutedText
                  radius: 0
                }

                indicator: Rectangle {
                  x: 8
                  y: (keepAwakeToggle.height - height) / 2
                  implicitWidth: 18
                  implicitHeight: 18
                  radius: 0
                  color: keepAwakeToggle.checked ? root.popupText : "transparent"
                  border.width: 1
                  border.color: keepAwakeToggle.checked ? root.popupText : root.barMutedText

                  BrutalText {
                    anchors.centerIn: parent
                    text: "\u2713"
                    visible: keepAwakeToggle.checked
                    color: root.popupBackground
                    font.pixelSize: 14
                    font.weight: Font.Bold
                  }
                }

                contentItem: BrutalText {
                  text: keepAwakeToggle.text
                  leftPadding: 27
                  color: root.popupText
                }

                HoverHandler {
                  cursorShape: Qt.PointingHandCursor
                }
              }

              BrutalText {
                Layout.fillWidth: true
                visible: keepAwake.error !== ""
                text: keepAwake.error
                color: root.urgent
                wrapMode: Text.WordWrap
              }

              PowerActionRow {
                icon: "󰤄"
                label: "Suspend"
                action: "suspend"
                enabled: !keepAwake.enabled && !powerService.busy
                opacity: enabled ? 1 : 0.4
                onSelected: powerWidget.open = false
              }

              PowerActionRow {
                icon: "󰍃"
                label: "Log Out"
                action: "logout"
                onSelected: powerWidget.open = false
              }

              Rectangle {
                Layout.fillWidth: true
                implicitHeight: 1
                color: root.barHighlight
                opacity: 0.7
              }

              PowerActionRow {
                icon: ""
                label: "Reboot"
                action: "reboot"
                destructive: true
                onSelected: powerWidget.open = false
              }

              PowerActionRow {
                icon: ""
                label: "Shut Down"
                action: "shutdown"
                destructive: true
                onSelected: powerWidget.open = false
              }
            }

            MouseArea {
              anchors.fill: parent
              hoverEnabled: true
              acceptedButtons: Qt.NoButton
              onEntered: {
                closePowerPopup.stop();
                powerWidget.open = true;
              }
              onExited: closePowerPopup.restart()
            }
          }
        }
      }

      LazyLoader {
        objectName: "clockPopupLoader"
        active: barWindow.visible && clockWidget.open

        PopupWindow {
          visible: clockWidget.open
          anchor.item: clockWidget
          anchor.edges: Edges.Bottom | Edges.Right
          anchor.gravity: Edges.Bottom | Edges.Left
          anchor.margins.top: 6
          color: "transparent"
          implicitWidth: clockPopupFrame.implicitWidth + 10
          implicitHeight: clockPopupFrame.implicitHeight + 10
          onVisibleChanged: if (visible) anchor.updateAnchor()

          Rectangle {
            x: 2
            y: 3
            width: clockPopupFrame.width
            height: clockPopupFrame.height
            color: root.barShadow
            opacity: 0.42
            radius: 0
          }

          Rectangle {
            id: clockPopupFrame

            color: root.popupBackground
            border.width: 0
            radius: 0
            implicitWidth: clockPopupContent.implicitWidth + 26
            implicitHeight: clockPopupContent.implicitHeight + 24

            ColumnLayout {
              id: clockPopupContent

              anchors.fill: parent
              anchors.margins: 13
              spacing: 7

              RowLayout {
                Layout.fillWidth: true

                BrutalText {
                  text: "Clock"
                  color: root.popupText
                  font.pixelSize: 14
                  font.weight: Font.DemiBold
                  Layout.fillWidth: true
                }

                BrutalText {
                  text: root.fullTime
                  color: root.barMutedText
                }
              }

              RowLayout {
                Layout.fillWidth: true
                spacing: 10

                BrutalText {
                  text: root.weatherIconText(root.weather.description)
                  color: root.popupText
                  font.pixelSize: 22
                }

                ColumnLayout {
                  spacing: 2

                  BrutalText {
                    text: root.weatherText()
                    color: root.popupText
                    font.pixelSize: 14
                    font.weight: Font.DemiBold
                  }

                  BrutalText {
                    text: root.weatherDetailsText()
                    color: root.barMutedText
                    visible: text !== ""
                  }
                }
              }

              BrutalText {
                text: "Today"
                color: root.barMutedText
                font.pixelSize: 11
                font.weight: Font.DemiBold
                visible: root.weather.ready && root.weather.today && root.weather.today.length > 0
              }

              GridLayout {
                columns: 5
                columnSpacing: 10
                rowSpacing: 2
                visible: root.weather.ready && root.weather.today && root.weather.today.length > 0

                Repeater {
                  model: root.weather.today || []

                  ColumnLayout {
                    required property var modelData

                    spacing: 2
                    Layout.preferredWidth: 58

                    BrutalText {
                      text: parent.modelData.label
                      color: root.barMutedText
                      font.pixelSize: 11
                      Layout.alignment: Qt.AlignHCenter
                    }

                    BrutalText {
                      text: root.weatherIconText(parent.modelData.description) + " " + root.weatherTemperatureText(parent.modelData.tempC, "°")
                      color: root.popupText
                      font.pixelSize: 12
                      Layout.alignment: Qt.AlignHCenter
                    }

                    BrutalText {
                      text: "󰖌 " + root.weatherRainText(parent.modelData.rainChance)
                      color: root.barMutedText
                      font.pixelSize: 11
                      Layout.alignment: Qt.AlignHCenter
                      visible: parent.modelData.rainChance !== null && parent.modelData.rainChance !== undefined
                    }
                  }
                }
              }

              Rectangle {
                color: root.barHighlight
                opacity: 0.8
                implicitHeight: 1
                Layout.fillWidth: true
                visible: root.weather.ready
              }

              BrutalText {
                text: "Forecast"
                color: root.barMutedText
                font.pixelSize: 11
                font.weight: Font.DemiBold
                visible: root.weather.ready && root.weather.days && root.weather.days.length > 0
              }

              ColumnLayout {
                spacing: 4
                visible: root.weather.ready && root.weather.days && root.weather.days.length > 0

                Repeater {
                  model: root.weather.days || []

                  RowLayout {
                    required property var modelData
                    required property int index

                    spacing: 8
                    Layout.fillWidth: true

                    BrutalText {
                      text: root.weatherDayLabel(parent.modelData.date, parent.index)
                      color: root.popupText
                      Layout.preferredWidth: 62
                    }

                    BrutalText {
                      text: root.weatherIconText(parent.modelData.description)
                      color: root.popupText
                      font.pixelSize: 13
                      Layout.preferredWidth: 18
                    }

                    BrutalText {
                      text: root.weatherTemperatureText(parent.modelData.minC, "°") + "/" + root.weatherTemperatureText(parent.modelData.maxC, "°")
                      color: root.popupText
                      Layout.preferredWidth: 54
                    }

                    BrutalText {
                      text: "󰖌 " + root.weatherRainText(parent.modelData.rainChance)
                      color: root.barMutedText
                      Layout.preferredWidth: 46
                    }

                    BrutalText {
                      text: parent.modelData.description || ""
                      color: root.barMutedText
                      Layout.fillWidth: true
                    }
                  }
                }
              }

              Rectangle {
                color: root.barHighlight
                opacity: 0.8
                implicitHeight: 1
                Layout.fillWidth: true
              }

              RowLayout {
                Layout.fillWidth: true

                BrutalText {
                  text: "\u2039"
                  color: root.popupText
                  font.pixelSize: 18
                  Layout.preferredWidth: 20

                  MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.calMonthOffset -= 1
                  }
                }

                BrutalText {
                  text: root.calendarMonthTitle()
                  color: root.popupText
                  font.pixelSize: 13
                  font.weight: Font.DemiBold
                  Layout.fillWidth: true
                }

                BrutalText {
                  text: Qt.formatDate(root.currentDateTime, "ddd d")
                  color: root.barMutedText

                  MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                      root.calMonthOffset = 0;
                      root.calSelected = root.dateKey(new Date());
                    }
                  }
                }

                BrutalText {
                  text: "\u203a"
                  color: root.popupText
                  font.pixelSize: 18
                  horizontalAlignment: Text.AlignRight
                  Layout.preferredWidth: 20

                  MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.calMonthOffset += 1
                  }
                }
              }

              GridLayout {
                columns: 7
                columnSpacing: 4
                rowSpacing: 4

                Repeater {
                  model: ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"]

                  BrutalText {
                    required property string modelData

                    text: modelData
                    color: root.barMutedText
                    font.pixelSize: 10
                    horizontalAlignment: Text.AlignHCenter
                    Layout.preferredWidth: 28
                  }
                }

                Repeater {
                  model: root.calendarCells()

                  Rectangle {
                    id: dayCell
                    required property var modelData
                    readonly property bool selected: root.calSelected === modelData.key

                    color: modelData.today ? root.popupText : "transparent"
                    border.color: selected ? root.popupText : !modelData.today && modelData.inMonth ? root.barHighlight : "transparent"
                    border.width: 1
                    radius: 0
                    Layout.preferredWidth: 28
                    Layout.preferredHeight: 24

                    BrutalText {
                      anchors.centerIn: parent
                      text: String(parent.modelData.day)
                      color: parent.modelData.today ? root.popupBackground : parent.modelData.inMonth ? root.popupText : root.barMutedText
                      opacity: parent.modelData.inMonth ? 1 : 0.42
                      font.pixelSize: 11
                      font.weight: parent.modelData.today ? Font.DemiBold : Font.Medium
                    }

                    // one dot per calendar with an event that day
                    Row {
                      anchors.horizontalCenter: parent.horizontalCenter
                      anchors.bottom: parent.bottom
                      anchors.bottomMargin: 2
                      spacing: 2

                      Repeater {
                        model: root.eventColorsOn(dayCell.modelData.key)

                        Rectangle {
                          required property var modelData
                          width: 4
                          height: 4
                          color: modelData
                        }
                      }
                    }

                    MouseArea {
                      anchors.fill: parent
                      cursorShape: Qt.PointingHandCursor
                      onClicked: root.calSelected = dayCell.modelData.key
                    }
                  }
                }
              }

              // ---- events on the selected day ----
              ColumnLayout {
                id: agenda
                readonly property var events: root.eventsOn(root.calSelected)
                Layout.fillWidth: true
                Layout.preferredHeight: 128
                Layout.maximumHeight: 128
                spacing: 4

                BrutalText {
                  text: root.calSelected === "" ? "" : Qt.formatDate(new Date(root.calSelected + "T12:00:00"), "dddd, d MMMM")
                  color: root.popupText
                  font.weight: Font.DemiBold
                }

                BrutalText {
                  visible: root.calList.length > 0 && agenda.events.length === 0
                  text: "No events"
                  color: root.barMutedText
                }

                Repeater {
                  model: agenda.events.slice(0, 4)

                  RowLayout {
                    id: eventRow
                    required property var modelData
                    Layout.fillWidth: true
                    spacing: 8

                    Rectangle {
                      color: root.calendarColor(eventRow.modelData.cal)
                      implicitWidth: 3
                      implicitHeight: 16
                    }

                    BrutalText {
                      text: eventRow.modelData.allday ? "all day"
                        : eventRow.modelData.start + (eventRow.modelData.end ? "-" + eventRow.modelData.end : "")
                      color: root.barMutedText
                      font.pixelSize: 11
                      Layout.preferredWidth: 72
                    }

                    BrutalText {
                      text: eventRow.modelData.title + (eventRow.modelData.location ? "  @ " + eventRow.modelData.location : "")
                      textFormat: Text.PlainText
                      color: root.popupText
                      elide: Text.ElideRight
                      Layout.fillWidth: true
                      Layout.preferredWidth: 0
                    }
                  }
                }

                BrutalText {
                  visible: agenda.events.length > 4
                  text: "+" + (agenda.events.length - 4) + " more"
                  color: root.barMutedText
                }

                Item {
                  Layout.fillHeight: true
                }
              }

              // ---- linked calendars: click one to hide or show it ----
              Row {
                Layout.fillWidth: true
                Layout.preferredHeight: 16
                Layout.preferredWidth: 0
                clip: true
                spacing: 10

                Repeater {
                  model: root.calList

                  Row {
                    id: legend
                    required property var modelData
                    spacing: 5
                    opacity: root.calHidden[modelData.name] ? 0.4 : 1

                    Rectangle {
                      width: 8
                      height: 8
                      anchors.verticalCenter: parent.verticalCenter
                      color: legend.modelData.color
                    }

                    BrutalText {
                      text: legend.modelData.name
                      textFormat: Text.PlainText
                      color: root.popupText
                      font.pixelSize: 11

                      MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.toggleCalendar(legend.modelData.name)
                      }
                    }
                  }
                }
              }

              BrutalText {
                readonly property string problem: root.calStatus === "nourl" ? "" : root.calMsg
                text: root.calLinkMessage || problem
                textFormat: Text.PlainText
                color: root.warning
                elide: Text.ElideRight
                Layout.preferredHeight: 16
                Layout.fillWidth: true
                Layout.preferredWidth: 0
              }

              Rectangle {
                color: linkArea.containsMouse ? root.barHover : "transparent"
                border.width: 1
                border.color: root.barHighlight
                implicitHeight: 28
                Layout.fillWidth: true

                BrutalText {
                  anchors.centerIn: parent
                  text: "Link calendar from clipboard"
                  color: root.popupText
                }

                MouseArea {
                  id: linkArea
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: root.linkCalendar()
                }
              }
            }

            MouseArea {
              anchors.fill: parent
              hoverEnabled: true
              acceptedButtons: Qt.NoButton
              onEntered: {
                closeClockPopup.stop();
                clockWidget.open = true;
              }
              onExited: closeClockPopup.restart()
            }
          }
        }
      }
    }
  }

  Variants {
    model: Quickshell.screens

    PanelWindow {
      id: notificationToastWindow

      required property var modelData
      readonly property var screenToasts: root.notificationToastsForOutput(modelData.name)

      screen: modelData
      visible: screenToasts.length > 0 && !root.outputBurnInSaverActive(modelData.name)
      color: "transparent"
      implicitWidth: 400
      implicitHeight: notificationToastList.implicitHeight
      exclusiveZone: 0
      exclusionMode: ExclusionMode.Ignore
      focusable: false
      aboveWindows: true

      anchors {
        top: true
        right: true
      }

      margins {
        top: 44
        right: 10
      }

      WlrLayershell.layer: WlrLayer.Top
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
      WlrLayershell.namespace: "quickshell-notification-toasts"

      ColumnLayout {
        id: notificationToastList

        width: parent.width
        spacing: 8

        Repeater {
          model: notificationToastWindow.screenToasts

          NotificationToastCard {
            required property var modelData

            entry: modelData
            Layout.fillWidth: true
          }
        }
      }
    }
  }

  Variants {
    model: Quickshell.screens

    BurnInSaverWindow {
      modelData: modelData
    }
  }

  IdleMonitor {
    id: inputActivityMonitor

    enabled: true
    respectInhibitors: false
    timeout: 1000
    onIsIdleChanged: {
      if (!isIdle) {
        root.markFocusedOutputActive();
      }
    }
  }

  Timer {
    interval: 1000
    running: true
    repeat: true
    onTriggered: {
      if (!inputActivityMonitor.isIdle) {
        root.markFocusedOutputActive();
      }
    }
  }

  Process {
    id: niriEventProcess
    command: ["sh", root.niriMsgBin, "--json", "event-stream"]
    Component.onCompleted: if (root.niriMsgBin !== "") exec(command)
    onExited: niriEventReconnectTimer.restart()
    stdout: SplitParser {
      splitMarker: "\n"
      onRead: data => root.handleNiriEvent(data)
    }
  }

  Timer {
    id: niriEventReconnectTimer

    interval: 1000
    repeat: false
    onTriggered: {
      if (!niriEventProcess.running) {
        niriEventProcess.exec(niriEventProcess.command);
      }
    }
  }

  Process {
    id: metricsProcess
    command: ["sh", root.metricsBin]
    stdout: SplitParser {
      onRead: data => {
        try {
          const nextMetrics = JSON.parse(data);
          if (nextMetrics.details !== true) {
            nextMetrics.cpuCores = root.metrics.cpuCores || [];
            nextMetrics.diskIo = root.metrics.diskIo || [];
            nextMetrics.disks = root.metrics.disks || [];
            nextMetrics.diskPressure = root.metrics.diskPressure || 0;
            nextMetrics.diskPressureLabel = root.metrics.diskPressureLabel || "--";
            nextMetrics.zfsPools = root.metrics.zfsPools || [];
            nextMetrics.zfsStatus = root.metrics.zfsStatus || "Pool health unavailable";
            nextMetrics.zfsScans = root.metrics.zfsScans || [];
            nextMetrics.zfsSnapshotCount = root.metrics.zfsSnapshotCount || 0;
            nextMetrics.gpus = root.metrics.gpus || [];
          }
          root.metrics = nextMetrics;
        } catch (error) {
          console.warn("failed to parse metrics", error, data);
        }
      }
    }
  }

  NotificationDismissQueue {
    id: notificationDismissQueue
    objectName: "notificationDismissQueue"
    notifications: notificationServer.trackedNotifications.values
    onBusyChanged: if (busy) root.notificationToasts = []
  }

  NotificationServer {
    id: notificationServer
    objectName: "notificationServer"

    keepOnReload: true
    persistenceSupported: true
    bodySupported: true
    bodyMarkupSupported: true
    actionsSupported: true
    actionIconsSupported: true
    imageSupported: true

    onNotification: notification => {
      if (root.notificationsDnd) {
        notification.expire();
        return;
      }

      if (root.isScreenshotNotification(notification)) {
        notification.expire();
        return;
      }

      const tag = notification.hints["x-dunst-stack-tag"];
      if (tag) {
        for (const older of root.notificationList().slice()) {
          if (older.hints["x-dunst-stack-tag"] === tag) older.dismiss();
        }
      }

      notification.tracked = true;
      notification.closed.connect(() => root.removeNotificationToast(notification.id));
      root.showNotificationToast(notification);
    }
  }

  Timer {
    interval: 100
    running: root.notificationToasts.length > 0
    repeat: true
    triggeredOnStart: true
    onTriggered: root.pruneNotificationToasts()
  }

  Process {
    id: weatherProcess
    objectName: "weatherProcess"
    command: ["curl", "-fsS", "--max-time", "3", "https://wttr.in/?format=j1"]
    stdout: StdioCollector {
      onStreamFinished: {
        if (!popupActivity.clockActive || text.trim() === "") return;
        try {
          root.weather = Weather.fromWttr(JSON.parse(text));
          root.weatherUpdatedAt = Date.now();
        } catch (error) {
          console.warn("failed to parse weather", error, text);
        }
      }
    }
  }

  Timer {
    id: workspaceThumbnailRefreshTimer
    objectName: "workspaceThumbnailRefreshTimer"

    interval: 900
    repeat: false
    onTriggered: root.workspaceThumbnailVersion += 1
  }

  Timer {
    objectName: "clockTimer"
    interval: popupActivity.clockActive ? 1000
      : Math.max(1, 60000 - root.currentDateTime.getSeconds() * 1000 - root.currentDateTime.getMilliseconds())
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: root.refreshClock()
  }

  Timer {
    interval: 5000
    running: root.metricsBin !== ""
    repeat: true
    triggeredOnStart: true
    onTriggered: root.refreshMetrics(popupActivity.systemActive || root.anyBurnInSaverActive())
  }

  Timer {
    interval: 2000
    running: root.processMonitorActive && root.systemInfoTab === "processes"
    repeat: true
    triggeredOnStart: true
    onTriggered: root.refreshProcesses()
  }

  Timer {
    id: weatherRefreshTimer
    objectName: "weatherRefreshTimer"

    interval: 60000
    running: popupActivity.clockActive
    repeat: true
    triggeredOnStart: true
    onTriggered: {
      root.refreshWeather();
    }
  }

  Timer {
    interval: 1000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: {
      root.burnInNowMs = Date.now();
    }
  }

  Timer {
    id: mixerVolumeCommitTimer

    interval: 90
    repeat: false
    onTriggered: root.commitPendingMixerVolume()
  }

  Timer {
    id: microphoneVolumeCommitTimer

    interval: 90
    repeat: false
    onTriggered: root.commitPendingMicrophoneVolume()
  }

}
