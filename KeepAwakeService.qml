import Quickshell
import Quickshell.Io

Scope {
  id: service

  property bool enabled: false
  property bool ready: false
  property string error: ""
  readonly property bool stopping: inhibitor.running && !enabled

  onEnabledChanged: {
    if (enabled) {
      error = "";
      inhibitor.stdinEnabled = true;
      inhibitor.running = true;
    } else {
      ready = false;
      // EOF releases the inhibitor and its child, including on shell shutdown.
      inhibitor.stdinEnabled = false;
    }
  }

  Process {
    id: inhibitor
    command: ["systemd-inhibit", "--what=idle:sleep", "--mode=block",
      "--who=QuickShell", "--why=Keep awake enabled",
      "sh", "-c", "printf 'ready\\n'; exec cat >/dev/null"]
    stdout: SplitParser {
      onRead: data => {
        if (data.trim() === "ready" && service.enabled) service.ready = true;
      }
    }
    stderr: StdioCollector {
      onStreamFinished: if (text.trim()) console.warn("Keep awake:", text.trim())
    }
    onExited: {
      if (service.enabled) service.error = "Could not inhibit sleep";
      service.enabled = false;
      service.ready = false;
    }
  }
}
