import Quickshell
import Quickshell.Io
import QtQuick

// Watches niri windows for programs that stop responding and notifies about them.
Scope {
  id: service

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

  function ignore(pid) {
    const ignored = Object.assign({}, service.hungIgnored);
    ignored[pid] = true;
    service.hungIgnored = ignored;
    service.hungApps = service.hungApps.filter(a => a.pid !== pid);
  }

  IpcHandler {
    target: "hung"
    function ignore(pid: string): void { service.ignore(pid); }
  }

  Process {
    id: hungProc
    command: [Quickshell.shellDir + "/hung.sh"]
    stdout: StdioCollector {
      onStreamFinished: {
        const old = service.hungStreaks;
        const now = {};
        for (const l of text.split("\n")) {
          const p = l.split("\t");
          if (p.length < 6) continue;
          const pid = p[0], app = p[1], title = p[4], wid = p[5];
          if (service.hungIgnoreApps.some(a => app.indexOf(a) === 0)) continue;
          if (service.hungIgnoreTitles.some(t => title.indexOf(t) === 0)) continue;
          const isD = p[2] === "D", busy = parseInt(p[3]) >= service.hungCpu;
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
          if (service.hungIgnored[pid]) continue;
          const byD = e.d >= service.hungDPolls, byCpu = e.cpu >= service.hungCpuPolls;
          if (!byD && !byCpu) continue;
          e.reason = byD ? "stuck in uninterruptible sleep (I/O)" : "pinned at 100% CPU";
          e.name = e.app || e.title;
          list.push(e);
        }
        // notify once per newly hung pid (with actions); clear it when it recovers or exits
        const hn = Quickshell.shellDir + "/hung-notify.sh";
        const notified = {};
        for (const e of list) {
          notified[e.pid] = e.app;
          if (!(e.pid in service.hungNotified))
            Quickshell.execDetached([hn, "hung", e.pid, e.app, e.title, e.reason, e.wid]);
        }
        for (const pid in service.hungNotified)
          if (!(pid in notified)) Quickshell.execDetached([hn, "recover", pid, service.hungNotified[pid]]);
        service.hungNotified = notified;
        service.hungStreaks = now;
        service.hungApps = list;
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
}
