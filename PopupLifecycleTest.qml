import Quickshell
import Quickshell.Io
import QtQuick
import QtTest

Scope {
  id: testRoot
  property var shell: null
  property bool ready: false
  property bool capturesFinished: false
  property int captureIndex: 0
  property string captureName: ""
  property int captureTicks: 0
  property var captureNames: ["system", "volume", "microphone", "clock", "display"]

  Component.onCompleted: {
    const component = Qt.createComponent("shell.qml");
    if (component.status !== Component.Ready) throw new Error(component.errorString());
    shell = component.createObject(testRoot, { niriMsgBin: "", metricsBin: "", workspaceThumbnailBin: "" });
    const displayLayout = lifecycleTests.child(shell, "displayLayoutService");
    displayLayout.executable = String(Qt.resolvedUrl("tests/fake-displayctl")).replace(/^file:\/\//, "");
    displayLayout.configPath = "";
  }
  Timer { interval: 500; running: true; onTriggered: testRoot.ready = true }

  Process { id: cursor }

  QtObject {
    id: testAudio
    property real volume: 1
    property bool muted: false
  }

  Process {
    id: screenshot
    onExited: code => {
      if (code !== 0) {
        console.error("POPUP_LIFECYCLE_TEST_FAIL screenshot", testRoot.captureName, code);
        Qt.quit();
        return;
      }
      lifecycleTests.widget(testRoot.captureName).open = false;
      testRoot.captureName = "";
      testRoot.captureIndex++;
    }
  }

  Timer {
    id: captureTimer
    interval: 100
    repeat: true
    onTriggered: {
      if (screenshot.running) return;
      if (testRoot.captureName === "") {
        if (testRoot.captureIndex === testRoot.captureNames.length) {
          stop();
          testRoot.capturesFinished = true;
          return;
        }
        testRoot.captureName = testRoot.captureNames[testRoot.captureIndex];
        const widget = lifecycleTests.widget(testRoot.captureName);
        const position = widget.mapToGlobal(widget.width / 2, widget.height / 2);
        cursor.exec(["swaymsg", "seat seat0 cursor set " + Math.round(position.x) + " " + Math.round(position.y)]);
        widget.open = true;
        testRoot.captureTicks = 0;
      } else {
        // Keep the synthetic hover alive while popup layout settles.
        lifecycleTests.widget(testRoot.captureName).entered();
        if (++testRoot.captureTicks >= 5) {
          const bar = lifecycleTests.child(testRoot.shell, "bar-HEADLESS-1");
          const loader = lifecycleTests.child(bar, testRoot.captureName + "PopupLoader");
          if (!loader.active || loader.item === null || !loader.item.visible) {
            console.error("POPUP_LIFECYCLE_TEST_FAIL hidden screenshot", testRoot.captureName);
            stop();
            Qt.quit();
            return;
          }
          console.log("POPUP_CAPTURE", testRoot.captureName, loader.item.width, loader.item.height, loader.item.implicitHeight, loader.item.contentItem.height);
          screenshot.exec(["grim", "-o", "HEADLESS-1", "/tmp/quickshell-menu-" + testRoot.captureName + ".png"]);
        }
      }
    }
  }

  TestCase {
    id: lifecycleTests
    name: "PopupLifecycle"
    when: testRoot.ready
    property string phase: "startup"

    function child(parent, name) {
      // Scope's child list cannot be counted by QtTest's visual-tree helper.
      const object = qtest_results.findChild(parent, name);
      verify(object !== null, name);
      return object;
    }

    function widget(name) {
      const bar = child(testRoot.shell, "bar-HEADLESS-1");
      return child(bar, name === "system" ? "systemInfoWidget" : name + "Widget");
    }

    function test_lifecycle() {
      try { lifecycle(); }
      catch (error) {
        console.error("POPUP_LIFECYCLE_ERROR", phase, error.stack);
        throw error;
      }
    }

    function lifecycle() {
      const shell = testRoot.shell;
      verify(shell !== null);
      const bar = child(shell, "bar-HEADLESS-1");
      const secondBar = child(shell, "bar-HEADLESS-2");
      const activity = child(shell, "popupActivity");
      const sharing = child(shell, "audioShare");
      sharing.executable = Qt.resolvedUrl("tests/audio-share-fixture").toString().substring(7);
      const weather = child(shell, "weatherProcess");
      weather.command = ["sh", "-c", "sleep 2"];
      const weatherTimer = child(shell, "weatherRefreshTimer");
      const clockTimer = child(shell, "clockTimer");
      const thumbnailTimer = child(shell, "workspaceThumbnailRefreshTimer");
      const audio = child(shell, "audioService");
      const processes = child(shell, "processService");
      const names = ["workspace", "system", "media", "volume", "notification", "microphone", "power", "clock", "display"];

      for (const name of names) {
        compare(child(bar, name + "PopupLoader").item, null, name);
        compare(child(secondBar, name + "PopupLoader").item, null, name);
      }
      verify(!activity.systemActive && !activity.clockActive && !activity.volumeActive);
      verify(!weather.running && !weatherTimer.running && !processes.running);
      verify(clockTimer.interval > 1000);
      compare(audio.trackedNodes.length, 2);
      tryCompare(audio, "ready", true);
      tryVerify(() => shell.volume.ready && shell.microphone.ready);

      shell.weather = { ready: true, days: [], today: [] };
      shell.weatherUpdatedAt = Date.now();
      const workspace = child(bar, "workspaceWidget");
      workspace.hoveredWorkspace = { output: "HEADLESS-1", idx: 1, is_active: false };
      for (const name of names) {
        phase = name;
        const loader = child(bar, name + "PopupLoader");
        const widget = child(bar, name === "system" ? "systemInfoWidget" : name + "Widget");
        widget.open = true;
        // No MPRIS player exists on the isolated session bus; still instantiate its component.
        if (name === "media") loader.active = true;
        tryVerify(() => loader.item !== null);
        phase = name + " visible";
        if (name !== "media") {
          tryCompare(loader.item, "visible", true);
          wait(250);
        }
        widget.open = false;
        phase = name + " closed";
        if (name === "media") loader.active = false;
        tryCompare(loader, "active", false);
        compare(loader.item, null);
        wait(100);
        widget.open = true;
        phase = name + " reopen";
        if (name === "media") loader.active = true;
        tryVerify(() => loader.item !== null);
        wait(100);
        widget.open = false;
        if (name === "media") loader.active = false;
        compare(loader.item, null);
        wait(100);
      }

      phase = "multiple output process menus";
      shell.systemInfoTab = "processes";
      const system = child(bar, "systemInfoWidget");
      const secondSystem = child(secondBar, "systemInfoWidget");
      system.open = true;
      secondSystem.open = true;
      verify(activity.processesActive);
      tryCompare(processes, "ready", true, 10000);
      const processPanel = child(child(bar, "systemPopupLoader").item, "processPanel");
      verify(processPanel.items.length > 0);
      processPanel.openProcess(processPanel.items[0]);
      verify(processPanel.current !== null);
      if (processPanel.parentProcess) {
        const parentPid = processPanel.parentProcess.pid;
        processPanel.openProcess(processPanel.parentProcess);
        compare(processPanel.current.pid, parentPid);
        processPanel.back();
      }
      verify(processPanel.selection !== null);
      shell.systemInfoTab = "overview";
      compare(processPanel.selection, null);
      verify(!activity.processesActive);
      shell.systemInfoTab = "processes";
      verify(activity.processesActive);
      system.open = false;
      verify(activity.processesActive);
      secondSystem.open = false;
      verify(!activity.processesActive);
      tryCompare(processes, "running", false);

      phase = "multiple output clock menus";
      const clock = child(bar, "clockWidget");
      const secondClock = child(secondBar, "clockWidget");
      shell.currentDateTime = new Date(2000, 0, 1);
      clock.open = true;
      verify(shell.currentDateTime.getFullYear() === new Date().getFullYear());
      compare(clockTimer.interval, 1000);
      verify(weatherTimer.running);
      secondClock.open = true;
      clock.open = false;
      verify(activity.clockActive && weatherTimer.running);
      secondClock.open = false;
      verify(!activity.clockActive && !weatherTimer.running);
      verify(clockTimer.interval > 1000);

      phase = "cancel hidden work";
      shell.weather = { ready: false, days: [], today: [] };
      shell.refreshWeather();
      verify(!weather.running);
      clock.open = true;
      tryCompare(weather, "running", true);
      clock.open = false;
      tryCompare(weather, "running", false);
      workspace.open = true;
      thumbnailTimer.start();
      verify(thumbnailTimer.running);
      workspace.open = false;
      verify(!thumbnailTimer.running);
      verify(!sharing.active);
      compare(audio.trackedNodes.length, 2);

      for (const recording of [false, true]) {
        phase = (recording ? "recording" : "playback") + " app volume boost";
        const menu = recording ? "microphone" : "volume";
        const prefix = recording ? "microphone" : "mixer";
        const action = recording ? "Microphone" : "Mixer";
        const audioWidget = widget(menu);
        audioWidget.open = true;
        const popup = child(bar, menu + "PopupLoader");
        tryVerify(() => popup.item !== null && popup.item.visible);
        const apps = child(popup.item, recording ? "recordingApps" : "playbackApps");
        const mediaClass = recording ? "Stream/Input/Audio" : "Stream/Output/Audio";
        testAudio.volume = 1;
        const app = { name: "Boost test", node: { properties: { "media.class": mediaClass }, audio: testAudio } };
        apps.model = [app];
        tryVerify(() => apps.itemAt(0) !== null);
        const row = apps.itemAt(0);
        const slider = child(row, prefix + "Slider");
        const percent = child(row, prefix + "Percent");
        const unityMark = child(row, prefix + "UnityMark");
        try {
          compare(slider.to, 2);
          verify(unityMark.visible);
          audio.setVolume(app, 1.5);
          tryCompare(slider, "value", 1.5);
          compare(percent.text, "150%");
          shell["set" + action + "Volume"](app, 2);
          compare(shell["pending" + action + "Volume"].volume, 2);
          shell["finish" + action + "Drag"]();
          tryCompare(slider, "value", 2);
          compare(percent.text, "200%");
          slider.value = 1.75;
          slider.moved();
          compare(testAudio.volume, 1.75);
          compare(percent.text, "175%");
          mousePress(slider, slider.width / 2, slider.height / 2);
          verify(shell[prefix + "Dragging"]);
          mouseMove(slider, slider.width - 1, slider.height / 2, 20);
          mouseRelease(slider, slider.width - 1, slider.height / 2);
          verify(!shell[prefix + "Dragging"]);
          tryCompare(testAudio, "volume", 2);
          compare(percent.text, "200%");
          const deviceClass = recording ? "Audio/Source" : "Audio/Sink";
          row.item = { node: { properties: { "media.class": deviceClass }, audio: testAudio } };
          compare(slider.to, 1);
          verify(!unityMark.visible);
        } finally {
          shell["finish" + action + "Drag"]();
          audioWidget.open = false;
        }
      }
    }
    function cleanupTestCase() {
      if (qtest_results.failCount > 0) {
        console.error("POPUP_LIFECYCLE_TEST_FAIL", phase);
        Qt.quit();
      } else {
        testRoot.shell.systemInfoTab = "overview";
        testRoot.shell.weather = { ready: true, days: [], today: [] };
        testRoot.shell.weatherUpdatedAt = Date.now();
        captureTimer.start();
      }
    }
  }

  TestCase {
    name: "PopupRendering"
    when: testRoot.capturesFinished
    function test_captures() {
      compare(testRoot.captureIndex, 5);
      console.log("POPUP_LIFECYCLE_TEST_PASS", "18 unloaded popups, all nine types reopened, five captures");
    }
    function cleanupTestCase() {
      if (qtest_results.failCount > 0) console.error("POPUP_LIFECYCLE_TEST_FAIL screenshots");
      Qt.quit();
    }
  }
}
