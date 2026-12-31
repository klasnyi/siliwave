"""Where a picture goes in the space there is."""

from __future__ import annotations

from wowfish.capture import Box


def fit_box(fw: int, fh: int, cw: int, ch: int) -> Box:
    """Where a fw x fh picture goes in a cw x ch space: as large as fits, same shape, centred.
    Returns x, y, w, h."""
    scale = min(cw / fw, ch / fh)
    w, h = max(1, round(fw * scale)), max(1, round(fh * scale))
    return (cw - w) // 2, (ch - h) // 2, w, h
