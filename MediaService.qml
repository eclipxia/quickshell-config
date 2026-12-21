import Quickshell
import Quickshell.Services.Mpris

Scope {
  id: mediaService

  readonly property var player: selectPlayer()
  readonly property bool ready: player !== null
  readonly property string identity: player ? player.identity : ""
  readonly property string status: player ? MprisPlaybackState.toString(player.playbackState) : ""
  readonly property string playerName: player ? player.identity : ""
  readonly property string artist: player ? player.trackArtist : ""
  readonly property string title: player ? player.trackTitle : ""
  readonly property string album: player ? player.trackAlbum : ""

  function selectPlayer() {
    const players = Mpris.players.values || [];
    for (const player of players) {
      if (player.playbackState === MprisPlaybackState.Playing) {
        return player;
      }
    }
    for (const player of players) {
      if (player.playbackState === MprisPlaybackState.Paused) {
        return player;
      }
    }
    return null;
  }

  function run(action) {
    if (!player) {
      return;
    }

    if (action === "next" && player.canGoNext) {
      player.next();
    } else if (action === "previous" && player.canGoPrevious) {
      player.previous();
    } else if (action === "play-pause") {
      if (player.canTogglePlaying) {
        player.togglePlaying();
      } else if (player.isPlaying && player.canPause) {
        player.pause();
      } else if (!player.isPlaying && player.canPlay) {
        player.play();
      }
    }
  }
}
