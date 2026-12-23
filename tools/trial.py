#!/usr/bin/env python3
"""Install an unpublished build over an enabled Omarchy plugin, or restore it."""

import argparse
import json
import os
from pathlib import Path
import shutil
import socket
import sys
import subprocess
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
ID = "alexbic.keyboard-osd"
VERSION = json.loads((ROOT / "manifest.json").read_text())["version"]
CONFIG = Path.home() / ".config"
PLUGIN = CONFIG / "omarchy/plugins" / ID
TRIAL = CONFIG / "omarchy" / (".trial-" + ID)
OLD = TRIAL / "previous"
BINDINGS = CONFIG / "hypr/bindings.lua"
PANEL_FILES = ("KeyboardOsd.qml", "LayoutModel.js", "LayoutCard.qml")
FILES = ("bindings.lua", "README.md", "DEVELOPMENT.md", "LICENSE",
         "chooser.png", "indicator.png", "preview.png")


def run(*args):
    result = subprocess.run(args, capture_output=True, text=True, timeout=10)
    if result.returncode:
        raise RuntimeError(f"Ошибка команды {' '.join(args[:2])}")
    return result.stdout.strip()


def check_config():
    if run("hyprctl", "configerrors") not in ("", "[]", "ok"):
        raise RuntimeError("Hyprland сообщает об ошибках конфигурации.")


def reload_desktop():
    run("omarchy-shell", "shell", "reloadPlugins")
    run("hyprctl", "reload")
    time.sleep(.35)
    check_config()


def prepare_bindings(original):
    line = f'dofile(os.getenv("HOME") .. "/.config/omarchy/plugins/{ID}/bindings.lua")'.encode()
    references = [s.strip() for s in original.splitlines()
                  if ID.encode() in s and not s.lstrip().startswith(b"--")]
    if references == [line]:
        return original
    if references:
        raise RuntimeError("Найдена нестандартная привязка плагина. Изменения не внесены.")
    return original + b"\n-- Keyboard Layout OSD (local trial)\n" + line + b"\n"


def replace_bindings(content, path=BINDINGS):
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as temp:
        temp.write(content)
    try:
        shutil.copymode(path, temp.name)
        os.replace(temp.name, path)
    finally:
        Path(temp.name).unlink(missing_ok=True)


def restore():
    if not OLD.is_dir() or TRIAL.is_symlink():
        raise RuntimeError("Предыдущая установка не найдена.")
    before = (TRIAL / "original.lua").read_bytes()
    after = (TRIAL / "trial.lua").read_bytes()
    if BINDINGS.is_symlink() or BINDINGS.read_bytes() not in (before, after):
        raise RuntimeError("bindings.lua изменён после установки. Автоматический откат остановлен.")
    if before != after:
        replace_bindings(before)
    if PLUGIN.exists() or PLUGIN.is_symlink():
        PLUGIN.rename(TRIAL / "tested")
    OLD.rename(PLUGIN)
    # Preserve the test copy and any edits without leaving it in the plugin registry.
    TRIAL.rename(TRIAL.with_name(f"{TRIAL.name}-{time.time_ns()}"))
    reload_desktop()
    print("Прежняя версия и привязки восстановлены.")


def wait_for_activation(timeout=8, *, require_menu=False):
    # The plugin registry and the compositor reload independently.
    deadline = time.monotonic() + timeout
    while True:
        problems = []
        try:
            if run("omarchy-shell", "wiz.keyboard-osd", "version") != VERSION:
                problems.append(f"Загруженная панель не подтвердила версию {VERSION}.")
            elif require_menu and run("omarchy-shell", "wiz.keyboard-osd", "switchingMode") not in ("mru", "cycle"):
                problems.append("Не загрузилось новое меню выбора режима.")
        except (RuntimeError, subprocess.TimeoutExpired):
            problems.append("Панель не ответила на запрос версии через Omarchy.")
        try:
            binds = json.loads(run("hyprctl", "-j", "binds"))
            if run("hyprctl", "eval", 'assert(type(alexbic_keyboard_osd_probe) == "function")') != "ok":
                problems.append("Hyprland не загрузил новый обработчик Shift.")
            count = sum(b.get("description") == "Keyboard Layout OSD: settings" for b in binds)
            if count == 0:
                problems.append("Hyprland не зарегистрировал Option + L.")
            elif count > 1:
                problems.append("Hyprland зарегистрировал Option + L несколько раз.")
        except (RuntimeError, subprocess.TimeoutExpired, json.JSONDecodeError):
            problems.append("Не удалось проверить привязки Hyprland.")
        if not problems:
            return
        if time.monotonic() >= deadline:
            raise RuntimeError(" ".join(problems))
        time.sleep(.2)


