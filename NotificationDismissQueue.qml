import Quickshell
import QtQuick

Scope {
  id: queue

  property var notifications: []
  property var pendingIds: []
  readonly property bool busy: pendingIds.length > 0

  function dismiss(candidates) {
    if (busy) return;
    // Keep IDs, not objects which may be destroyed by an earlier close.
    pendingIds = candidates.map(notification => notification.id);
  }

  function drain() {
    const live = new Map();
    for (const notification of notifications) live.set(notification.id, notification);
    const batch = pendingIds.slice(0, 32);
    for (const id of batch) {
      const notification = live.get(id);
      if (notification && notification.tracked) notification.dismiss();
    }
    pendingIds = pendingIds.slice(batch.length);
  }

  Timer {
    interval: 16
    repeat: true
    running: queue.busy
    onTriggered: queue.drain()
  }
}
