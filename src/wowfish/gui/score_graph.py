"""The Fish page's graph: how much the sound of the current cast is like each splash clip."""

from __future__ import annotations

from typing import Any

import objc
from AppKit import (
    NSBezierPath,
    NSColor,
    NSTrackingActiveInKeyWindow,
    NSTrackingArea,
    NSTrackingInVisibleRect,
    NSTrackingMouseEnteredAndExited,
    NSTrackingMouseMoved,
    NSView,
)
from Foundation import NSMakeRect, NSZeroRect

from wowfish.assets import CLIP_NAMES
from wowfish.gui import native as ui
from wowfish.gui.i18n import tr
from wowfish.gui.presenter import ScoreTrace
from wowfish.vision.region import clamp

GAP = 6
LINE = 15  # height of a line of text
SWATCH = 14  # length of a colour sample
SILENT = -1.0  # the detector's score for a slice too quiet to match; drawn at 0, like the log


def clip_colors() -> dict[str, Any]:
    """One per clip, always with its name beside it: colour alone does not tell them apart."""
    colors = (
        NSColor.systemBlueColor(),
        NSColor.systemOrangeColor(),
        NSColor.systemGreenColor(),
        NSColor.systemPurpleColor(),
    )
    return dict(zip(CLIP_NAMES, colors, strict=True))


def _line(points: list[tuple[float, float]], color: Any, width: float = 1, dash: Any = None) -> None:
    path = NSBezierPath.bezierPath()
    path.moveToPoint_(points[0])
    for p in points[1:]:
        path.lineToPoint_(p)
    path.setLineWidth_(width)
    if dash:
        path.setLineDash_count_phase_(dash, len(dash), 0)
    color.setStroke()
    path.stroke()


