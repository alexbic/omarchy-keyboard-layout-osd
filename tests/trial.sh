#!/usr/bin/env bash
# Exercise the local upgrade with a disposable HOME and synthetic CLI responses.
set -euo pipefail
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
export HOME="$work" PATH="$work/bin:/usr/bin:/bin"
plugin="$work/.config/omarchy/plugins/alexbic.keyboard-osd"
bindings="$work/.config/hypr/bindings.lua"
mkdir -p "$work/bin" "$plugin/.git" "$work/.config/hypr"
echo '{"id":"alexbic.keyboard-osd","version":"1.0.0"}' > "$plugin/manifest.json"
echo '-- Keep F9 and external shortcuts' > "$bindings"
echo 'dofile(os.getenv("HOME") .. "/.config/omarchy/plugins/alexbic.keyboard-osd/bindings.lua")' >> "$bindings"
cp "$bindings" "$work/original"
cat > "$work/bin/stub" <<'STUB'
#!/usr/bin/env bash
case "${0##*/} $*" in
  'omarchy plugin list --json') echo '[{"id":"alexbic.keyboard-osd","enabled":true}]' ;;
  'omarchy plugin validate '*) exec /usr/share/omarchy/bin/omarchy-plugin-validate "$3" ;;
  'hyprctl configerrors') ;;
  'hyprctl -j devices') touch "$HOME/unexpected-device-query"; exit 1 ;;
  'hyprctl eval '*) echo ok ;;
  'hyprctl -j binds')
    if [[ -e "$HOME/conflict" ]]; then echo '[{"key":"L","modmask":8}]'
    elif grep -q 'dofile' "$HOME/.config/hypr/bindings.lua"; then
      echo '[{"description":"Keyboard Layout OSD: settings"}]'
    else echo '[]'; fi ;;
  'omarchy-shell shell reloadPlugins') echo ok ;;
  'hyprctl reload')
    if [[ -e "$HOME/fail" ]] && grep -q "dofile" "$HOME/.config/hypr/bindings.lua" &&
       grep -q 'alexbic_keyboard_osd_probe' "$HOME/.config/omarchy/plugins/alexbic.keyboard-osd/bindings.lua"; then exit 1; fi
    echo ok ;;
  'omarchy-shell wiz.keyboard-osd switchingMode') echo mru ;;
  'omarchy-shell wiz.keyboard-osd version') jq -r .version "$HOME/.config/omarchy/plugins/alexbic.keyboard-osd/manifest.json" ;;
  *) exit 1 ;;
esac
STUB
chmod +x "$work/bin/stub"
for name in hyprctl omarchy-shell omarchy; do ln -s stub "$work/bin/$name"; done
trial() { python3 tools/trial.py "$@" </dev/null; }
trial
cmp "$bindings" "$work/original"
[[ $(grep -c 'keyboard-osd' "$bindings") == 1 ]]
if trial; then exit 1; fi
echo '-- previous' > "$plugin/bindings.lua"
touch "$work/fail"
# Reject the new bindings and keep the original trial available for retry.
if trial --update-bindings; then exit 1; fi
[[ $(cat "$plugin/bindings.lua") == '-- previous' ]]
unlink "$work/fail"
trial --update-bindings
cmp bindings.lua "$plugin/bindings.lua"
trial --retest
first=$(jq -r .entryPoints.panel "$plugin/manifest.json")
echo '// older panel' >> "$plugin/$first"
if trial --update-bindings; then exit 1; fi
trial --update
second=$(jq -r .entryPoints.panel "$plugin/manifest.json")
[[ $first != "$second" && -f "$plugin/$second" ]]
cmp KeyboardOsd.qml "$plugin/$second"
touch "$work/fail"
if trial --update; then exit 1; fi
unlink "$work/fail"
[[ -f "$plugin/$second" ]]
cmp bindings.lua "$plugin/bindings.lua"
cmp "$bindings" "$work/original"
trial --restore
cmp "$bindings" "$work/original"
[[ -d "$plugin/.git" ]]
touch "$work/conflict"
if trial; then exit 1; fi
cmp "$bindings" "$work/original"
unlink "$work/conflict"
echo '-- custom' > "$bindings"
trial
grep -Fx 'dofile(os.getenv("HOME") .. "/.config/omarchy/plugins/alexbic.keyboard-osd/bindings.lua")' "$bindings"
trial --restore
[[ $(cat "$bindings") == '-- custom' ]]
# Failed validation of the running build must restore the previous plugin.
touch "$work/fail"
if trial; then exit 1; fi
[[ $(cat "$bindings") == '-- custom' && -d "$plugin/.git" ]]
[[ ! -e "$work/unexpected-device-query" ]]
echo 'Trial installation, conflict and rollback tests passed'
