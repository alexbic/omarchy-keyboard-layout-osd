"""Test the terminal diagnostic without a compositor or any keyboard input."""
import contextlib
import io
import os
from pathlib import Path
import socket
import sys
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
import trial


def check(lines, *expected):
    out = io.StringIO()
    stream = io.BytesIO(b"activewindow>>private-test-title\n" + lines)
    with (patch.object(sys.stdin, "isatty", return_value=True),
          patch.dict(os.environ, XDG_RUNTIME_DIR="/tmp", HYPRLAND_INSTANCE_SIGNATURE="fixture"),
          patch.object(trial, "run", return_value="ok") as run,
          patch.object(socket, "socket") as sock,
          contextlib.redirect_stdout(out)):
        sock.return_value.__enter__.return_value.makefile.return_value = stream
        trial.check_double_shift()
    assert "private-test" not in out.getvalue()
    for item in expected:
        assert item in out.getvalue(), out.getvalue()
    assert run.call_args.args[-1] == 'alexbic_keyboard_osd_probe("stop")'


def events(*statuses):
    return b"".join(b"custom>>alexbic.keyboard-osd:" + s + b"\n" for s in statuses)


check(events(b"probe-ready", b"probe-first", b"probe-duplicate", b"probe-released",
             b"probe-second", b"probe-pair", b"toggle")
      + b"activelayout>>private-test-keyboard,private-test-language\n",
      "первое нажатие", "пропущен", "отпущен", "второе нажатие", "распознал", "отправлена", "смены раскладки")
check(events(b"probe-ready", b"probe-first", b"probe-cancel", b"probe-blocked", b"probe-expired"),
      "другое событие", "модификатор", "400 мс")
print("Shift probe checks passed")
