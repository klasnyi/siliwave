"""One app's audio on macOS 14.2+: a Core Audio process tap, read through soundcard.

The tap hangs on a private aggregate device, which macOS shows to this process only. soundcard
records from that device the same way it does from BlackHole, resampling included, so the scores
stay comparable. The app is still heard in the speakers.
"""

from __future__ import annotations

import ctypes
import time
import uuid
from functools import cache
from typing import Any

import numpy as np
import objc
from Foundation import NSDictionary, NSProcessInfo

from wowfish.audio import AudioUnavailable
from wowfish.audio._soundcard import SoundcardSource

FRAMEWORK = "/System/Library/Frameworks/CoreAudio.framework"
WAIT_S = 0.1  # macOS sends nothing at all while the app is silent, so a read must not wait for good
SYSTEM = 1  # kAudioObjectSystemObject


class _Address(ctypes.Structure):
    _fields_ = [("selector", ctypes.c_uint32), ("scope", ctypes.c_uint32), ("element", ctypes.c_uint32)]


def _code(four: str) -> int:
    return int.from_bytes(four.encode(), "big")


@cache
def _core() -> tuple[Any, Any]:
    """The library and the CATapDescription class; AudioUnavailable before macOS 14.2."""
    if not NSProcessInfo.processInfo().isOperatingSystemAtLeastVersion_((14, 2, 0)):
        raise AudioUnavailable("звук одной программы доступен с macOS 14.2")
    lib = ctypes.CDLL(f"{FRAMEWORK}/CoreAudio")
    objc.loadBundle("CoreAudio", {}, FRAMEWORK, scan_classes=False)
    create, description = lib.AudioHardwareCreateProcessTap, objc.lookUpClass("CATapDescription")
    u32, ptr = ctypes.c_uint32, ctypes.c_void_p
    create.argtypes = [ptr, ptr]
    lib.AudioHardwareCreateAggregateDevice.argtypes = [ptr, ptr]
    lib.AudioHardwareDestroyAggregateDevice.argtypes = [u32]
    lib.AudioHardwareDestroyProcessTap.argtypes = [u32]
    lib.AudioObjectGetPropertyData.argtypes = [u32, ptr, u32, ptr, ptr, ptr]
    return lib, description


def available() -> bool:
    try:
        _core()
    except AudioUnavailable:
        return False
    return True


def _check(status: int, what: str) -> None:
    if status:
        raise AudioUnavailable(f"не удалось подключиться к звуку игры: {what}, код {status}")


def _process(pid: int) -> int:
    """Core Audio's own number of a process; 0 while the process has not touched audio."""
    lib, _ = _core()
    address = _Address(_code("id2p"), _code("glob"), 0)
    asked, found, size = ctypes.c_int32(pid), ctypes.c_uint32(0), ctypes.c_uint32(4)
    _check(
        lib.AudioObjectGetPropertyData(
            SYSTEM, ctypes.byref(address), 4, ctypes.byref(asked), ctypes.byref(size), ctypes.byref(found)
        ),
        "поиск программы",
    )
    return found.value


class ProcessTapSource:
    def __init__(self, pid: int, sample_rate: int = 22050) -> None:
        self.pid = pid
        self.name = f"pid {pid}"
        self.sample_rate = sample_rate
        self._tap = self._device = 0
        self._source: SoundcardSource | None = None
        self._left = np.zeros(0, dtype=np.float32)

    def __enter__(self) -> ProcessTapSource:
        try:
            self._open()
        except BaseException:
            self._close()
            raise
        return self

    def _open(self) -> None:
        from soundcard.coreaudio import _Microphone  # a private device is not in all_microphones()

        process = _process(self.pid)
        if not process:
            raise AudioUnavailable("игра ещё не играла звук; включите в ней звук и попробуйте снова")
        lib, description = _core()
        about = description.alloc().initMonoMixdownOfProcesses_([process])
        about.setPrivate_(True)
        about.setName_("Siliwave")
        made = ctypes.c_uint32(0)
        _check(lib.AudioHardwareCreateProcessTap(objc.pyobjc_id(about), ctypes.byref(made)), "захват")
        self._tap = made.value
        settings = NSDictionary.dictionaryWithDictionary_(
            {
                "name": "Siliwave",
                "uid": str(uuid.uuid4()),
                "private": True,
                "tapautostart": True,
                "taps": [{"uid": about.UUID().UUIDString(), "drift": True}],
            }
        )
        made = ctypes.c_uint32(0)
        _check(
            lib.AudioHardwareCreateAggregateDevice(objc.pyobjc_id(settings), ctypes.byref(made)),
            "устройство",
        )
        self._device = made.value
        self._source = SoundcardSource(_Microphone(id=self._device), self.sample_rate)
        self._source.__enter__()

    def _close(self, *exc: object) -> None:
        lib, _ = _core()
        source, self._source = self._source, None
        try:
            if source is not None:
                source.__exit__(*exc)
        finally:
            if self._device:
                lib.AudioHardwareDestroyAggregateDevice(self._device)
            if self._tap:
                lib.AudioHardwareDestroyProcessTap(self._tap)
            self._tap = self._device = 0

    def __exit__(self, *exc: object) -> None:
        self._close(*exc)

    def read(self, n_frames: int) -> np.ndarray:
        """What has come, up to n_frames; empty when the app has been silent for WAIT_S."""
        assert self._source is not None
        recorder = self._source._rec
        deadline = time.monotonic() + WAIT_S
        while not recorder._queue and not len(self._left):
            if time.monotonic() >= deadline:
                return np.zeros(0, dtype=np.float32)
            time.sleep(0.005)
        if len(self._left) < n_frames and recorder._queue:
            self._left = np.concatenate([self._left, recorder.record(numframes=None)[:, 0]])
        out, self._left = self._left[:n_frames], self._left[n_frames:]
        return np.ascontiguousarray(out, dtype=np.float32)
