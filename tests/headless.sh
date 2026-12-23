#!/usr/bin/env bash
# Run from the repository root. No desktop session, actual devices or settings.
set -euo pipefail
if [[ ${1:-} != --isolated ]]; then
  work=$(mktemp -d /tmp/keyboard-osd.XXXXXXXX)
  trap 'rm -rf -- "$work"' EXIT
  if [[ ${1:-} == --interactive ]]; then
    display=${WAYLAND_DISPLAY:-wayland-1}
    if [[ $display != /* ]]; then display="${XDG_RUNTIME_DIR:-/run/user/$UID}/$display"; fi
    env -i LANG=C.UTF-8 HOME="$work" XDG_RUNTIME_DIR="$work" PATH=/usr/bin:/bin \
      WAYLAND_DISPLAY="$display" QT_QUICK_BACKEND=software QT_QPA_PLATFORM=wayland \
      bash "$0" --isolated --interactive
    exit
  fi
  env -i LANG=C.UTF-8 HOME="$work" XDG_RUNTIME_DIR="$work" PATH=/usr/bin:/bin \
    WLR_BACKENDS=headless WLR_RENDERER=pixman WLR_LIBINPUT_NO_DEVICES=1 \
    QT_QUICK_BACKEND=software QT_QPA_PLATFORM=wayland \
    timeout 28 bash "$0" --isolated "${1:-}"
  if [[ ${1:-} == --preview ]]; then
    preview=$(mktemp /tmp/keyboard-osd-preview.XXXXXXXX.png)
    cp "$work/menu.png" "$preview"
    echo "$preview"
  fi
  exit
fi
work="$HOME"
[[ $work == /tmp/keyboard-osd.* && $XDG_RUNTIME_DIR == "$work" ]]
mkdir "$work/config" "$work/bin"
cp KeyboardOsd.qml LayoutCard.qml LayoutModel.js "$work/config"
for module in Commons Ui; do
  ln -s "/usr/share/omarchy/shell/$module" "$work/config/$module"
done
cat >"$work/config/shell.qml" <<'QML'
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

ShellRoot {
  PanelWindow {
    visible: !!Quickshell.env("OSD_WALLPAPER")
    anchors { top: true; bottom: true; left: true; right: true }
    WlrLayershell.layer: WlrLayer.Background
    exclusionMode: ExclusionMode.Ignore
    color: "#101315"
    Image {
      // Frame the figure to the right of the centered settings panel.
      anchors.verticalCenter: parent.verticalCenter
      width: parent.width * 1.18
      height: parent.height
      source: Quickshell.env("OSD_WALLPAPER") || ""
      fillMode: Image.PreserveAspectCrop
    }
  }
  KeyboardOsd {
    id: osd
    property int openings: 0
    onExpandedChanged: if (expanded) openings++
  }
  IpcHandler {
    target: "fixture"
    function gesture(sequence: string): void {
      for (const action of sequence.split(",")) {
        if (action === "toggle" || action === "settings") osd.handleEvent("custom", "alexbic.keyboard-osd:" + action)
        else osd.menuAction(action)
      }
    }
    function layout(data: string): void {
      osd.handleEvent("activelayout", data)
    }
    function openings(): string { return String(osd.openings) }
    function preview(): string {
      return osd.selection ? osd.selection.mode + "/" + osd.selection.cursor : ""
    }
    function status(): string {
      return JSON.stringify([osd.expanded, osd.layout, osd.saved.mode, osd.saved.recent])
    }
  }
}
QML
cat >"$work/bin/hyprctl" <<'SH'
#!/bin/bash
if [[ $* == "-j devices" ]]; then
  if [[ -f $HOME/unavailable ]]; then echo '!'; exit 1; fi
  index=$(cat "$HOME/index")
  printf '{"keyboards":[{"name":"kbd","layout":"us,ru,es,de","active_layout_index":%s},{"name":"usb","layout":"us,ru,es,de","active_layout_index":%s}]}\n' "$index" "$index"
elif [[ $1 == -j && $2 == --batch && -n ${OSD_WALLPAPER:-} ]]; then
  echo '{"option":"decoration:rounding","int":6}'
elif [[ $1 == switchxkblayout && $2 == -- && $4 =~ ^[0-3]$ ]]; then
  if [[ -f $HOME/reject ]]; then exit 1; fi
  if [[ -f $HOME/pause ]]; then
    touch "$HOME/applying"
    while [[ -f $HOME/pause ]]; do sleep .01; done
  fi
  echo "$3 $4" >> "$HOME/changes"
  echo "$4" > "$HOME/index"
else
  echo '{}'
fi
SH
chmod +x "$work/bin/hyprctl"
export PATH="$work/bin:$PATH"
echo 0 > "$work/index"
if [[ ${2:-} == --interactive ]]; then
  cp tests/Preview.qml "$work/config/shell.qml"
  exec qs -p "$work/config" --no-color
fi
if [[ ${2:-} == --preview ]]; then
  # Use a packaged theme in the disposable HOME for reproducible screenshots.
  theme=/usr/share/omarchy/themes/solitude
  target="$work/.local/state/omarchy/current/theme"
  mkdir -p "$target"
  cp "$theme/colors.toml" "$target/"
  printf '[popups]\nborder = "#cacccc"\nborder-width = 1\n' > "$target/shell.toml"
  test -r "$theme/backgrounds/4-ether.webp"
  export OSD_WALLPAPER="file://$theme/backgrounds/4-ether.webp"
  echo 'output * mode 1408x792 scale 2' > "$work/sway.conf"
else
  echo 'output * mode 800x500' > "$work/sway.conf"
fi
sway -c "$work/sway.conf" >"$work/sway.log" 2>&1 &
compositor=$!
cleanup() {
  if [[ -n ${shell_pid:-} ]]; then kill "$shell_pid" 2>/dev/null || true; fi
  kill "$compositor" 2>/dev/null || true
  if [[ -s "$work/qs.log" ]]; then
    grep -Ev "INFO|HYPRLAND_INSTANCE_SIGNATURE is unset" "$work/qs.log" || true
  fi
}
trap cleanup EXIT
for i in {1..50}; do
  for socket in "$work"/wayland-*; do
    if [[ -S "$socket" ]]; then export WAYLAND_DISPLAY="${socket##*/}"; break 2; fi
  done
  sleep .05
done
[[ -n ${WAYLAND_DISPLAY:-} ]] || { cat "$work/sway.log"; exit 1; }
ipc() { qs ipc --pid "$shell_pid" call "$@"; }
start() {
  qs -p "$work/config" --no-color >>"$work/qs.log" 2>&1 &
  shell_pid=$!
  for i in {1..50}; do
    if ipc fixture status >/dev/null 2>&1; then return; fi
    kill -0 "$shell_pid" || return 1
    sleep .05
  done
  return 1
}
check() {
  local actual
  for i in {1..35}; do
    actual=$(ipc fixture status)
    if [[ $actual == "$1" ]]; then return; fi
    sleep .05
  done
  echo "Expected $1, got $actual"; return 1
}
if [[ ${2:-} == --check-window ]]; then
  cp tests/Preview.qml "$work/config/shell.qml"
  # Inject synthetic XKB key positions only into this isolated test copy.
  sed -i '1a import Quickshell.Io' "$work/config/shell.qml"
  sed -i '$d' "$work/config/shell.qml"
  cat >> "$work/config/shell.qml" <<'QML'
  IpcHandler {
    target: "testKeys"
    function calibrate(name: string): void { keys.learn(name) }
    function phase(): string {
      if (keys.learning) return keys.candidate ? "second" : "first"
      return keys.switchId ? "ready" : "unassigned"
    }
    function useDoubleShift(): void { keys.useDoubleShift() }
    function simulate(sequence: string): string {
      let chord = false
      for (const token of sequence.split(",")) {
        const num = Number(token)
        const code = Math.abs(num)
        const key = code === 114 ? Qt.Key_Right : code === 113 ? Qt.Key_Left :
                    code === 9 ? Qt.Key_Escape : code === 36 ? Qt.Key_Return :
                    code === 37 || code === 105 ? Qt.Key_Control :
                    code === 62 || code === 50 ? Qt.Key_Shift :
                    code === 134 || code === 133 || code === 209 ? Qt.Key_Meta : Qt.Key_Alt
        const event = { key: key, nativeScanCode: code, modifiers: 0 }
        if (num > 0) keys.press(event)
        else keys.release(event)
        if (keys.chord) chord = true
      }
      return chord ? "chord" : "single"
    }
  }
}
QML
  qs -p "$work/config" --no-color >>"$work/qs.log" 2>&1 &
  shell_pid=$!
  sleep 1
  kill -0 "$shell_pid"
  # Calibration consumes both samples. Neither key should switch yet.
  ipc testKeys calibrate Shift
  # Dropped releases must not stall either calibration step.
  ipc testKeys simulate '37,-37'
  [[ $(ipc testKeys phase) == first ]]
  ipc testKeys simulate '62'
  [[ $(ipc testKeys phase) == second ]]
  ipc testKeys simulate '50'
  [[ $(ipc testKeys phase) == unassigned ]]
  ipc testKeys calibrate Shift
  ipc testKeys simulate '62,-50,50,-50'
  [[ $(ipc testKeys phase) == ready ]]
  ipc testKeys calibrate Command
  ipc testKeys simulate '37,-37,134,-134,133,-133'
  [[ ! -e "$work/changes" ]]
  # Short Alt + L is inert. Releasing a long hold only opens settings.
  wtype -s 120 -P Alt_L -M alt -s 50 -k l -s 850 -m alt -p Alt_L -s 80
  [[ ! -e "$work/changes" ]]
  wtype -s 120 -P Alt_L -M alt -P l -s 900 -p l -m alt -p Alt_L -s 150 -k Right -s 80
  [[ ! -e "$work/changes" ]]
  wtype -s 100 -k Return -s 180
  [[ $(cat "$work/index") == 1 ]]
  wtype -s 120 -P Alt_L -M alt -P l -s 900 -m alt -p Alt_L -p l -s 130 -k 3 -k Return -s 180
  [[ $(cat "$work/index") == 2 ]]
  # Test right Command, both chord orders, and unrelated modifiers.
  count=$(wc -l < "$work/changes")
  [[ $(ipc testKeys simulate '134,108,-108,-134') == chord ]]
  [[ $(ipc testKeys simulate '108,134,-134,-108') == chord ]]
  [[ $(ipc testKeys simulate '134,54,-54,-134,37,-37,105,-105,133,-133') == single ]]
  sleep .16
  [[ $(wc -l < "$work/changes") == "$count" ]]
  ipc testKeys simulate '134,-134'
  sleep .2
  [[ $(cat "$work/index") == 1 ]]
  ipc testKeys simulate '134'
  sleep .85
  ipc testKeys simulate '-134'
  sleep .1
  [[ $(cat "$work/index") == 1 ]]
  ipc testKeys simulate '114,-114,114,-114,36,-36'
  sleep .2
  [[ $(cat "$work/index") == 0 ]]
  ipc testKeys simulate '134'
  sleep .85
  ipc testKeys simulate '-134,9,-9'
  sleep .15
  [[ $(cat "$work/index") == 0 ]]
  # Super on a nonstandard key, then both Super keys sharing one signal.
  ipc testKeys calibrate Command
  ipc testKeys simulate '209,-209,133,-133,133,-133,209,-209'
  sleep .2
  [[ $(cat "$work/index") == 1 ]]
  count=$(wc -l < "$work/changes")
  ipc testKeys calibrate Command
  ipc testKeys simulate '133,-133,133,-133,133,-133,209,-209'
  sleep .2
  [[ $(wc -l < "$work/changes") == "$count" ]]
  ipc testKeys calibrate Shift
  ipc testKeys simulate '62,-62,50,-50,62,-62'
  sleep .2
  [[ $(cat "$work/index") == 0 ]]
  ipc testKeys calibrate Option
  ipc testKeys simulate '37,-37,134,-134'
  [[ $(ipc testKeys phase) == first ]]
  ipc testKeys simulate '64,64,-64,64,-64'
  [[ $(ipc testKeys phase) == second ]]
  ipc testKeys simulate '36,-36,108,-108'
  [[ $(ipc testKeys phase) == ready ]]
  [[ $(ipc testKeys simulate '62,64,-64,-62') == chord ]]
  sleep .2
  [[ $(cat "$work/index") == 0 ]]
  ipc testKeys useDoubleShift
  count=$(wc -l < "$work/changes")
  ipc testKeys simulate '62,54,-54,62'
  sleep .5
  ipc testKeys simulate '62'
  sleep .5
  [[ $(wc -l < "$work/changes") == "$count" ]]
  ipc testKeys simulate '62,62,-62,-62'
  sleep .5
  ipc testKeys simulate '50,-50'
  sleep .08
  ipc testKeys simulate '62,54,-54,-62'
  sleep .2
  [[ $(wc -l < "$work/changes") == "$count" ]]
  ipc testKeys simulate '62,-62'
  sleep .08
  ipc testKeys simulate '62'
  [[ $(wc -l < "$work/changes") == "$count" ]]
  ipc testKeys simulate '-62'
  sleep .2
  [[ $(cat "$work/index") == 1 ]]
  echo "Interactive switching, calibration and modifier checks passed"
  exit
