import Quickshell
import QtQuick
import QtTest
import "DisplayLayout.js" as Geometry

Scope {
  id: root
  property bool ready: false
  property int frameWidth: 410
  property var initial: [
    { name: "DP-1", model: "Desktop display", x: 0, y: 0, width: 1920, height: 1080 },
    { name: "HDMI-A-1", model: "Second display", x: 1920, y: 0, width: 1920, height: 1080 }
  ]
  QtObject {
    id: fixture
    property var outputs: root.initial
    property string focusedOutput: "HDMI-A-1"
    property bool busy: false
    property bool canUndo: false
    property string error: ""
    property var moves: []
    function refresh() {}
    function undo() {}
    function moveOutput(name, x, y) {
      moves = moves.concat([{ name: name, x: x, y: y }]);
      outputs = Geometry.moved(outputs, name, x, y);
    }
  }
  FloatingWindow {
    id: window
    visible: true
    implicitWidth: 410
    implicitHeight: 320
    color: "#202020"
    Rectangle {
      id: frame
      width: root.frameWidth
      height: window.height
      color: "#202020"
      DisplayLayoutEditor {
        id: editor
        x: 13
        y: 13
        width: frame.width - 26
        service: fixture
      }
    }
  }
  Timer { interval: 150; running: true; onTriggered: root.ready = true }
  TestCase {
    name: "DisplayLayoutEditor"
    when: root.ready
    function check(value, message) {
      if (!value) console.error("Display layout assertion:", qtest_results.functionName, message || "condition failed");
      verify(value, message || "condition failed");
    }
    function equal(actual, expected) {
      if (actual !== expected) console.error("Display layout comparison:", qtest_results.functionName, String(actual), "expected", String(expected));
      compare(actual, expected);
    }
    function init() {
      editor.cancelDrag();
      fixture.outputs = root.initial;
      fixture.moves = [];
      fixture.busy = false;
      editor.error = "";
      editor.selectFocused();
    }
    function test_focus_and_snap() {
      equal(editor.selectedOutput, "HDMI-A-1");
      const position = Geometry.snap(fixture.outputs, "HDMI-A-1", 8, -1070, 30);
      equal(position.x, 0);
      equal(position.y, -1080);
      check(position.valid);
      check(position.snapped);
      check(!Geometry.snap(fixture.outputs, "HDMI-A-1", 30, 20, 10).valid);
      check(!Geometry.valid(Geometry.moved(fixture.outputs, "HDMI-A-1", 1920, 1080)));
      check(Geometry.valid(Geometry.moved(fixture.outputs, "HDMI-A-1", 0, 1080)));
    }
    function test_pointer_drag_commits_only_on_release() {
      const tile = findChild(window.contentItem, "displayTile_HDMI-A-1");
      check(tile !== null);
      const scale = editor.view.scale;
      mousePress(tile, tile.width / 2, tile.height / 2);
      check(editor.dragging);
      mouseMove(tile, tile.width / 2 - 1920 * scale, tile.height / 2 + 1080 * scale, 30);
      equal(fixture.moves.length, 0);
      check(editor.preview !== null);
      check(editor.preview.valid);
      mouseRelease(tile, tile.width / 2, tile.height / 2);
      equal(fixture.moves.length, 1);
      equal(fixture.moves[0].name, "HDMI-A-1");
      equal(fixture.moves[0].x, 0);
      equal(fixture.moves[0].y, 1080);
      check(!editor.dragging);
    }
    function test_cancel_overlap_and_hotplug() {
      editor.beginDrag("HDMI-A-1");
      editor.updateDrag(0, 0);
      editor.finishDrag();
      equal(fixture.moves.length, 0);
      check(editor.error.length > 0);
      editor.beginDrag("HDMI-A-1");
      editor.updateDrag(0, -1080);
      editor.cancelDrag();
      equal(fixture.moves.length, 0);
      editor.beginDrag("HDMI-A-1");
      fixture.outputs = [root.initial[0]];
      check(!editor.dragging);
      equal(editor.selectedOutput, "DP-1");
      fixture.busy = true;
      check(!editor.beginDrag("DP-1"));
    }
    function test_scaled_rotated_and_negative_coordinates() {
      const outputs = [
        { name: "portrait", x: -1080, y: -300, width: 1080, height: 1920 },
        { name: "laptop", x: 0, y: 0, width: 1504, height: 1003 }
      ];
      const snapped = Geometry.snap(outputs, "laptop", 6, -296, 30);
      equal(snapped.x, 0);
      equal(snapped.y, -300);
      check(snapped.valid);
      const viewport = Geometry.viewport(outputs, 310, 190);
      for (const output of outputs) {
        check(viewport.x + output.x * viewport.scale >= 0);
        check(viewport.y + output.y * viewport.scale >= 0);
        check(viewport.x + (output.x + output.width) * viewport.scale <= 310);
        check(viewport.y + (output.y + output.height) * viewport.scale <= 190);
      }
    }
    function test_visuals() {
      check(frame.grabToImage(result => result.saveToFile("/tmp/quickshell-display-layout.png")));
      wait(100);
      fixture.outputs = [
        { name: "DP-1", model: "Portrait display", x: -1080, y: 0, width: 1080, height: 1920 },
        { name: "HDMI-A-1", model: "Very long external monitor model that must stay inside the display tile", x: 0, y: 0, width: 2560, height: 1440 },
        { name: "eDP-1", model: "Laptop display", x: 0, y: 1440, width: 1504, height: 1003 }
      ];
      root.frameWidth = 340;
      wait(100);
      check(frame.grabToImage(result => result.saveToFile("/tmp/quickshell-display-layout-narrow.png")));
      wait(100);
    }
    function cleanupTestCase() {
      if (qtest_results.failCount) console.error("DISPLAY_LAYOUT_EDITOR_TEST_FAIL");
      else console.log("DISPLAY_LAYOUT_EDITOR_TEST_PASS", "focused selection, real pointer drag, snapping, cancellation, hotplug, rotated/scaled displays");
      Qt.quit();
    }
  }
}