class ScoreGraph(NSView):
    @objc.python_method
    def setup(self) -> Any:
        self.trace: ScoreTrace | None = None
        self.span = 30.0
        self.key: tuple[int, int, float] | None = None
        self.pointer: float | None = None  # x of the pointer over the graph
        self.setAccessibilityElement_(True)
        self.setAccessibilityRole_("AXImage")
        self.setAccessibilityLabel_(tr("Насколько звук похож на всплеск"))
        what = (
            NSTrackingMouseMoved
            | NSTrackingMouseEnteredAndExited
            | NSTrackingActiveInKeyWindow
            | NSTrackingInVisibleRect
        )
        self.addTrackingArea_(
            NSTrackingArea.alloc().initWithRect_options_owner_userInfo_(
                NSZeroRect, what, self, None
            )
        )
        return self

    @objc.python_method
    def show(self, trace: ScoreTrace, span_s: float) -> None:
        """Draw `trace` over 0..span_s seconds since the bobber was found; no-op if unchanged."""
        key = (id(trace), trace.version, span_s)
        if key != self.key:
            self.trace, self.span, self.key = trace, max(span_s, 1.0), key
            self.setNeedsDisplay_(True)

    def isFlipped(self) -> bool:
        return True

    def mouseMoved_(self, event: Any) -> None:
        self.pointer = self.convertPoint_fromView_(event.locationInWindow(), None).x
        self.setNeedsDisplay_(True)

    def mouseExited_(self, _event: Any) -> None:
        self.pointer = None
        self.setNeedsDisplay_(True)

    def drawRect_(self, _dirty: Any) -> None:
        size = self.bounds().size
        colors, muted = clip_colors(), NSColor.secondaryLabelColor()
        x = 0.0
        for name in CLIP_NAMES:
            _line([(x, LINE / 2), (x + SWATCH, LINE / 2)], colors[name], 3)
            words = ui.styled(name)
            ui.draw_text(words, x + SWATCH + GAP, 0)
            x += SWATCH + 3 * GAP + words.size().width
        x0, x1, y0, y1 = 26.0, size.width - 14, LINE + 12.0, size.height - LINE - GAP
        if x1 - x0 < 120 or y1 - y0 < 40:
            return

        def at(t: float, score: float) -> tuple[float, float]:
            return (
                x0 + (x1 - x0) * clamp(t / self.span, 0.0, 1.0),
                y1 - (y1 - y0) * clamp(score, 0.0, 1.0),
            )

        for s in (0.0, 0.5, 1.0):
            _line([at(0, s), at(self.span, s)], NSColor.separatorColor())
            ui.draw_text(ui.styled(f"{s:.1f}", 10, muted), x0 - GAP, at(0, s)[1], 1, 0.5)
        step = 5 if self.span > 10 else 1
        for t in range(0, int(self.span) + 1, step):
            ui.draw_text(ui.styled(tr(f"{t} с"), 10, muted), at(t, 0)[0], y1 + 4, 0.5)
        trace = self.trace
        if trace is None or not trace.points:
            words = ui.styled(
                tr("График появится, когда бот найдёт поплавок"), 12, muted
            )
            ui.draw_text(words, (x0 + x1) / 2, at(0, 0.75)[1], 0.5, 0.5)  # between two grid lines
            return
        for name in CLIP_NAMES:
            # silent slices sit at 0: they cannot reach the threshold either
            points = [at(t - trace.t0, peaks.get(name, SILENT)) for t, peaks in trace.points]
            _line(points if len(points) > 1 else points * 2, colors[name], 2)
        if trace.threshold is not None:
            _line([at(0, trace.threshold), at(self.span, trace.threshold)], muted, 1, (6, 4))
            words = ui.styled(tr(f"порог {trace.threshold:.2f}"), 10, muted)
            ui.draw_text(words, x1, at(0, trace.threshold)[1] - 2, 1, 1)
        if trace.bite is not None:
            t, clip, score = trace.bite
            x = at(t - trace.t0, 0)[0]
            _line([(x, y0), (x, y1)], NSColor.labelColor(), 1, (2, 3))
            right = x > (x0 + x1) / 2  # keep the words inside the graph
            words = ui.styled(tr(f"поклёвка {score:.2f} {clip}"), 11, None, ui.SEMIBOLD)
            ui.draw_text(words, x - GAP if right else x + GAP, y0, 1 if right else 0)
        elif trace.timed_out:
            words = ui.styled(tr(f"всплеска не было {self.span:g} с"), 11, muted)
            ui.draw_text(words, x1, y0, 1)
        if self.pointer is not None and x0 <= self.pointer <= x1:
            self.readout(trace, at, colors, x0, x1, y0, y1)

    @objc.python_method
    def readout(
        self, trace: ScoreTrace, at: Any, colors: Any, x0: float, x1: float, y0: float, y1: float
    ) -> None:
        """Every clip's score at the slice nearest to the pointer."""
        t = (self.pointer - x0) / (x1 - x0) * self.span
        when, peaks = min(trace.points, key=lambda p: abs(p[0] - trace.t0 - t))
        x = at(when - trace.t0, 0)[0]
        _line([(x, y0), (x, y1)], NSColor.secondaryLabelColor(), 1, (2, 2))
        rows = [(ui.styled(tr(f"{when - trace.t0:.1f} с")), None)]
        for name, s in sorted(peaks.items(), key=lambda kv: -kv[1]):
            rows.append((ui.styled(f"{name}  {max(s, 0.0):.2f}"), colors[name]))
        w = SWATCH + 3 * GAP + max(words.size().width for words, _ in rows)
        left = x + GAP if x + GAP + w <= x1 else x - GAP - w
        card = NSMakeRect(left, y0, w, 2 * GAP + LINE * len(rows))
        NSColor.windowBackgroundColor().setFill()
        NSBezierPath.bezierPathWithRoundedRect_xRadius_yRadius_(card, 6, 6).fill()
        for i, (words, color) in enumerate(rows):
            y = y0 + GAP + LINE * i
            if color is not None:
                _line([(left + GAP, y + LINE / 2), (left + GAP + SWATCH, y + LINE / 2)], color, 3)
            ui.draw_text(words, left + 2 * GAP + SWATCH, y)
