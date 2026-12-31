"""How the window looks, which language it speaks, and which steps are ticked off. Kept in its own
file beside config.toml: the bot's settings are none of its business, and `save_config` would drop
keys it does not know."""

from __future__ import annotations

import json
import os
from dataclasses import asdict, dataclass, field, replace
from pathlib import Path
from typing import Any

from wowfish import paths
from wowfish.gui.zone import MIN_SIDE

LANGUAGES = ("system", "ru", "en")
APPEARANCES = ("system", "light", "dark")


@dataclass(frozen=True)
class Prefs:
    language: str = "system"
    appearance: str = "system"
    on_top: bool = False  # the window stays above the others
    done: tuple[str, ...] = ()  # steps of the Get ready page the user has ticked
    gears: dict[str, tuple[int, float]] = field(default_factory=dict)  # Presenter.gears
    zone: tuple[float, ...] = ()  # left, top, right, bottom of the search zone; empty: all of it


def file() -> Path:
    return paths.config_dir() / "interface.json"


def load() -> Prefs:
    """What was saved; a missing or damaged file, or a value we do not know, means the default."""
    try:
        raw = json.loads(file().read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return Prefs()
    if not isinstance(raw, dict):
        return Prefs()
    language, appearance, done = raw.get("language"), raw.get("appearance"), raw.get("done")
    return Prefs(
        language if language in LANGUAGES else "system",
        appearance if appearance in APPEARANCES else "system",
        raw.get("on_top") is True,
        tuple(s for s in done if isinstance(s, str)) if isinstance(done, list) else (),
        _gears(raw.get("gears")),
        _zone(raw.get("zone")),
    )


def _gears(raw: Any) -> dict[str, tuple[int, float]]:
    found = {}
    for window, gear in raw.items() if isinstance(raw, dict) else ():
        match gear:
            case [int(size), float(score)] if 8 <= size <= 200 and 0 < score <= 1:
                found[window] = (size, score)
    return found


def _zone(raw: Any) -> tuple[float, ...]:
    """A zone the bot could have been given, or none: a wrong one would hide the bobber for good."""
    if not isinstance(raw, list) or len(raw) != 4:
        return ()
    if not all(isinstance(v, (int, float)) and 0 <= v <= 1 for v in raw):
        return ()
    left, top, right, bottom = raw
    least = MIN_SIDE - 1e-6
    return tuple(raw) if right - left >= least and bottom - top >= least else ()


def save(prefs: Prefs) -> None:
    tmp = file().with_suffix(".tmp")
    tmp.write_text(json.dumps(asdict(prefs)), encoding="utf-8")
    os.replace(tmp, file())


def change(**what: Any) -> Prefs:
    now = replace(load(), **what)
    save(now)
    return now
