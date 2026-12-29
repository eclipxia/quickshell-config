import Quickshell
import QtQuick
import QtTest

Scope {
  AudioService { id: audio }

  TestCase {
    name: "AudioVolume"

    function test_limits_data() {
      return [
        { tag: "playback app", mediaClass: "Stream/Output/Audio", maximum: 2 },
        { tag: "output device", mediaClass: "Audio/Sink", maximum: 1 },
        { tag: "microphone", mediaClass: "Audio/Source", maximum: 1 },
        { tag: "recording app", mediaClass: "Stream/Input/Audio", maximum: 2 },
        { tag: "unknown", mediaClass: "", maximum: 1 }
      ];
    }

    function test_limits(data) {
      const item = { node: { properties: { "media.class": data.mediaClass }, audio: { volume: 0 } } };
      compare(audio.volumeLimit(item), data.maximum);
      for (const level of [0, 0.5, 1, 1.5, 2, 3, -1, NaN, Infinity]) {
        audio.setVolume(item, level);
        const expected = Number.isFinite(level) ? Math.max(0, Math.min(data.maximum, level)) : 0;
        compare(item.node.audio.volume, expected, data.tag + " at " + level);
      }
    }

    function test_missing_node() {
      for (const item of [null, {}, { node: null }, { node: {} }]) {
        compare(audio.volumeLimit(item), 1);
        audio.setVolume(item, 2);
      }
    }

    function cleanupTestCase() {
      if (qtest_results.failCount > 0) console.error("AUDIO_VOLUME_TEST_FAIL");
      else console.log("AUDIO_VOLUME_TEST_PASS");
      Qt.quit();
    }
  }
}
