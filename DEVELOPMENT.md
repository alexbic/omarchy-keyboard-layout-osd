# Developing Keyboard Layout OSD

## Preview with simulated layouts

To try the switcher before installation, run `bash tests/headless.sh --interactive`
from the repository root in a Wayland session. The preview runs the project's
QML with a temporary home and simulated layouts. It leaves the system layout
unchanged. Focus the window and double-tap Shift. Use Alt + L for the chooser.

For optional calibration, select Shift. Tap right Shift
and then left Shift separately, or select Command and follow the same steps.
Each press advances immediately. Neither sample switches languages. Escape
skips calibration. The learned identifiers stay in memory only for the preview.

If the sides are distinct and the right key's release was detected, tap that
key to switch. Hold it for 700 ms and release it before navigating with the
arrow keys. Press Enter to confirm or Escape to cancel. If the two signals
are identical, choose **Двойной Shift** for two complete taps within 400 ms.
Both releases must reach the window. Check the press and release counters
if a tap is missing. Alt + L remains available for the chooser.

For Option setup, tap the right Option, release it, press Enter and then
tap the left Option. This separates duplicate events from a KVM. The
two-key indicator checks whether both the selected modifier and right Option
reach the window and cancels any pending language change. The preview has no
recording action. Omarchy may independently intercept right Option for dictation.
These experiments do not install global shortcuts or distinguish the
laptop keyboard from an external keyboard.

## Validation

Run from the repository root on Omarchy with Node.js, Lua and Python 3 installed.

```bash
omarchy plugin validate .
node tests/model.test.js
lua tests/bindings.lua
python3 -B tests/probe.py
bash tests/trial.sh
Hyprland --verify-config -c "$PWD/bindings.lua"
```

For Qt 6 linting, expose Omarchy's shell modules under the `qs` namespace.

```bash
imports=$(mktemp -d)
ln -s /usr/share/omarchy/shell "$imports/qs"
/usr/lib/qt6/bin/qmllint -I "$imports" --max-warnings 0 KeyboardOsd.qml LayoutCard.qml
unlink "$imports/qs"
rmdir "$imports"
```

`bash tests/upgrade.sh` loads a stand-in for the 1.0.0 panel in a temporary
Quickshell session, installs the trial, checks its version and restores the
previous panel without restarting the QML engine. It uses Sway and simulated
Hyprland bindings.

`bash tests/headless.sh` runs the QML in a disposable headless Sway session
with a temporary home, fake hyprctl, two simulated keyboards and four layouts.
It requires Sway, grim, jq and wtype. Use `bash tests/headless.sh --preview`
to capture three screenshots with Omarchy's bundled Tokyo Night theme. The
printed PNG path is the Pair view (`preview.png`). Its `-cycle.png` and
`-indicator.png` siblings correspond to `chooser.png` and `indicator.png`.
The test checks the version displayed by the panel against `manifest.json`.

Use `--check-window` to test the preview's Alt + L gesture
inside the isolated compositor.
The headless test injects the same events as the Lua bindings. For an
end-to-end check in a disposable Hyprland session with EN, RU, ES and DE,
load the bindings and the plugin, then verify the following sequence.

1. From EN, press left Shift twice, then right Shift twice. Expect RU, then EN.
2. Press left Shift followed by right Shift. Expect RU. The chooser stays closed.
3. Press Shift, a letter, then Shift. Expect RU to remain active.
4. Tap Alt + L. Expect no change. Hold Alt + L until settings open and
   release both keys. Highlight ES and press Esc. Expect RU to remain active.
5. Open settings again, release both keys, click ES and press Enter.
   Expect ES. Double-tap Shift and expect RU.

## Test a local build

For an existing, enabled installation, run this command from a separate
checkout of the project in your local Omarchy session.

```bash
python3 tools/trial.py
```

The trial requires Python 3. It enables double Shift and Alt + L on all
keyboards without device selection or calibration. It saves the installed
directory and the original
`~/.config/hypr/bindings.lua` under `~/.config/omarchy/.trial-alexbic.keyboard-osd/`.
It loads the local build, sets up the shortcuts,
reloads the plugins and Hyprland, and checks the version over IPC. Each
trial uses a new panel directory to keep the running QML engine from
reusing the previous build. Skip the [manual Lua setup](README.md#enable-switching)
while the trial is active.

To refresh the panel and bindings of an active trial without losing the
original backup, run `python3 tools/trial.py --update`. Use this full update
when moving from the previous hold-to-select interface to the new settings
panel. The Lua bindings and the panel must be updated together.

To update just the Lua bindings of an active trial of the same version, run

```bash
python3 tools/trial.py --update-bindings
```

This checks the running version, preserves the previous Lua file, reloads
Hyprland and verifies the Shift handler and Alt + L binding. In a terminal
the installer starts a 15-second diagnostic with `hyprctl eval`. It reports
the Shift presses, the first release, ignored duplicates, interruptions and
the toggle command. It also checks for a subsequent layout event for up to three
seconds. The indicator shows which layout took effect. Skipping this check
leaves the update installed.

Diagnostics send fixed status messages on Hyprland's local event socket.
They expire automatically and do not print or save keycodes, device names,
typed text or other socket traffic.

Run `python3 tools/trial.py --retest` to reload Omarchy plugins and Hyprland
and repeat the system gesture check without installing or copying any files.
Keep the terminal focused for this test.

Restore the previous installation before updating via Git. Run the following
command from the same checkout. If you edited your bindings during the trial,
automatic restore stops to protect your edits.

```bash
python3 tools/trial.py --restore
```
