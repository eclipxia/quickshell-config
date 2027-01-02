pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// App launcher. Type to filter, arrows or Ctrl+J/K move, Enter or a click starts the app,
// Esc or a click outside closes. A leading / lists commands instead; add new
// ones to `commands`.
PanelWindow {
  id: menu

  required property var theme
  required property string niriMsgBin
  property string fzgMenuBin: Quickshell.shellDir + "/bin/fzg-menu"
  property string launcherMenuBin: Quickshell.shellDir + "/bin/launcher-menu"
  property string flakeSearchBin: Quickshell.shellDir + "/bin/flake-search"
  // a command's list while one is open: { title, lines, label, choose, search }.
  // With `search` (query => command) the command filters, with `live`
  // (query => items) the items are made from the query, else we filter.
  property var picker: null
  readonly property var results: !visible ? []
    : picker ? matches(picker, input.text)
    : input.text.startsWith("/") ? findCommands(input.text.slice(1))
    : search(input.text).map(entry => ({ "label": entry.name, "icon": entry.icon, "run": () => launch(entry) }))

  // some commands need a system flake, NixOS, or the fzg shell functions
  readonly property bool foreign: Quickshell.env("QS_FOREIGN") === "1"
  readonly property bool hasFlake: !foreign || !!Quickshell.env("QS_FLAKE_DIR")
  readonly property bool hasFzg: !!Quickshell.env("FZG_PATHS")
  readonly property var unavailable: [].concat(
    hasFzg ? [] : ["fzg", "fzp", "fzsp"],
    hasFlake ? [] : ["update", "pkg", "option"],
    foreign ? ["rebuild"] : [])

  readonly property var commands: [
    command("fzg", "pick a repo and branch, open it in tmux", () => pickRepo()),
    command("fzp", "open a terminal in a project", () => pickProject("fzp", "Project")),
    command("fzsp", "open a terminal in a school project", () => pickProject("fzsp", "School project")),
    command("tmux", "reattach to a tmux session", () => menuPick("tmux", "Session")),
    command("win", "jump to a window", () => menuPick("win", "Window")),
    command("rebuild", "switch to the flake, with local input changes", () => menuDo(["rebuild"])),
    command("update", "update a flake input", () => menuPick("update", "Input")),
    command("pkg", "search packages of the system flake", () => searchFlake("pkg", "Packages")),
    command("option", "search the options of every host", () => searchFlake("option", "Options")),
    command("run", "run a package without installing it", () => ask("Package and arguments",
      query => [{ "label": "nix run " + query, "run": () => menuDo(["run", query]) }])),
    command("calc", "calculate, Enter copies", () => ask("2560*1440", query => calculate(query))),
    command("emoji", "search and copy an emoji", () => menuPick("emoji", "Emoji")),
    command("keys", "search the niri keybinds", () => menuPick("keys", "Keybind")),
    command("kill", "stop a process", () => menuPick("kill", "Process", confirmKill)),
    command("wall", "change the wallpaper until next login", () => {
      menuPick("wall", "Wallpaper");
      // rows are "path<TAB>name": show a preview of the path
      picker = Object.assign({}, picker, { "image": line => "file://" + line.split("\t")[0].split("/").map(encodeURIComponent).join("/") });
    })
  ].filter(item => !unavailable.includes(item.name))

  function command(name, description, run) {
    return { "name": name, "label": "/" + name + "  —  " + description, "run": run };
  }

  // names starting with the text come first, so Enter runs what was typed
  function findCommands(text) {
    const query = text.trim().toLowerCase();
    const found = filter(commands, text);
    return found.filter(item => item.name.startsWith(query)).concat(found.filter(item => !item.name.startsWith(query)));
  }

  function menuDo(args) {
    // bash, not niri's spawn: these helpers open their own windows
    run(["bash", launcherMenuBin, "do"].concat(args));
  }

  // picks from the helper's "value<TAB>label" rows
  function menuPick(name, title, choose, arg) {
    pick(title, ["bash", launcherMenuBin, "list", name].concat(arg ? [arg] : []),
      line => line.slice(line.indexOf("\t") + 1),
      line => {
        const value = line.slice(0, line.indexOf("\t"));
        if (choose) choose(value, line.slice(line.indexOf("\t") + 1));
        else menuDo([name, value]);
      });
  }

  function pickProject(name, title) {
    menuPick(name, title, dir => menuPick("subdirs", "Folder", sub => menuDo([name, dir, sub]), dir));
  }

  function confirmKill(pid, label) {
    picker = { "title": "Enter stops it, Esc goes back", "lines": [label], "label": line => "Stop " + line,
      "choose": () => menuDo(["kill", pid]) };
    input.text = "";
  }

  // free text: the results are made from what is typed
  function ask(title, live) {
    picker = { "title": title, "lines": [], "live": live };
    input.text = "";
  }

  function calculate(query) {
    // only numbers and operators reach eval
    if (!/^[\d\s.+\-*\/%()^]+$/.test(query)) return [];
    let value;
    try {
      value = eval(query.replace(/\^/g, "**"));
    } catch (error) {
      return [];
    }
    return [{ "label": "= " + value, "run": () => {
      Quickshell.execDetached(["wl-copy", "--", String(value)]);
      menu.visible = false;
    } }];
  }

  anchors {
    top: true
    bottom: true
    left: true
    right: true
  }
  exclusionMode: ExclusionMode.Ignore
  color: "transparent"
  visible: false
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.keyboardFocus: visible ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
  WlrLayershell.namespace: "quickshell-launcher"

  // build the /pkg and /option indexes ahead of the first search
  Component.onCompleted: if (hasFlake) Quickshell.execDetached(["bash", flakeSearchBin, "warm"])

  function toggle(outputName) {
    if (visible) {
      visible = false;
      return;
    }
    const target = Quickshell.screens.find(candidate => candidate.name === outputName) || Quickshell.screens[0];
    if (!target) return;
    screen = target;
    reset();
    visible = true;
    list.currentIndex = 0;
    input.forceActiveFocus();
  }

  function reset() {
    picker = null;
    debounce.stop();
    lister.running = false;
    input.text = "";
  }

  function filter(items, text) {
    const query = text.trim().toLowerCase();
    return items.filter(item => item.label.toLowerCase().includes(query));
  }

  function matches(current, text) {
    if (current.live) return text.trim() ? current.live(text.trim()) : [];
    const items = current.lines.map(line => ({ "label": current.label(line), "run": () => current.choose(line),
      "sub": current.sub ? current.sub(line) : undefined, "detail": current.detail ? current.detail(line) : undefined,
      "image": current.image ? current.image(line) : undefined }));
    return current.search ? items : filter(items, text);
  }

  // "name<TAB>description" results; picking one copies the name
  function searchFlake(kind, title) {
    picker = {
      "title": title + "",
      "lines": [],
      "label": line => line.split("\t")[0],
      "sub": line => readable(line.split("\t")[1] || "").replace(/\s+/g, " "),
      "detail": line => line.split("\t")[0] + "\n\n" + readable(line.split("\t")[1] || ""),
      "choose": line => {
        Quickshell.execDetached(["wl-copy", "--", line.split("\t")[0]]);
        menu.visible = false;
      },
      "search": query => ["bash", flakeSearchBin, kind, query]
    };
    input.text = "";
  }

  // undo the index's line breaks and drop the manual's markup
  function readable(text) {
    return text.replace(/\x1f/g, "\n").replace(/\{[a-z]+\}`/g, "`").replace(/^:::.*$/gm, "")
      .replace(/\]\(#[^)]*\)/g, "]").replace(/\n{3,}/g, "\n\n").trim();
  }

  function runSearch() {
    if (!picker || !picker.search || input.text.trim().length < 2) return;
    // a running search reports back, then the newer query is run
    if (lister.running) return;
    lister.query = input.text.trim();
    lister.command = picker.search(lister.query);
    lister.running = true;
  }

  Timer {
    id: debounce
    interval: 60
    onTriggered: menu.runSearch()
  }

  // shows the lines `command` prints; choose(line) runs when one is picked
  function pick(title, command, label, choose) {
    picker = { "title": title, "lines": [], "label": label, "choose": choose };
    input.text = "";
    lister.command = command;
    lister.running = true;
  }

  function pickRepo() {
    const home = Quickshell.env("HOME");
    pick("Repository", ["bash", fzgMenuBin, "repos"],
      path => path.startsWith(home + "/") ? "~" + path.slice(home.length) : path,
      repo => pickBranch(repo));
  }

  function pickBranch(repo) {
    pick("Branch", ["bash", fzgMenuBin, "branches", repo], branch => branch,
      branch => run(["bash", fzgMenuBin, "open", repo, branch]));
  }

  Process {
    id: lister
    property string query: ""
    onExited: if (menu.picker && menu.picker.search && input.text.trim() !== query) debounce.restart()
    stdout: StdioCollector {
      onStreamFinished: {
        if (!menu.picker) return;
        menu.picker = Object.assign({}, menu.picker, { "lines": text.split("\n").filter(line => line) });
        list.currentIndex = 0;
      }
    }
  }

  // names starting with the query first, then names containing it, then the rest
  function search(text) {
    const query = text.trim().toLowerCase();
    function rank(entry) {
      const name = entry.name.toLowerCase();
      if (name.startsWith(query)) return 0;
      if (name.includes(query)) return 1;
      const other = [entry.genericName, entry.comment, entry.id].concat(Array.from(entry.keywords));
      return other.join(" ").toLowerCase().includes(query) ? 2 : 3;
    }
    return Array.from(DesktopEntries.applications.values)
      .map(entry => ({ "entry": entry, "rank": rank(entry) }))
      .filter(item => item.rank < 3)
      .sort((a, b) => a.rank - b.rank || a.entry.name.localeCompare(b.entry.name))
      .map(item => item.entry);
  }

  function launch(entry) {
    if (!entry) return;
    let command = Array.from(entry.command);
    if (entry.runInTerminal) command = ["kitty", "--"].concat(command);
    if (entry.workingDirectory) command = ["env", "-C", entry.workingDirectory].concat(command);
    run(command);
  }

  function run(command) {
    // Through niri, apps get the session's environment and survive a bar restart.
    if (Quickshell.env("NIRI_SOCKET")) command = ["sh", menu.niriMsgBin, "action", "spawn", "--"].concat(command);
    Quickshell.execDetached(command);
    menu.visible = false;
  }

  component Label: Text {
    color: menu.theme.cFg
    font.family: menu.theme.fontFamily
    font.pixelSize: 13
    textFormat: Text.PlainText
    verticalAlignment: Text.AlignVCenter
    elide: Text.ElideRight
  }

  MouseArea {
    anchors.fill: parent
    onClicked: menu.visible = false
  }

  Rectangle {
    anchors.centerIn: parent
    width: 760
    height: 600
    color: menu.theme.cSurface
    border.width: 1
    border.color: menu.theme.cLine

    // keeps clicks on the card from reaching the backdrop
    MouseArea {
      anchors.fill: parent
    }

    ColumnLayout {
      anchors.fill: parent
      anchors.margins: 12
      spacing: 8

      TextField {
        id: input
        Layout.fillWidth: true
        placeholderText: menu.picker ? menu.picker.title : "Search apps, or / for commands"
        placeholderTextColor: menu.theme.cMuted
        color: menu.theme.cFg
        font.family: menu.theme.fontFamily
        font.pixelSize: 14
        background: Rectangle {
          color: "transparent"
          border.width: 1
          border.color: menu.theme.cLine
        }
        onTextChanged: {
          list.currentIndex = 0;
          // "/pkg firefox" typed in one go
          const typed = menu.picker ? null : text.match(/^\/(\S+) (.*)$/);
          const command = typed && menu.commands.find(item => item.name === typed[1]);
          if (command) {
            command.run();
            text = typed[2];
          }
          if (menu.picker && menu.picker.search) debounce.restart();
        }
        onAccepted: if (menu.results[list.currentIndex]) menu.results[list.currentIndex].run()
        // Esc leaves a command's list first, then closes
        Keys.onEscapePressed: {
          if (menu.picker) menu.reset();
          else menu.visible = false;
        }
        Keys.onDownPressed: list.incrementCurrentIndex()
        Keys.onUpPressed: list.decrementCurrentIndex()
        Keys.onPressed: event => {
          if (!(event.modifiers & Qt.ControlModifier)) return;
          if (event.key === Qt.Key_J) list.incrementCurrentIndex();
          else if (event.key === Qt.Key_K) list.decrementCurrentIndex();
          else return;
          event.accepted = true;
        }
      }

      ListView {
        id: list
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        model: menu.results
        highlightMoveDuration: 0
        keyNavigationWraps: true
        ScrollBar.vertical: ScrollBar {}

        delegate: Rectangle {
          id: row
          required property var modelData
          required property int index
          width: list.width - 8
          readonly property bool preview: !!modelData.image
          readonly property bool twoLines: !!modelData.sub
          height: preview ? 80 : twoLines ? 46 : 36
          color: ListView.isCurrentItem || area.containsMouse ? menu.theme.cHover : "transparent"

          Image {
            id: thumbnail
            visible: row.preview
            anchors.left: parent.left
            anchors.leftMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            width: 128
            height: 72
            asynchronous: true
            fillMode: Image.PreserveAspectCrop
            sourceSize.width: 256
            source: row.modelData.image || ""
          }

          Image {
            id: icon
            anchors.left: parent.left
            anchors.leftMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            width: 24
            height: 24
            sourceSize: Qt.size(48, 48)
            visible: row.modelData.icon !== undefined
            source: !visible ? ""
              : row.modelData.icon.startsWith("/") ? "file://" + row.modelData.icon
              : Quickshell.iconPath(row.modelData.icon, true) || Quickshell.iconPath("application-x-executable")
          }

          Column {
            anchors.left: row.preview ? thumbnail.right : icon.visible ? icon.right : parent.left
            anchors.right: parent.right
            anchors.leftMargin: 10
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2

            Label {
              width: parent.width
              font.bold: row.twoLines
              text: row.modelData.label
            }

            Label {
              width: parent.width
              visible: row.twoLines
              color: menu.theme.cMuted
              font.pixelSize: 12
              text: row.modelData.sub || ""
            }
          }

          MouseArea {
            id: area
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: row.modelData.run()
          }
        }

        Label {
          anchors.centerIn: parent
          visible: list.count === 0
          text: lister.running ? "Loading…" : "Nothing matches"
          color: menu.theme.cMuted
        }
      }

      // the selected result in full
      Rectangle {
        readonly property var current: menu.results[list.currentIndex]
        Layout.fillWidth: true
        Layout.preferredHeight: 200
        visible: !!(current && current.detail)
        color: "transparent"
        border.width: 1
        border.color: menu.theme.cLine

        ScrollView {
          id: detailView
          anchors.fill: parent
          anchors.margins: 10
          clip: true
          contentWidth: availableWidth

          Text {
            width: detailView.availableWidth
            wrapMode: Text.Wrap
            textFormat: Text.PlainText
            color: menu.theme.cFg
            font.family: menu.theme.fontFamily
            font.pixelSize: 13
            text: detailView.parent.current ? detailView.parent.current.detail || "" : ""
          }
        }
      }
    }
  }
}