def check_double_shift():
    """Display only fixed probe statuses during the interactive test."""
    if not sys.stdin.isatty():
        return
    endpoint = (Path(os.environ["XDG_RUNTIME_DIR"]) / "hypr" /
                os.environ["HYPRLAND_INSTANCE_SIGNATURE"] / ".socket2.sock")
    messages = {
        b"probe-first": "Получено первое нажатие Shift.",
        b"probe-released": "Первый Shift отпущен.",
        b"probe-second": "Получено второе нажатие Shift.",
        b"probe-duplicate": "Повторный сигнал Shift пропущен.",
        b"probe-held": "Shift удерживался дольше 400 мс или не пришло отпускание.",
        b"probe-overlap": "Оба Shift нажаты одновременно. Жест отменён.",
        b"probe-blocked": "Shift получен, но активен другой модификатор или меню.",
        b"probe-expired": "За 400 мс второе нажатие не поступило. Попробуйте ещё раз.",
        b"probe-cancel": "Между нажатиями пришло другое событие нажатия.",
        b"probe-pair": "Hyprland распознал двойной Shift.",
    }
    prefix = b"custom>>alexbic.keyboard-osd:"
    ready = seen = sent = False
    try:
        with socket.socket(socket.AF_UNIX) as stream:
            stream.connect(str(endpoint))
            if run("hyprctl", "eval", 'alexbic_keyboard_osd_probe("start")') != "ok":
                print("Hyprland не запустил проверку Shift.")
                return
            deadline = time.monotonic() + 15
            with stream.makefile("rb") as events:
                while time.monotonic() < deadline:
                    stream.settimeout(max(.01, deadline - time.monotonic()))
                    try:
                        line = events.readline()
                    except TimeoutError:
                        break
                    if not line:
                        print("Соединение с Hyprland закрылось.")
                        return
                    if sent and line.startswith(b"activelayout>>"):
                        print("Hyprland подтвердил событие смены раскладки.")
                        return
                    if not line.startswith(prefix):
                        continue
                    status = line[len(prefix):].strip()
                    if status == b"probe-ready":
                        ready = True
                        print("Проверка на 15 секунд. Дважды нажмите и отпустите Shift.", flush=True)
                    elif status in messages:
                        seen = True
                        print(messages[status], flush=True)
                    elif status == b"toggle":
                        sent = True
                        print("Команда переключения отправлена.", flush=True)
                        deadline = time.monotonic() + 3
    except KeyboardInterrupt:
        print("Проверка остановлена. Привязки сохранены.")
        return
    except (OSError, RuntimeError, subprocess.TimeoutExpired):
        print("Не удалось подключить проверку к Hyprland. Привязки сохранены.")
        return
    finally:
        if ready:
            try:
                run("hyprctl", "eval", 'alexbic_keyboard_osd_probe("stop")')
            except (OSError, RuntimeError, subprocess.TimeoutExpired):
                pass  # The compositor also expires the probe automatically.
    if sent:
        print("После команды нет подтверждения смены раскладки за 3 секунды.")
    elif not ready:
        print("Нет ответа от проверки Hyprland. Получение Shift проверить не удалось.")
    elif not seen:
        print("Проверка активна, но обработчик не получил ни одного Shift.")
    else:
        print("Проверка завершена без команды переключения.")


def check_trial():
    path = PLUGIN / "bindings.lua"
    if (TRIAL.is_symlink() or not OLD.is_dir() or PLUGIN.is_symlink()
            or path.is_symlink() or not path.is_file()):
        raise RuntimeError("Нет активной пробной установки. Запустите python3 tools/trial.py.")
    manifest = json.loads((PLUGIN / "manifest.json").read_text())
    if (manifest.get("id") != ID or manifest.get("version") != VERSION
            or run("omarchy-shell", "wiz.keyboard-osd", "version") != VERSION):
        raise RuntimeError(f"Не подтверждена активная версия {VERSION}. Привязки сохранены без изменений.")
    if BINDINGS.read_bytes() != (TRIAL / "trial.lua").read_bytes():
        raise RuntimeError("Системный файл привязок изменился после установки. Обновление остановлено.")
    check_config()
    return path


def update_bindings():
    path = check_trial()
    # Older 1.1.0 trials used the same version string but a different set
    # of events. Never pair a new settings shortcut with an old panel.
    entry = json.loads((PLUGIN / "manifest.json").read_text())["entryPoints"]["panel"]
    if (PLUGIN / entry).read_bytes() != (ROOT / "KeyboardOsd.qml").read_bytes():
        raise RuntimeError("Изменилась панель. Для обновления выполните python3 tools/trial.py --update.")
    before = path.read_bytes()
    after = (ROOT / "bindings.lua").read_bytes()
    if before != after:
        (TRIAL / f"bindings-{time.time_ns()}.lua").write_bytes(before)
    try:
        if before != after:
            replace_bindings(after, path)
        run("hyprctl", "reload")
        time.sleep(.35)
        check_config()
        wait_for_activation()
    except BaseException:
        if before != after and path.read_bytes() == after:
            replace_bindings(before, path)
            run("hyprctl", "reload")
            time.sleep(.35)
            check_config()
            print("Предыдущие привязки плагина восстановлены.")
        raise
    print(f"Keyboard Layout OSD {VERSION}. Загружены обработчик Shift и Option + L.")