fi
start
[[ $(ipc wiz.keyboard-osd version) == "$(jq -r .version manifest.json)" ]]
check '[false,"","mru",["us"]]'
ipc fixture layout 'hl-virtual-keyboard-1,Russian'
check '[false,"","mru",["us"]]'
# The production double-Shift event commits without any chooser phase.
ipc fixture gesture toggle
check '[false,"RU","mru",["ru","us"]]'
ipc fixture gesture toggle
check '[false,"EN","mru",["us","ru"]]'
[[ $(ipc fixture openings) == 0 ]]
[[ $(wc -l < "$work/changes") == 4 ]]
unlink "$work/changes"
ipc fixture gesture settings
check '[true,"","mru",["us","ru"]]'
sleep .32
[[ $(ipc fixture preview) == mru/0 ]]
grim "$work/menu.png"
wtype -s 80 -k Right -k c -s 100
[[ $(ipc fixture preview) == cycle/1 ]]
[[ $(ipc wiz.keyboard-osd switchingMode) == mru ]]
ipc fixture gesture toggle
wtype -s 80 -k Escape -s 100
check '[false,"","mru",["us","ru"]]'
[[ ! -e "$work/changes" ]]
# Keep the preview visible throughout the compositor round trip.
ipc fixture gesture settings
check '[true,"","mru",["us","ru"]]'
wtype -s 120 -k 3 -s 100
[[ $(ipc fixture preview) == mru/2 ]]
[[ ! -e "$work/changes" ]]
touch "$work/pause"
wtype -s 50 -k Return
for i in {1..50}; do
  if [[ -f "$work/applying" ]]; then break; fi
  sleep .01
