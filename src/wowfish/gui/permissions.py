"""What has to be allowed or installed on this Mac before fishing, each with a way to fix it."""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass
from functools import cache
from typing import Any

import objc
from AppKit import NSWorkspace
from Foundation import NSURL
from PyObjCTools import AppHelper

from wowfish.audio import AudioUnavailable
from wowfish.capture._quartz import screen_capture_available
from wowfish.errors import NotSupported
from wowfish.gui.presenter import Presenter
from wowfish.input._quartz import accessibility_available

PRIVACY = "x-apple.systempreferences:com.apple.preference.security?Privacy_"
BLACKHOLE = "https://existential.audio/blackhole/"
SOUND = "soun"  # AVMediaTypeAudio
NOT_ASKED, GRANTED = 0, 3  # AVAuthorizationStatus


@dataclass(frozen=True)
class Need:
    name: str
    why: str
    ok: Callable[[], bool]
    fix: Callable[[Callable[[], None]], None]  # gets what to call if it is put right at once
    button: Callable[[], str] = lambda: "Разрешить"


def open_url(url: str) -> None:
    NSWorkspace.sharedWorkspace().openURL_(NSURL.URLWithString_(url))


@cache
def _capture_device() -> Any:
    """AVCaptureDevice without one more package for the sake of two calls."""
    found: dict[str, Any] = {}
    path = "/System/Library/Frameworks/AVFoundation.framework"
    objc.loadBundle("AVFoundation", found, path, scan_classes=False)
    answer = {"callable": {"retval": {"type": b"v"}, "arguments": {0: {"type": b"^v"}, 1: {"type": b"Z"}}}}
    objc.registerMetaDataForSelector(
        b"AVCaptureDevice", b"requestAccessForMediaType:completionHandler:",
        {"arguments": {3: answer}},
    )  # fmt: skip
    return objc.lookUpClass("AVCaptureDevice")


def _microphone() -> int:
    return int(_capture_device().authorizationStatusForMediaType_(SOUND))


def _ask_microphone(done: Callable[[], None]) -> None:
    if _microphone() == NOT_ASKED:
        _capture_device().requestAccessForMediaType_completionHandler_(
            SOUND, lambda _ok: AppHelper.callAfter(done)
        )
    else:  # macOS asks only once
        open_url(PRIVACY + "Microphone")


def _allowed(check: Callable[..., tuple[bool, str]], request: bool = False) -> bool:
    try:
        return check(request)[0]
    except NotSupported:
        return False


def _ask(check: Callable[..., tuple[bool, str]], page: str) -> None:
    if not _allowed(check, request=True):
        open_url(PRIVACY + page)


def _hears(p: Presenter) -> bool:
    from wowfish.audio.devices import mac_device_name

    try:
        mac_device_name(p.cfg.audio.device)
    except AudioUnavailable:
        return False
    return True


def _fix_sound(p: Presenter, done: Callable[[], None]) -> None:
    """BlackHole may be there while the settings name a device that is gone."""
    if p.default_device() is None:
        open_url(BLACKHOLE)
    else:
        p.save_audio_device("")  # the first virtual device, which is BlackHole
        done()


def needs(p: Presenter) -> tuple[Need, ...]:
    seen_and_heard = (
        Need(
            "Запись экрана",
            "Чтобы видеть поплавок и слышать игру. После разрешения откройте программу заново.",
            lambda: _allowed(screen_capture_available),
            lambda _done: _ask(screen_capture_available, "ScreenCapture"),
        ),
        Need(
            "Универсальный доступ",
            "Чтобы нажимать клавиши в игре.",
            lambda: _allowed(accessibility_available),
            lambda _done: _ask(accessibility_available, "Accessibility"),
        ),
    )
    if p.audio_follows_window:  # Screen Recording covers the sound of the game too
        return seen_and_heard
    return (
        *seen_and_heard,
        Need(
            "Микрофон",
            "Так macOS называет доступ к звуку игры. Сам микрофон не слушается.",
            lambda: _microphone() == GRANTED,
            _ask_microphone,
        ),
        Need(
            "BlackHole",
            "Бесплатная программа, которая передаёт звук игры. Нужна версия 2ch.",
            lambda: _hears(p),
            lambda done: _fix_sound(p, done),
            lambda: "Скачать" if p.default_device() is None else "Подключить",
        ),
    )


def missing(p: Presenter) -> list[str]:
    return [n.name for n in needs(p) if not n.ok()]
