"""Environment probes behind `wowfish doctor`. Probes never raise; failures become lines."""

from __future__ import annotations

import os
import platform
import sys
from collections.abc import Callable, Sequence
from dataclasses import dataclass
from typing import Literal

from wowfish import __version__, paths
from wowfish.capture import linux_hyprland, linux_x11, macos

Level = Literal["ok", "warn", "fail"]


@dataclass(frozen=True)
class ProbeResult:
    name: str
    level: Level
    detail: str


Probe = Callable[[], ProbeResult]


def run_probes(probes: Sequence[Probe]) -> list[ProbeResult]:
    results: list[ProbeResult] = []
    for probe in probes:
        try:
            results.append(probe())
        except Exception as e:  # doctor must never crash
            results.append(ProbeResult(probe.__name__, "fail", f"{type(e).__name__}: {e}"))
    return results


LEVEL_RU = {"ok": "ок", "warn": "внимание", "fail": "ошибка"}


def render(results: Sequence[ProbeResult]) -> str:
    return "\n".join(f"{LEVEL_RU[r.level]:<9} {r.name}: {r.detail}" for r in results)


def exit_code(results: Sequence[ProbeResult]) -> int:
    return 1 if any(r.level == "fail" for r in results) else 0


# ---- probes -------------------------------------------------------------------


def probe_system() -> ProbeResult:
    detail = (
        f"{platform.system()} {platform.machine()}, "
        f"Python {sys.version_info.major}.{sys.version_info.minor}.{sys.version_info.micro}, "
        f"wowfish {__version__}, лог {paths.log_file()}"
    )
    return ProbeResult("система", "ok", detail)


def _x_display_opens() -> tuple[bool, str]:
    try:
        from Xlib import display

        display.Display().close()
        return True, ""
    except Exception as e:
        return False, f"{type(e).__name__}: {e}"


def _screen_capture_available() -> tuple[bool, str]:
    from wowfish.capture._quartz import screen_capture_available

    return screen_capture_available()


def probe_display() -> ProbeResult:
    if macos():  # a permission, not a broken install: warn, so doctor still exits 0
        ok, detail = _screen_capture_available()
        return ProbeResult("экран", "ok" if ok else "warn", f"нативно (Quartz); {detail}")
    if sys.platform != "linux":
        return ProbeResult("экран", "ok", "нативно")
    wayland = "Hyprland (нативные окна Wayland поддерживаются)" if linux_hyprland() else ""
    name = os.environ.get("DISPLAY")
    if not name:
        if wayland:
            return ProbeResult("экран", "ok", f"{wayland}, без Xwayland")
        return ProbeResult(
            "экран",
            "warn",
            "DISPLAY не задан; боту нужны X11, Xwayland или Hyprland "
            "(войдите в сессию с одним из них)",
        )
    ok, why = _x_display_opens()
    if not ok:
        if wayland:
            return ProbeResult("экран", "ok", f"{wayland}; не удаётся открыть {name}: {why}")
        return ProbeResult("экран", "fail", f"не удаётся открыть {name}: {why}")
    server = "Xwayland" if os.environ.get("WAYLAND_DISPLAY") else "X11"
    return ProbeResult("display", "ok", f"{name} ({server})" + (f", {wayland}" if wayland else ""))


def probe_opencv() -> ProbeResult:
    import cv2

    return ProbeResult("OpenCV", "ok", cv2.__version__)


def probe_game_audio() -> ProbeResult:
    from wowfish.audio import AudioUnavailable, devices
    from wowfish.config import ConfigError, load_config

    if macos() and devices.audio_follows_window():
        return ProbeResult("звук игры", "ok", "захват звука одной программы, Core Audio")
    if macos():  # before 14.2 there is no such capture: the bot listens to the configured device
        try:
            device = load_config()[0].audio.device
            return ProbeResult("звук игры", "ok", f"устройство «{devices.mac_device_name(device)}»")
        except ConfigError as e:
            return ProbeResult("звук игры", "fail", str(e))
        except AudioUnavailable as e:
            return ProbeResult("звук игры", "warn", str(e))
    if sys.platform == "linux":
        from wowfish.audio._pipewire import pipewire_available

        ok, detail = pipewire_available()
        return ProbeResult("звук игры", "ok" if ok else "warn", detail)
    if sys.platform == "win32":
        build = sys.getwindowsversion().build
        if build >= 19041:
            return ProbeResult(
                "звук игры", "ok", f"перехват звука процесса WASAPI (сборка Windows {build})"
            )
        return ProbeResult(
            "звук игры",
            "warn",
            "перехват звука по приложениям требует Windows 10 версии 2004 (сборка 19041) или новее",
        )
    return ProbeResult("звук игры", "warn", "захват звука игры на этой платформе не поддерживается")


def _xtest_available() -> tuple[bool, str]:
    from wowfish.input._x11 import xtest_available

    return xtest_available()


def _virtual_keyboard_available() -> tuple[bool, str]:
    from wowfish.input._wayland import virtual_keyboard_available

    return virtual_keyboard_available()


def _accessibility_available() -> tuple[bool, str]:
    from wowfish.input._quartz import accessibility_available

    return accessibility_available()


def probe_input() -> ProbeResult:
    if sys.platform == "win32":
        return ProbeResult("ввод", "ok", "SendInput")
    if macos():
        ok, detail = _accessibility_available()
        return ProbeResult("ввод", "ok" if ok else "warn", detail)
    checks: list[tuple[bool, str]] = []
    if linux_hyprland():  # a native Wayland game takes the virtual keyboard, an Xwayland one XTest
        checks.append(_virtual_keyboard_available())
    if linux_x11():
        checks.append(_xtest_available())
    if not checks:
        return ProbeResult("ввод", "warn", "нажатия клавиш пока не поддерживаются на этой платформе")
    ok = all(c[0] for c in checks)
    return ProbeResult("ввод", "ok" if ok else "fail", "; ".join(c[1] for c in checks))


def probe_config() -> ProbeResult:
    from wowfish.config import ConfigError, load_config

    path = paths.config_file()
    try:
        _, warnings = load_config(path)
    except ConfigError as e:
        return ProbeResult("настройки", "fail", str(e))
    if warnings:
        return ProbeResult("настройки", "warn", f"{path}: " + "; ".join(warnings))
    return ProbeResult("настройки", "ok", str(path) if path.exists() else f"{path} (по умолчанию)")


def default_probes() -> list[Probe]:
    return [
        probe_system,
        probe_display,
        probe_opencv,
        probe_game_audio,
        probe_input,
        probe_config,
    ]
