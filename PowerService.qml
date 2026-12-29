import Quickshell
import Quickshell.Io

Scope {
  id: service

  property string executable: "systemctl"
  property string action: ""
  property string error: ""
  property bool busy: false
  signal finished(string action, bool success)

  function run(action) {
    if (busy) return false;
    const commands = { reboot: "reboot", shutdown: "poweroff", suspend: "suspend" };
    const command = commands[action];
    if (typeof command !== "string") {
      error = "Unknown power action";
      return false;
    }
    error = "";
    service.action = action;
    // The shell reports exec failures through the same stderr/exit path.
    request.command = ["sh", "-c", 'exec "$@"', "quickshell-power", executable, command];
    busy = true;
    request.running = true;
    return true;
  }

  Process {
    id: request
    stderr: StdioCollector { id: errors }
    onExited: (code, status) => {
      const success = code === 0 && status === 0;
      if (!success) {
        service.error = errors.text.trim() || "Power request failed";
        console.warn("Power action failed:", service.action, service.error);
      }
      service.busy = false;
      service.finished(service.action, success);
    }
  }
}