done
[[ -f "$work/applying" ]]
[[ $(ipc fixture status) == '[true,"","mru",["us","ru"]]' ]]
unlink "$work/pause"
check '[false,"ES","mru",["es","us","ru"]]'
[[ $(cat "$work/changes") == $'kbd 2\nusb 2' ]]
# Changing the mode alone leaves the layout untouched.
ipc fixture gesture settings
check '[true,"","mru",["es","us","ru"]]'
wtype -s 100 -k Down -k Return -s 100
check '[false,"ES","cycle",["es","us","ru"]]'
[[ $(wc -l < "$work/changes") == 2 ]]
[[ $(ipc wiz.keyboard-osd switchingMode) == cycle ]]
ipc wiz.keyboard-osd toggle
check '[false,"DE","cycle",["de","es","us","ru"]]'
kill "$shell_pid"
wait "$shell_pid" || true
start
check '[false,"","cycle",["de","es","us","ru"]]'
ipc wiz.keyboard-osd mode mru
ipc wiz.keyboard-osd toggle
check '[false,"ES","mru",["es","de","us","ru"]]'
touch "$work/reject"
ipc fixture gesture settings
check '[true,"","mru",["es","de","us","ru"]]'
ipc fixture gesture next,commit
check '[false,"ES","mru",["es","de","us","ru"]]'
unlink "$work/reject"
ipc fixture gesture settings
check '[true,"","mru",["es","de","us","ru"]]'
echo 1 > "$work/index"
ipc fixture layout 'kbd,Russian'
ipc fixture gesture commit
check '[false,"RU","mru",["ru","es","de","us"]]'
touch "$work/unavailable"
ipc fixture gesture settings
sleep .15
check '[false,"RU","mru",["ru","es","de","us"]]'
unlink "$work/unavailable"
ipc wiz.keyboard-osd toggle
check '[false,"ES","mru",["es","ru","de","us"]]'
if grep -E '(ERROR|TypeError|ReferenceError|SyntaxError|Binding loop)' "$work/qs.log"; then exit 1; fi
echo 'Quickshell gesture and persistence checks passed'
