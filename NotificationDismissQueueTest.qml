import Quickshell
import QtQuick
import QtTest

Scope {
  id: testRoot
  property bool ready: false
  property int dismissed: 0
  property int heartbeat: 0
  property int nextId: 1

  NotificationDismissQueue { id: queue }
  Timer { interval: 50; running: true; onTriggered: testRoot.ready = true }
  Timer { interval: 10; running: queue.busy; repeat: true; onTriggered: testRoot.heartbeat++ }

  Component {
    id: notificationComponent
    QtObject {
      id: notification
      property int id: 0
      property bool tracked: true
      function dismiss() {
        if (!tracked) throw new Error("Notification dismissed twice");
        tracked = false;
        testRoot.dismissed++;
        queue.notifications = queue.notifications.filter(item => item.id !== notification.id);
        destroy();
      }
    }
  }

  function add(count) {
    const items = [];
    for (let i = 0; i < count; i++) {
      items.push(notificationComponent.createObject(testRoot, { id: nextId++ }));
    }
    queue.notifications = queue.notifications.concat(items);
    return items;
  }

  TestCase {
    name: "NotificationDismissQueue"
    when: testRoot.ready

    function test_clear() {
      queue.dismiss([]);
      verify(!queue.busy);
      const original = testRoot.add(890);
      queue.dismiss(original);
      verify(queue.busy);
      compare(testRoot.dismissed, 0);
      const incoming = testRoot.add(2);
      queue.dismiss(incoming);
      // The sender may close a queued notification before its batch runs.
      original[500].dismiss();
      tryCompare(queue, "busy", false, 5000);
      compare(testRoot.dismissed, 890);
      compare(queue.notifications.length, 2);
      verify(testRoot.heartbeat > 2);
      queue.dismiss(queue.notifications);
      tryCompare(queue, "busy", false);
      compare(queue.notifications.length, 0);
      compare(testRoot.dismissed, 892);
      queue.dismiss(testRoot.add(890));
      tryCompare(queue, "busy", false, 5000);
      compare(queue.notifications.length, 0);
      compare(testRoot.dismissed, 1782);
      console.log("NOTIFICATION_DISMISS_QUEUE_TEST_PASS", "890 twice, concurrent arrival and close, repeated clear, UI heartbeat");
    }
    function cleanupTestCase() {
      if (qtest_results.failCount > 0) console.error("NOTIFICATION_DISMISS_QUEUE_TEST_FAIL");
      Qt.quit();
    }
  }
}
