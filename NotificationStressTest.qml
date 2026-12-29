import Quickshell
import Quickshell.Io
import QtQuick
import QtTest

Scope {
  id: testRoot
  property var shell: null
  property var notificationWidget: null
  property bool ready: false
  property int heartbeat: 0
  property int senderExit: -1
  property bool capturePending: false
  property bool captureFinished: false
  property int captureExit: -1

  Component.onCompleted: {
    const component = Qt.createComponent("shell.qml");
    if (component.status !== Component.Ready) throw new Error(component.errorString());
    shell = component.createObject(testRoot, { niriMsgBin: "", metricsBin: "", workspaceThumbnailBin: "" });
  }
  Timer { interval: 500; running: true; onTriggered: testRoot.ready = true }
  Timer { interval: 10; repeat: true; running: true; onTriggered: testRoot.heartbeat++ }
  Timer {
    interval: 100
    repeat: true
    running: testRoot.notificationWidget !== null && testRoot.notificationWidget.open
    onTriggered: testRoot.notificationWidget.entered()
  }
  Process { id: sender; onExited: code => testRoot.senderExit = code }
  Process {
    id: screenshot
    onExited: code => {
      testRoot.captureExit = code;
      testRoot.captureFinished = true;
    }
  }
  Timer {
    interval: 500
    running: testRoot.capturePending && testRoot.shell.notificationCount() === 4 && !sender.running
    onTriggered: screenshot.exec(["grim", "-o", "HEADLESS-1", "/tmp/quickshell-menu-notifications.png"])
  }

  TestCase {
    name: "NotificationStress"
    when: testRoot.ready
    property string phase: "startup"

    function child(parent, name) {
      const result = qtest_results.findChild(parent, name);
      verify(result !== null, name);
      return result;
    }

    function send(count) {
      testRoot.senderExit = -1;
      sender.exec(["sh", Qt.resolvedUrl("tests/notification-burst").toString().substring(7), String(count)]);
      tryCompare(sender, "running", false, 30000);
      compare(testRoot.senderExit, 0);
    }

    function test_bulk_clear() {
      const shell = testRoot.shell;
      const queue = child(shell, "notificationDismissQueue");
      const bar = child(shell, "bar-HEADLESS-1");
      testRoot.notificationWidget = child(bar, "notificationWidget");
      const loader = child(bar, "notificationPopupLoader");

      for (let round = 0; round < 2; round++) {
        phase = "send " + round;
        send(890);
        compare(shell.notificationCount(), 890);
        verify(shell.notificationToasts.length <= 4);
        testRoot.notificationWidget.open = true;
        tryVerify(() => loader.item !== null && loader.item.visible);
        const view = child(loader.item, "notificationListView");
        phase = "render " + round;
        view.forceLayout();
        wait(100);
        compare(view.count, 890);
        verify(view.contentItem.children.length < 40, "Only visible notification cards are instantiated");
        console.log("NOTIFICATION_VIEW", view.count, "instantiated", view.contentItem.children.length);
        view.positionViewAtEnd();
        wait(100);
        verify(view.itemAtIndex(889) !== null, "Oldest notification remains reachable");

        phase = "clear " + round;
        const heartbeat = testRoot.heartbeat;
        const started = Date.now();
        shell.dismissVisibleNotifications();
        verify(queue.busy);
        compare(shell.notificationToasts.length, 0);
        shell.dismissAllNotifications();
        tryCompare(queue, "busy", false, 10000);
        compare(shell.notificationList().length, 0);
        compare(shell.notificationCount(), 0);
        verify(testRoot.heartbeat - heartbeat > 2, "UI continues ticking while clearing");
        console.log("NOTIFICATION_CLEAR", 890, "milliseconds", Date.now() - started);
        testRoot.notificationWidget.open = false;
        tryCompare(loader, "active", false);
        compare(loader.item, null);
      }

      phase = "receive after clear";
      send(1);
      compare(shell.notificationCount(), 1);
      const last = shell.notificationList()[0];
      last.dismiss();
      compare(shell.notificationToasts.length, 0);
      compare(shell.notificationCount(), 0);
    }

    function cleanupTestCase() {
      if (qtest_results.failCount > 0) {
        console.error("NOTIFICATION_STRESS_TEST_FAIL", phase);
        Qt.quit();
      } else {
        sender.exec(["sh", Qt.resolvedUrl("tests/notification-burst").toString().substring(7), "4"]);
        testRoot.notificationWidget.open = true;
        testRoot.capturePending = true;
      }
    }
  }

  TestCase {
    name: "NotificationRendering"
    when: testRoot.captureFinished
    function test_capture() {
      compare(testRoot.captureExit, 0);
      console.log("NOTIFICATION_STRESS_TEST_PASS", "890 real D-Bus notifications cleared twice, virtualized rows, UI heartbeat, subsequent delivery, screenshot");
    }
    function cleanupTestCase() {
      if (qtest_results.failCount > 0) console.error("NOTIFICATION_STRESS_TEST_FAIL screenshot");
      Qt.quit();
    }
  }
}
