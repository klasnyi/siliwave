"""The window in Russian or English.

The Russian text is the key, the English one is in english.py. `tr` takes the finished line, not a
template, so the engine and the presenter go on making Russian lines and know nothing of languages:
the window passes everything it shows through `tr`."""

from __future__ import annotations

import re

from wowfish.gui.english import ENGLISH

_FIELD = re.compile(r"\{(\w+)\}")
_CYRILLIC = re.compile("[А-Яа-яЁё]")
_language = "ru"


def system_language() -> str:
    """Russian when the Mac speaks Russian, else English."""
    try:
        from Foundation import NSLocale
    except ImportError:
        return "en"
    first = next(iter(NSLocale.preferredLanguages()), "en")
    return "ru" if first.startswith("ru") else "en"


def set_language(choice: str) -> None:
    """`choice` is a value of prefs.LANGUAGES."""
    global _language
    _language = system_language() if choice == "system" else choice


def language() -> str:
    return _language


def _pattern(template: str) -> re.Pattern[str]:
    parts = _FIELD.split(template)  # text, name, text, name, ... text
    out = [re.escape(p) if i % 2 == 0 else f"(?P<{p}>.*?)" for i, p in enumerate(parts)]
    return re.compile("".join(out), re.DOTALL)


# The one with the most text of its own goes first: «{a}. {b}.» fits nearly everything.
_PATTERNS = [
    (_pattern(ru), en)
    for ru, en in sorted(
        ((ru, en) for ru, en in ENGLISH.items() if _FIELD.search(ru)),
        key=lambda pair: -len(_FIELD.sub("", pair[0])),
    )
]


def tr(text: str) -> str:
    """`text` in the chosen language; a line with no translation stays as it is."""
    if _language == "ru" or not _CYRILLIC.search(text):
        return text
    if text in ENGLISH:
        return ENGLISH[text]
    for pattern, en in _PATTERNS:
        if m := pattern.fullmatch(text):
            return _FIELD.sub(lambda f, m=m: tr(m[f[1]]), en)
    return text
