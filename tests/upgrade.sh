#!/usr/bin/env bash
# Load the old panel first. Keep the same QML engine alive across the upgrade.
set -euo pipefail
if [[ ${1:-} != --isolated ]]; then
  work=$(mktemp -d /tmp/keyboard-osd.XXXXXXXX)
  trap 'rm -rf -- "$work"' EXIT
  env -i LANG=C.UTF-8 HOME="$work" XDG_RUNTIME_DIR="$work" PATH=/usr/bin:/bin \
    WLR_BACKENDS=headless WLR_RENDERER=pixman WLR_LIBINPUT_NO_DEVICES=1 \
    QT_QUICK_BACKEND=software QT_QPA_PLATFORM=wayland OMARCHY_PATH="$work" \
    timeout 30 bash "$0" --isolated
  exit
fi
[[ $HOME == /tmp/keyboard-osd.* && $XDG_RUNTIME_DIR == "$HOME" && $OMARCHY_PATH == "$HOME" ]]
plugin="$HOME/.config/omarchy/plugins/alexbic.keyboard-osd"
mkdir -p "$HOME/shell" "$HOME/bin" "$HOME/.config/hypr" "$plugin"
for module in Commons Ui; do ln -s "/usr/share/omarchy/shell/$module" "$HOME/shell/$module"; done
echo '-- synthetic' > "$HOME/.config/hypr/bindings.lua"
echo '{"id":"alexbic.keyboard-osd","version":"1.0.0","entryPoints":{"panel":"KeyboardOsd.qml"}}' > "$plugin/manifest.json"
cat > "$plugin/KeyboardOsd.qml" <<'QML'
import QtQuick
import Quickshell.Io
Item {
  IpcHandler {
    target: "wiz.keyboard-osd"
    function test(value: string): string { return "old" }
  }
}
QML
cat > "$HOME/shell/shell.qml" <<'QML'
import QtQuick
import Quickshell
import Quickshell.Io
ShellRoot {
  id: root
  property string dir: Quickshell.env("HOME") + "/.config/omarchy/plugins/alexbic.keyboard-osd/"
  Process {
    id: scan
    command: ["cat", root.dir + "manifest.json"]
    stdout: StdioCollector {
      onStreamFinished: panel.source = "file://" + root.dir + JSON.parse(text).entryPoints.panel
    }
  }
  Loader { id: panel; asynchronous: true; onLoaded: console.log("Loaded", source, typeof item.toggleLayout) }
  function loadPanel() {
    if (typeof Qt.clearComponentCache === "function") Qt.clearComponentCache()
    scan.running = true
  }
  Component.onCompleted: loadPanel()
  IpcHandler {
    target: "shell"
    function reloadPlugins(): void {
      panel.source = ""
      Qt.callLater(root.loadPanel)
    }
  }
}
QML
cat > "$HOME/bin/omarchy" <<'STUB'
#!/bin/bash
if [[ $2 == list ]]; then echo '[{"id":"alexbic.keyboard-osd","enabled":true}]'
else exec /usr/share/omarchy/bin/omarchy-plugin-validate "$3"; fi
STUB
cat > "$HOME/bin/hyprctl" <<'STUB'
#!/bin/bash
case "$*" in
  "eval "*) echo ok ;;
  "-j binds")
    if grep -q dofile "$HOME/.config/hypr/bindings.lua"; then echo '[{"description":"Keyboard Layout OSD: settings"}]'
    else echo '[]'; fi ;;
  "-j devices") echo '{"keyboards":[]}' ;;
  "configerrors"|"reload") ;;
  *) exit 1 ;;
esac
STUB
chmod +x "$HOME/bin/"*
export PATH="$HOME/bin:/usr/share/omarchy/bin:$PATH"
echo 'output * mode 800x500' > "$HOME/sway.conf"
sway -c "$HOME/sway.conf" >"$HOME/sway.log" 2>&1 &
sw=$!
trap 'kill "$sw" ${pid:-} 2>/dev/null || true; tail -15 "$HOME/qs.log" || true' EXIT
for i in {1..50}; do
  for sock in "$HOME"/wayland-*; do
    if [[ -S "$sock" ]]; then export WAYLAND_DISPLAY="${sock##*/}"; break 2; fi
  done
  sleep .05
done
[[ -n ${WAYLAND_DISPLAY:-} ]]
qs -p "$HOME/shell" --no-color >"$HOME/qs.log" 2>&1 &
pid=$!
old_panel() {
  for i in {1..30}; do
    if [[ $(omarchy-shell wiz.keyboard-osd test EN 2>/dev/null) == old ]]; then return; fi
    sleep .1
  done
  return 1
}
old_panel
echo 'Loaded 1.0.0 fixture'
python3 tools/trial.py </dev/null
[[ $(omarchy-shell wiz.keyboard-osd version) == "$(jq -r .version manifest.json)" ]]
python3 tools/trial.py --update
[[ $(omarchy-shell wiz.keyboard-osd switchingMode) == mru ]]
python3 tools/trial.py --restore
old_panel
echo 'Live upgrade and rollback passed'
