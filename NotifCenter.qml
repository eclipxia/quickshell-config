import Quickshell
import Quickshell.Wayland
import Quickshell.Services.Notifications
import QtQuick

// Notification daemon (replaces dunst): toasts top-right + shared state for the bell flyout.
Scope {
  id: nc
  required property var theme

  readonly property var all: server.trackedNotifications
  property var toasts: []            // notifications currently shown as toasts
  property var arrivals: ({})        // id -> Date
  property var tags: ({})            // id -> x-dunst-stack-tag
  property var expandedIds: ({})     // id -> bool, shared by toasts and flyout

  function toggleExpanded(id) {
    const e = Object.assign({}, nc.expandedIds);
    e[id] = !e[id];
    nc.expandedIds = e;
  }
  function removeToast(n) { nc.toasts = nc.toasts.filter(t => t !== n); }
  function dismissAll() {
    nc.toasts = [];
    for (const n of server.trackedNotifications.values.slice()) n.dismiss();
  }

  NotificationServer {
    id: server
    actionsSupported: true
    bodySupported: true
    bodyMarkupSupported: true
    bodyHyperlinksSupported: true
    imageSupported: true
    persistenceSupported: true

    onNotification: n => {
      // same stack tag replaces the older notification (used by the hung-program alerts)
      const tag = n.hints ? n.hints["x-dunst-stack-tag"] : undefined;
      if (tag)
        for (const o of server.trackedNotifications.values.slice())
          if (nc.tags[o.id] === tag) o.dismiss();
      if (n.summary.trim() === "" && n.body.trim() === "") return;   // pure "clear" message
      nc.tags[n.id] = tag;
      nc.arrivals[n.id] = new Date();
      n.tracked = true;
      nc.toasts = [n].concat(nc.toasts).slice(0, 5);
    }
  }

  PanelWindow {
    id: toastWin
    screen: Quickshell.screens[0]
    readonly property real s: screen.height / 1080
    visible: nc.toasts.length > 0
    anchors { top: true; right: true }
    margins { top: Math.round(41 * s); right: Math.round(10 * s) }
    implicitWidth: Math.round(380 * s)
    implicitHeight: toastCol.implicitHeight
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "notifications"

    Column {
      id: toastCol
      width: parent.width
      spacing: Math.round(6 * toastWin.s)

      Repeater {
        model: nc.toasts
        delegate: NotifCard {
          id: tc
          required property var modelData
          notif: modelData
          theme: nc.theme
          s: toastWin.s
          width: toastCol.width
          expanded: !!nc.expandedIds[modelData.id]
          arrived: nc.arrivals[modelData.id] || new Date()
          onToggled: nc.toggleExpanded(modelData.id)
          onClosed: nc.removeToast(modelData)

          Connections {
            target: tc.modelData
            function onClosed() { nc.removeToast(tc.modelData); }
          }
          // critical alerts stay until handled; others time out of the toast area (still kept in the bell)
          Timer {
            running: tc.modelData.urgency !== NotificationUrgency.Critical && !tc.hovered && !tc.expanded
            interval: tc.modelData.expireTimeout > 0 ? tc.modelData.expireTimeout * 1000
                    : tc.modelData.urgency === NotificationUrgency.Low ? 4000 : 8000
            onTriggered: nc.removeToast(tc.modelData)
          }
        }
      }
    }
  }
}
