# Keyboard Layout OSD

See the active keyboard layout in the center of your screen on Omarchy.
The indicator follows your theme, fades out after 1.1 seconds and leaves
keyboard and pointer focus with your application.

**New in 1.1.0** — optionally double-tap Shift to alternate between your
last two layouts or cycle through all of them. Hold **Alt + L** (Mac
**Option + L**) to choose a language or change modes. The panel uses
qualified Omarchy theme imports for Qt 6.12 compatibility.

![Keyboard Layout OSD 1.1.0 in Pair mode with English selected](preview.png)

## Requirements

- Omarchy with Quickshell and Hyprland, `hyprctl` and GNU `timeout`.
- For switching, configure two to four XKB layouts in Hyprland first.
  The optional shortcuts use Hyprland's Lua [keyboard events](https://wiki.hypr.land/0.57.0/configuring/core/advanced-configuration/events/)
  and [binding flags](https://wiki.hypr.land/configuring/core/binds/flags/).
  They were tested with Hyprland 0.57.2.

## Install

Read the source before enabling the plugin. Omarchy runs third-party QML
inside the unsandboxed shell process.

```bash
omarchy plugin add https://github.com/alexbic/omarchy-keyboard-layout-osd.git --enable
```

The indicator works immediately with your existing layout shortcuts. It
ignores common virtual keyboards and system buttons. The switcher is opt-in.

![Compact indicator after switching to Russian](indicator.png)

## Update from 1.0.0

For a Git-managed installation, run the following command. Review the diff
and confirm the update. Your existing shortcuts keep their behavior.

```bash
omarchy plugin update alexbic.keyboard-osd
```

If you installed a development trial, first run `python3 tools/trial.py --restore`
from your separate project checkout to restore the Git installation and
original bindings. Then run the update above and enable shortcuts below if desired.

## Enable switching

Check for conflicts with double Shift and Alt + L. Add this line once to
`~/.config/hypr/bindings.lua`, then run `hyprctl reload`. It enables both
gestures on all keyboards without device selection.

```lua
dofile(os.getenv("HOME") .. "/.config/omarchy/plugins/alexbic.keyboard-osd/bindings.lua")
```

**Double-tap Shift** to switch on the second release. Either Shift key works.
Begin the second press within 400 ms of the first. Both taps must be shorter
than 400 ms. Other modifiers, overlapping presses or typing a letter cancel
the gesture. Both Shift presses still reach your application.

**Hold Alt + L for 700 ms**, then release both keys when the settings appear.
A short tap does nothing. The chooser stays open until you confirm, cancel,
change layouts externally or reload Hyprland.

![Settings with Russian selected and Cycle enabled](chooser.png)

| Action | Keyboard | Mouse |
| --- | --- | --- |
| Select a layout | ← / → or 1–4 from the left | Click a language code |
| Change mode | ↑ / ↓ or C | Click the ⇄ or ↻ icon |
| Apply both choices | Enter | Click ↵ at the bottom right |
| Discard both choices | Esc | Click × at the top right |

The underline marks the selection. The mode icon shows the pending choice.
The small number below it is the running plugin version.
Only confirmation changes the saved mode or layout. Keyboard focus moves
to the chooser while it is open.

- **⇄ Pair** alternates the last two layouts. On first use the second layout
  is the next one in XKB order. To replace it, open settings while using EN,
  select ES and press Enter. Double Shift now alternates ES and EN.
- **↻ Cycle** follows the configured XKB order and wraps at the end.
  To change only the mode, leave the current language selected and confirm.

System shortcuts can still change the layout independently. The plugin
tracks these changes and synchronizes keyboards with identical layout and
variant lists when applying its own selections. It does not switch Fcitx engines.

### If the chooser does not open

Check that the Lua file is loaded and at least two layouts are configured.
Try the left Alt or Option key if the right key acts as AltGr or starts
dictation. With a KVM, check that the client forwards the modifier and L
together, including both releases. You can test the indicator separately
with `omarchy-shell wiz.keyboard-osd test RU`.

### Optional customization

To restrict the gestures to one keyboard, replace the `dofile` line with
the following snippet and supply the [Hyprland device name](https://wiki.hypr.land/configuring/core/binds/devices/per-device/).

```lua
local path = os.getenv("HOME") .. "/.config/omarchy/plugins/alexbic.keyboard-osd/bindings.lua"
assert(loadfile(path))("replace-with-keyboard-name")
```

To customize the shortcut, copy `bindings.lua` to your Hyprland configuration
directory and load that copy instead. Change `key` and, if changing modifiers,
both `modifier` and `release_keys`. Reload Hyprland after edits.

## IPC and local state

Use these commands to switch once, select Cycle, select Pair or print the
saved mode. You can bind the first command to any free shortcut without
loading the optional Lua file.

```bash
omarchy-shell wiz.keyboard-osd toggle
omarchy-shell wiz.keyboard-osd mode cycle
omarchy-shell wiz.keyboard-osd mode mru
omarchy-shell wiz.keyboard-osd switchingMode
```

The panel reads the XKB layout list through `hyprctl -j devices` and applies
selections with `hyprctl switchxkblayout`. It stores the mode and up to four
recent layout identifiers in `alexbic.keyboard-osd.json` in Quickshell's state
directory. The active system layout takes priority on startup. The optional
Lua handler processes key events in memory to recognize gestures. The plugin
does not record typed text or save device names. It makes no network requests.

## Remove

Remove the optional Lua snippet or custom shortcut first and run
`hyprctl reload`. Then remove the plugin.

```bash
omarchy plugin remove alexbic.keyboard-osd
```

## Development and license

See [Development](DEVELOPMENT.md) for isolated previews, validation,
trial upgrades and rollback. Released under the [MIT license](LICENSE).
Screenshots use Omarchy's Tokyo Night theme and Sunset Lake wallpaper.
