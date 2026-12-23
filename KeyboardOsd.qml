import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Io
import "LayoutModel.js" as Model

Item {
  id: root

  readonly property string pluginVersion: "1.1.0"
  property string layout: ""
  property bool showing: false
  property bool overlayEnabled: true
  property bool expanded: false
  property int displayMs: 1100
  property string keyboardName: ""
  property var saved: ({ mode: "mru", recent: [] })
  property var selection: null
  property var queue: []
  property string reading: ""
  property var targets: []
  property int requestedIndex: -1
  readonly property var names: Model.layoutNames(rules.text())

  FileView {
    id: rules
    path: "/usr/share/X11/xkb/rules/evdev.lst"
    printErrors: false
  }

  FileView {
    id: history
    path: Quickshell.statePath("alexbic.keyboard-osd.json")
    printErrors: false
    blockLoading: true
    atomicWrites: true
  }

  Component.onCompleted: {
    saved = Model.restore(history.text())
    enqueue("sync")
  }

  function save(next) {
    if (JSON.stringify(saved) === JSON.stringify(next)) return
    saved = next
    history.setText(JSON.stringify(saved) + "\n")
  }

  function showLabel(label) {
    if (!label) return
    layout = label
    showing = true
    hideTimer.restart()
  }

  function cancel() {
    expanded = false
    selection = null
  }

  function openMenu() {
    if (!selection || expanded) return
    expanded = true
    hideTimer.stop()
    showing = false
    layout = ""
  }

  function menuAction(action, index = -1) {
    if (!expanded || !selection || requestedIndex >= 0 || reading === "confirm") return
    if (action === "commit" || action === "cancel") {
      enqueue(action)
    } else if (action === "next" || action === "back") {
      selection = Model.step(selection, action === "next" ? 1 : -1)
    } else if (action === "pick" && index >= 0 && index < selection.order.length) {
      selection = Object.assign({}, selection, { cursor: index })
    } else if (action === "mode" || action === "mru" || action === "cycle") {
      const mode = action === "mode" ? (selection.mode === "cycle" ? "mru" : "cycle") : action
      selection = Model.changeMode(selection, saved, mode)
    }
  }

  function toggleLayout() {
    if (expanded || reading === "settings" || queue.includes("settings")) return
    enqueue("next")
    enqueue("commit")
  }

  // Serialize requests across asynchronous compositor reads and writes.
  function enqueue(action) {
    if (action === "sync" && queue[queue.length - 1] === "sync") return
    if (queue.length >= 64) {
      queue = ["cancel", "sync"]
      return
    }
    queue.push(action)
    pump()
  }

  function pump() {
    while (!reading && requestedIndex < 0 && queue.length) {
      const action = queue.shift()
      if (action === "cancel") {
        cancel()
      } else if (action === "commit") {
        if (!selection) continue
        if (expanded && selection.mode !== saved.mode)
          save({ mode: selection.mode, recent: saved.recent })
        const choice = selection.order[selection.cursor]
        if (selection.cursor === 0) {
          if (expanded) showLabel(choice.label)
          cancel()
          continue
        }
        // Keep the current surface up while Hyprland applies the selection.
        // Only the confirmed layout should replace the chooser.
        targets = selection.keyboards.slice()
        requestedIndex = choice.index
        applyNext()
      } else {
        readDevices(action)
      }
    }
  }

  function readDevices(reason) {
    reading = reason
    query.running = true
  }

  function received(text) {
    const reason = reading
    reading = ""
    const seat = Model.snapshot(text, keyboardName, names)
    if (!seat) {
      cancel()
    } else {
      save(Model.observe(seat, saved))
      if (reason === "next" || reason === "settings") {
        selection = Model.start(seat, saved, reason === "settings" ? 0 : 1)
        if (reason === "settings") openMenu()
      } else if (reason === "confirm") {
        showLabel(seat.maps[seat.active].label)
        cancel()
      }
    }
    pump()
  }

  function applyNext() {
    if (!targets.length) {
      requestedIndex = -1
      readDevices("confirm")
      return
    }
    // Separate argv entries keep keyboard names out of the shell.
    change.command = ["timeout", "1", "hyprctl", "switchxkblayout", "--", targets.shift(), String(requestedIndex)]
    change.running = true
  }

  Process {
    id: query
    command: ["timeout", "1", "hyprctl", "-j", "devices"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.received(text)
    }
  }

  Process {
    id: change
    onExited: Qt.callLater(root.applyNext)
  }

  IpcHandler {
    target: "wiz.keyboard-osd"
    function version(): string { return root.pluginVersion }
    function switchingMode(): string { return root.saved.mode }
    function test(value: string): string {
      root.showLabel(Model.labelFor(value))
      return "ok"
    }
    function mode(value: string): string {
      if (value !== "cycle" && value !== "mru") return "expected mru or cycle"
      if (root.expanded) root.cancel()
      root.save({ mode: value, recent: root.saved.recent })
      return value
    }
    function toggle(): void {
      root.toggleLayout()
    }
  }

  function handleEvent(name, data) {
    if (name === "custom") {
      if (data === "alexbic.keyboard-osd:toggle") {
        toggleLayout()
        return
      }
      if (data === "alexbic.keyboard-osd:settings" && !expanded &&
          reading !== "settings" && !queue.includes("settings")) enqueue("settings")
    } else if (name === "configreloaded") {
      queue = []
      keyboardName = ""
      enqueue("cancel")
      enqueue("sync")
    } else if (name === "activelayout") {
      const comma = data.indexOf(",")
      if (comma < 1) return
      const keyboard = data.slice(0, comma)
      if (!Model.isKeyboard(keyboard)) return
      keyboardName = keyboard
      // Our own changes are confirmed once after the last keyboard responds.
      if (requestedIndex >= 0 || reading === "confirm") return
      showLabel(Model.labelFor(data.slice(comma + 1)))
      if (selection || reading === "next" || reading === "settings") {
        queue = []
        enqueue("cancel")
      }
      enqueue("sync")
    }
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (event) root.handleEvent(event.name, event.data)
    }
  }

  Timer {
    id: hideTimer
    interval: root.displayMs
    onTriggered: root.showing = false
  }
  // Quickshell registers the concrete Wayland window at runtime.
  // qmllint disable uncreatable-type
  PanelWindow {
    // qmllint enable uncreatable-type
    visible: root.overlayEnabled && (root.showing || root.expanded || card.opacity > 0)
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    WlrLayershell.namespace: "wiz-keyboard-osd"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: root.expanded ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore
    mask: Region { item: root.expanded ? card : null }

    LayoutCard {
      id: card
      pluginVersion: root.pluginVersion
      anchors.centerIn: parent
      label: root.layout
      shown: root.showing || root.expanded
      selection: root.expanded ? root.selection : null
      focus: root.expanded
      onAction: (name, index) => root.menuAction(name, index)
      Keys.onPressed: event => handleKey(event)
    }
  }
}
