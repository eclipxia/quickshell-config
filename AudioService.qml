import Quickshell
import Quickshell.Services.Pipewire
import QtQml
import "Format.js" as Format

Scope {
  id: audioService

  property bool playbackActive: false
  property bool recordingActive: false
  readonly property bool ready: Pipewire.ready
  readonly property var defaultSink: Pipewire.defaultAudioSink
  readonly property var defaultSource: Pipewire.defaultAudioSource
  readonly property var sinks: playbackActive ? snapshotNodes("Audio/Sink", defaultSink) : []
  readonly property var sources: recordingActive ? snapshotNodes("Audio/Source", defaultSource) : []
  readonly property var playbackStreams: playbackActive ? snapshotNodes("Stream/Output/Audio", null) : []
  readonly property var recordingStreams: recordingActive ? snapshotNodes("Stream/Input/Audio", null) : []
  readonly property var trackedNodes: playbackActive || recordingActive
    ? Pipewire.nodes.values : [defaultSink, defaultSource]
  readonly property bool mixerReady: trackedNodes.every(node => !node || !node.audio || node.ready)

  function mediaClass(node) {
    return node && node.properties ? String(node.properties["media.class"] || "") : "";
  }

  function isMonitor(node) {
    if (!node || !node.properties) {
      return false;
    }

    return String(node.properties["stream.is-monitor"] || "false") === "true";
  }

  function nodeName(node) {
    if (!node) {
      return "";
    }

    const properties = node.properties || {};
    return properties["application.name"]
      || properties["media.name"]
      || node.description
      || node.nickname
      || node.name
      || ("Audio " + node.id);
  }

  function snapshotNodes(wantedClass, defaultNode) {
    const nodes = Pipewire.nodes.values || [];
    return nodes
      .filter(node => node && node.audio && node.ready && mediaClass(node) === wantedClass && !isMonitor(node))
      .map(node => ({
        "id": node.id,
        "name": nodeName(node),
        "default": defaultNode !== null && node === defaultNode,
        "node": node
      }))
      .sort((left, right) => {
        if (left.default !== right.default) {
          return left.default ? -1 : 1;
        }
        return left.name.localeCompare(right.name);
      });
  }

  function volumeLimit(item) {
    const kind = item ? mediaClass(item.node) : "";
    return kind === "Stream/Output/Audio" || kind === "Stream/Input/Audio" ? 2 : 1;
  }

  function setVolume(item, level) {
    if (item && item.node && item.node.audio) {
      item.node.audio.volume = Format.clamp(level, 0, volumeLimit(item));
    }
  }

  function toggleMute(item) {
    if (item && item.node && item.node.audio) {
      item.node.audio.muted = !item.node.audio.muted;
    }
  }

  function setDefaultSink(item) {
    if (item && item.node) {
      Pipewire.preferredDefaultAudioSink = item.node;
    }
  }

  function setDefaultSource(item) {
    if (item && item.node) {
      Pipewire.preferredDefaultAudioSource = item.node;
    }
  }

  PwObjectTracker {
    objects: audioService.trackedNodes
  }
}