def stage_build(stage):
    build = stage / "build"
    build.mkdir()
    for filename in FILES:
        shutil.copy2(ROOT / filename, build)
    # The running QML engine can reuse an old component by URL. Keep
    # each trial's panel and its relative imports under a fresh path.
    panel = build / ("panel-" + stage.name)
    panel.mkdir()
    for filename in PANEL_FILES:
        shutil.copy2(ROOT / filename, panel)
    manifest = json.loads((ROOT / "manifest.json").read_text())
    manifest["entryPoints"]["panel"] = panel.name + "/" + manifest["entryPoints"]["panel"]
    (build / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
    run("omarchy", "plugin", "validate", str(build))
    return build


def update_trial():
    check_trial()
    with tempfile.TemporaryDirectory(dir=TRIAL.parent) as work:
        build = stage_build(Path(work))
        previous = TRIAL / f"build-{time.time_ns()}"
        PLUGIN.rename(previous)
        try:
            build.rename(PLUGIN)
            reload_desktop()
            wait_for_activation(require_menu=True)
        except BaseException:
            if PLUGIN.exists():
                PLUGIN.rename(build)
            previous.rename(PLUGIN)
            reload_desktop()
            print("Предыдущая пробная сборка восстановлена.")
            raise
    print(f"Keyboard Layout OSD {VERSION} обновлён. Удерживайте Option + L до открытия настроек и отпустите обе клавиши.")


def install():
    if TRIAL.exists():
        raise RuntimeError("Тестовая установка уже есть. Для отката используйте --restore.")
    if not PLUGIN.is_dir() or json.loads((PLUGIN / "manifest.json").read_text())["id"] != ID:
        raise RuntimeError("Для обновления нужна установленная версия Keyboard Layout OSD.")
    if not BINDINGS.is_file() or BINDINGS.is_symlink():
        raise RuntimeError("Нужен обычный файл ~/.config/hypr/bindings.lua.")
    enabled = json.loads(run("omarchy", "plugin", "list", "--json"))
    if not any(p["id"] == ID and p["enabled"] for p in enabled):
        raise RuntimeError("Сначала включите Keyboard Layout OSD в Omarchy.")
    check_config()
    before = BINDINGS.read_bytes()
    after = prepare_bindings(before)
    binds = json.loads(run("hyprctl", "-j", "binds"))
    for bind in binds:
        if bind.get("description", "").startswith("Keyboard Layout OSD:") and ID.encode() in before:
            continue
        key, mods = bind.get("key", "").lower(), bind.get("modmask")
        if (key == "l" and mods in (8, 9)) or (key in ("shift_l", "shift_r") and mods in (0, 1)):
            raise RuntimeError("Обнаружен конфликт сочетаний. Изменения не внесены.")
    with tempfile.TemporaryDirectory(dir=TRIAL.parent) as work:
        stage = Path(work)
        stage_build(stage)
        (stage / "original.lua").write_bytes(before)
        (stage / "trial.lua").write_bytes(after)
        if BINDINGS.read_bytes() != before:
            raise RuntimeError("Привязки изменились во время подготовки.")
        stage.rename(TRIAL)
    try:
        PLUGIN.rename(OLD)
        (TRIAL / "build").rename(PLUGIN)
        if before != after:
            replace_bindings(after)
        reload_desktop()
        wait_for_activation(require_menu=True)
        print(f"Keyboard Layout OSD {VERSION}. Загружены обработчик Shift и Option + L.")
    except BaseException:
        if OLD.is_dir():
            restore()
        raise


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    action = parser.add_mutually_exclusive_group()
    action.add_argument("--restore", action="store_true")
    action.add_argument("--update", action="store_true", help="Refresh the active trial, keeping the original backup")
    action.add_argument("--update-bindings", action="store_true")
    action.add_argument("--retest", action="store_true",
                        help="Reload the running plugins and Hyprland, then test double Shift")
    args = parser.parse_args()
    os.umask(0o077)
    try:
        if args.restore:
            restore()
        elif args.update:
            update_trial()
        else:
            if args.retest:
                check_config()
                reload_desktop()
                wait_for_activation()
                print(f"Keyboard Layout OSD {VERSION} перезагружен. Проверяем системное переключение.")
            elif args.update_bindings:
                update_bindings()
            else:
                install()
            check_double_shift()
    except KeyboardInterrupt:
        raise SystemExit("Установка отменена.")
    except (RuntimeError, OSError, ValueError, KeyError, subprocess.TimeoutExpired, EOFError) as exc:
        raise SystemExit(str(exc) if isinstance(exc, RuntimeError) else "Ошибка локальной установки. Проверьте доступность Omarchy и Hyprland.")
