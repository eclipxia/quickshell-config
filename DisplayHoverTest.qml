import Quickshell
import Quickshell.Io
import QtQuick
import QtTest

Scope {
  id: testRoot
  property var shell: null
  property bool ready: false
  Timer { interval: 500; running: true; onTriggered: testRoot.ready = true }
  Process { id: cursor }
  TestCase {
    name: "DisplayHover"
    when: testRoot.ready
    property var widget: null
    property var loader: null
    property var bar: null
    property string phase: "initialization"
    function initTestCase() {
      const component = Qt.createComponent("shell.qml");
      if (component.status !== Component.Ready) console.error(component.errorString());
      compare(component.status, Component.Ready);
      testRoot.shell = component.createObject(testRoot, { niriMsgBin: "", metricsBin: "", workspaceThumbnailBin: "" });
      const executable = String(Qt.resolvedUrl("tests/fake-displayctl")).replace(/^file:\/\//, "");
      qtest_results.findChild(testRoot.shell, "displayService").executable = executable;
      const layout = qtest_results.findChild(testRoot.shell, "displayLayoutService");
      layout.executable = executable;
      layout.configPath = "";
      tryVerify(() => qtest_results.findChild(testRoot.shell, "bar-HEADLESS-1") !== null);
      bar = qtest_results.findChild(testRoot.shell, "bar-HEADLESS-1");
      verify(bar !== null);
      widget = qtest_results.findChild(bar, "displayWidget");
      loader = qtest_results.findChild(bar, "displayPopupLoader");
      verify(widget !== null && loader !== null);
      tryVerify(() => bar.visible && widget.width > 0);
      wait(500);
    }
    function expected(object, property, value, timeout) {
      try { tryCompare(object, property, value, timeout || 5000); }
      catch (error) {
        console.error("Display hover comparison:", phase, property, String(object[property]), "expected", String(value));
        throw error;
      }
    }
    function hover(item) {
      const point = item.mapToGlobal(item.width / 2, item.height / 2);
      cursor.exec(["swaymsg", "seat seat0 cursor set " + Math.round(point.x) + " " + Math.round(point.y)]);
      tryCompare(cursor, "running", false);
      wait(30);
    }
    function leave(item) {
      cursor.exec(["swaymsg", "seat seat0 cursor set 10 700"]);
      tryCompare(cursor, "running", false);
      wait(30);
    }
    function open() {
      hover(widget);
      expected(widget, "open", true);
      tryVerify(() => loader.item !== null && loader.item.visible);
    }
    function init() { leave(bar.contentItem); widget.open = false; wait(250); }
    function test_bar_exit_closes_without_entering_popup() {
      phase = "bar exit";
      open();
      leave(widget);
      expected(widget, "open", false, 1500);
      compare(loader.item, null);
    }
    function test_popup_hover_keeps_open_until_pointer_leaves() {
      phase = "popup hover exit";
      open();
      leave(widget);
      hover(qtest_results.findChild(loader.item, "displayPopupFrame"));
      wait(300);
      verify(widget.open, "Moving from the bar into the popup cancels closure");
      leave(loader.item.contentItem);
      expected(widget, "open", false, 1500);
      compare(loader.item, null);
    }
    function test_control_hover_then_native_window_exit_data() {
      return [
        { tag: "warmth", control: "displayWarmthSlider" },
        { tag: "layout", control: "displayLayoutCanvas" },
        { tag: "button", control: "selectFocusedDisplay" }
      ];
    }
    function test_control_hover_then_native_window_exit(data) {
      phase = data.tag + " native exit";
      open();
      hover(qtest_results.findChild(loader.item, data.control));
      wait(300);
      verify(widget.open);
      leave(bar.contentItem);
      expected(widget, "open", false, 1500);
    }
    function test_keyboard_open_then_hover_and_native_exit() {
      phase = "keyboard open native exit";
      testRoot.shell.displayPopupRequested("HEADLESS-1");
      expected(widget, "open", true);
      tryVerify(() => loader.item !== null && loader.item.visible);
      wait(100);
      hover(qtest_results.findChild(loader.item, "displayPopupFrame"));
      wait(300);
      verify(widget.open);
      leave(bar.contentItem);
      expected(widget, "open", false, 1500);
    }
    function test_display_drag_keeps_open_until_release_outside() {
      phase = "drag exit and release";
      open();
      const editor = qtest_results.findChild(loader.item, "displayLayoutEditor");
      wait(400);
      expected(editor.service, "busy", false);
      verify(editor.beginDrag("DP-1"));
      leave(widget);
      wait(300);
      verify(editor.dragging);
      verify(widget.open, "A display drag must survive pointer exit");
      editor.cancelDrag();
      expected(widget, "open", false, 1500);
    }
    function cleanup() {
      if (qtest_results.failCount) console.error("DISPLAY_HOVER_ASSERTION_FAIL", phase);
    }
    function cleanupTestCase() {
      if (qtest_results.failCount) console.error("DISPLAY_HOVER_TEST_FAIL");
      else console.log("DISPLAY_HOVER_TEST_PASS", "native pointer: bar exit, popup controls, keyboard opening, drag hold and release");
      testRoot.shell.destroy();
      Qt.quit();
    }
  }
}
