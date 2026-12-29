import Quickshell
import QtQuick
import QtQuick.Controls
import QtTest

Scope {
  id: testRoot
  property bool ready: false
  property bool captured: false
  QtObject {
    id: fixture
    property var displays: [
      { id: "ddc:4", name: "DELL U2723QE", available: true, brightness: 42 },
      { id: "backlight:panel", name: "Laptop display", available: true, brightness: 75 },
      { id: "ddc:9", name: "Unsupported external display with a long name", available: false, error: "Brightness control is unavailable" }
    ]
    property int temperature: 4000
    property bool temperatureAvailable: true
    property string error: ""
    property bool busy: false
    property var outputs: [
      { name: "DP-1", model: "DELL U2723QE", x: -1920, y: 0, width: 1920, height: 1080 },
      { name: "eDP-1", model: "Laptop display", x: 0, y: 0, width: 1920, height: 1080 }
    ]
    property string focusedOutput: "eDP-1"
    property bool canUndo: false
    function refresh() {}
    function brightness(id, reported) { return reported; }
    function request(key, args) { if (key === "temperature") temperature = Number(args[1]); }
    function moveOutput(name, x, y) { console.log(name, x, y); }
    function undo() {}
  }
  FloatingWindow {
    id: window
    implicitWidth: 400
    implicitHeight: 600
    visible: true
    Rectangle {
      id: anchor
      width: 30
      height: 30
    }
  }
  DisplayPopup {
    id: popup
    visible: true
    anchor.item: anchor
    service: fixture
    layoutService: fixture
  }
  Timer { interval: 200; running: true; onTriggered: testRoot.ready = true }
  TestCase {
    name: "DisplayPopup"
    when: testRoot.ready && Quickshell.env("DISPLAY_POPUP_PREVIEW") !== "1"
    function check(value, message) {
      if (!value) console.error("Display popup assertion:", qtest_results.functionName, message || "condition failed");
      verify(value, message || "condition failed");
    }
    function equal(actual, expected) {
      if (actual !== expected) console.error("Display popup comparison:", qtest_results.functionName, String(actual), "expected", String(expected));
      compare(actual, expected);
    }
    function child(name) {
      const item = qtest_results.findChild(popup, name);
      check(item !== null, name);
      return item;
    }
    function capture(path) {
      testRoot.captured = false;
      check(child("displayPopupFrame").grabToImage(result => testRoot.captured = result.saveToFile(path)));
      tryCompare(testRoot, "captured", true);
    }
    function test_normal_popup_does_not_scroll_on_hover_or_slider_input() {
      const viewport = child("displayPopupViewport");
      const bar = child("displayPopupScrollBar");
      const slider = child("displayWarmthSlider");
      check(viewport.contentHeight <= viewport.height, "A fully expanded popup must fit all its content");
      equal(bar.policy, ScrollBar.AlwaysOff);
      check(!bar.visible);
      const contentWidth = viewport.contentItem.children[0].width;
      mouseMove(viewport, 1, viewport.height / 2);
      mouseMove(viewport, viewport.width - 1, viewport.height / 2);
      mousePress(slider, slider.width / 2, slider.height / 2);
      mouseMove(slider, slider.width - 8, slider.height / 2, 30);
      check(slider.pressed);
      check(!bar.visible);
      mouseRelease(slider, slider.width - 8, slider.height / 2);
      check(fixture.temperature > 4000);
      equal(viewport.contentY, 0);
      equal(viewport.contentItem.children[0].width, contentWidth);
      check(!bar.visible);
      capture("/tmp/quickshell-display-popup.png");
    }
    function test_short_screen_scrollbar_is_stable_and_only_shown_for_overflow() {
      popup.maximumHeight = 360;
      wait(100);
      const viewport = child("displayPopupViewport");
      const bar = child("displayPopupScrollBar");
      equal(popup.implicitHeight, 360);
      check(viewport.contentHeight > viewport.height);
      equal(bar.policy, ScrollBar.AlwaysOn);
      check(bar.visible);
      const contentWidth = viewport.contentItem.children[0].width;
      mouseMove(viewport, 1, viewport.height / 2);
      mouseMove(viewport, viewport.width - 1, viewport.height / 2);
      equal(viewport.contentItem.children[0].width, contentWidth);
      viewport.contentY = viewport.contentHeight - viewport.height;
      wait(100);
      check(viewport.atYEnd);
      capture("/tmp/quickshell-display-popup-compact.png");
      popup.maximumHeight = 720;
      wait(100);
      equal(bar.policy, ScrollBar.AlwaysOff);
      check(!bar.visible);
    }
    function cleanupTestCase() {
      if (qtest_results.failCount) console.error("DISPLAY_POPUP_TEST_FAIL");
      else console.log("DISPLAY_POPUP_TEST_PASS", "no phantom scrolling or slider-induced scrollbar, stable compact scrolling");
      Qt.quit();
    }
  }
}
