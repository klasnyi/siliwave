"""The Fish page's live picture of the game with the search zone drawn on it. Drag a corner of the
zone to resize it, or drag inside it to move it."""

from __future__ import annotations

from collections.abc import Callable
from typing import Any

import objc
from AppKit import (
    NSBezierPath,
    NSColor,
    NSCompositingOperationSourceOver,
    NSCursor,
    NSTrackingActiveInKeyWindow,
    NSTrackingArea,
    NSTrackingInVisibleRect,
    NSTrackingMouseEnteredAndExited,
    NSTrackingMouseMoved,
    NSView,
)
from Foundation import NSInsetRect, NSIntersectionRect, NSMakeRect, NSZeroRect

from wowfish.engine.events import Preview
from wowfish.gui import image, zone
from wowfish.gui import native as ui
from wowfish.gui.i18n import tr
from wowfish.vision.region import FULL, Region

HANDLE = 12  # side of a corner handle
GRAB = 14  # around a corner that still takes hold of it
SCAN_BAR = 6  # height of the scan bar along the zone's bottom edge


def _outline(rect: Any, color: Any) -> None:
    color.setStroke()
    path = NSBezierPath.bezierPathWithRect_(rect)
    path.setLineWidth_(2)
    path.stroke()


def _fill(rect: Any, color: Any) -> None:
    color.setFill()
    NSBezierPath.fillRect_(rect)


class LivePicture(NSView):
    @objc.python_method
    def setup(
        self, on_zone: Callable[[Region], None], on_drop: Callable[[Region], None], start: Region
    ) -> Any:
        """`on_zone` gets the zone while it is dragged, `on_drop` once, when it is let go."""
        self.on_zone, self.on_drop = on_zone, on_drop
        self.area = start  # the search zone; `zone` is taken by NSObject
        self.preview: Preview | None = None
        self.shot: Any = None  # the frame as an NSImage
        self.held: tuple[str, float, float, Region] | None = None  # grip, press fx, fy, zone then
        self.named = False  # the pointer is over the zone, so its name shows inside it
        self.setAccessibilityElement_(True)
        self.setAccessibilityRole_("AXImage")
        self.setAccessibilityLabel_(tr("Окно игры глазами бота"))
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
    def show(self, preview: Preview | None) -> None:
        """Put up the newest picture and what the bot marks on it; a no-op when nothing changed."""
        if preview is self.preview:
            return
        if preview is not None and (
            self.preview is None or preview.frame is not self.preview.frame
        ):  # a scan sends the same frame with new marks
            self.shot = ui.picture(preview.frame)
        self.preview = preview
        self.setNeedsDisplay_(True)

    def isFlipped(self) -> bool:
        return True

    def drawRect_(self, _dirty: Any) -> None:
        bounds = self.bounds()
        NSBezierPath.bezierPathWithRoundedRect_xRadius_yRadius_(bounds, 10, 10).addClip()
        _fill(bounds, NSColor.quaternarySystemFillColor())
        if self.preview is None:
            words = ui.styled(
                tr("Здесь появится картинка из игры"), 13, NSColor.secondaryLabelColor()
            )
            ui.draw_text(words, bounds.size.width / 2, bounds.size.height / 2, 0.5, 0.5)
            self.draw_zone(*self.fit())
            return
        x, y, w, h = self.fit()
        self.shot.drawInRect_fromRect_operation_fraction_respectFlipped_hints_(
            NSMakeRect(x, y, w, h), NSZeroRect, NSCompositingOperationSourceOver, 1.0, True, None
        )
        self.draw_zone(x, y, w, h)
        self.draw_gear(x, y, w)

    @objc.python_method
    def fit(self) -> tuple[int, int, int, int]:
        # no picture yet: the shape most screens have
        fh, fw = self.preview.frame.shape[:2] if self.preview is not None else (9, 16)
        size = self.bounds().size
        return image.fit_box(fw, fh, max(int(size.width), 1), max(int(size.height), 1))

    # -- the marks: zone, scan bar, gear or best match ---------------------------------------

    @objc.python_method
    def draw_zone(self, px: int, py: int, w: int, h: int) -> None:
        x0, y0, x1, y1 = self.area.to_box(w, h)
        # kept a point inside the picture so a whole-window zone still shows its outline
        r = NSIntersectionRect(
            NSMakeRect(px + x0, py + y0, x1 - x0, y1 - y0),
            NSInsetRect(NSMakeRect(px, py, w, h), 1, 1),
        )
        color = NSColor.systemYellowColor()
        _outline(r, color)
        left, top = r.origin.x, r.origin.y
        right, bottom = left + r.size.width, top + r.size.height
        for cx in (left, right - HANDLE):
            for cy in (top, bottom - HANDLE):
                _fill(NSMakeRect(cx, cy, HANDLE, HANDLE), color)
        if self.preview is not None and self.preview.scan is not None:
            a, long = left + HANDLE + 4, r.size.width - 2 * (HANDLE + 4)
            at = bottom - SCAN_BAR - 2
            _fill(NSMakeRect(a, at, long, SCAN_BAR), NSColor.systemGrayColor())
            _fill(NSMakeRect(a, at, long * self.preview.scan, SCAN_BAR), color)
            words = tr(f"Ищу шестерёнку в зоне: {self.preview.scan:.0%}")
            ui.draw_text(ui.styled(words, 11, color), a, at - 4, 0, 1)
        if self.area == FULL:
            self.hint(tr("Потяните за углы: оставьте место, куда падает поплавок"), r)
        elif self.named:
            self.hint(tr("Зона поиска"), r)

    @objc.python_method
    def hint(self, words: str, zone_rect: Any) -> None:
        """A line at the top of the zone, on a dark strip: the game under it can be any colour."""
        line = ui.styled(words, 12, NSColor.whiteColor(), ui.SEMIBOLD)
        size, x = line.size(), zone_rect.origin.x + zone_rect.size.width / 2
        y = zone_rect.origin.y + 10
        NSColor.blackColor().colorWithAlphaComponent_(0.6).setFill()
        strip = NSMakeRect(x - size.width / 2 - 8, y - 3, size.width + 16, size.height + 6)
        NSBezierPath.bezierPathWithRoundedRect_xRadius_yRadius_(strip, 6, 6).fill()
        ui.draw_text(line, x, y, 0.5)

    @objc.python_method
    def draw_gear(self, px: int, py: int, w: int) -> None:
        if self.preview.box is None:
            return
        k = w / self.preview.frame.shape[1]  # frame pixels -> drawn points
        x, y, bw, bh = (v * k for v in self.preview.box)
        score = self.preview.score  # None: the gear itself; a number: the best match so far
        color = NSColor.systemGreenColor() if score is None else NSColor.systemOrangeColor()
        _outline(NSMakeRect(px + x - 2, py + y - 2, bw + 4, bh + 4), color)
        if score is not None:
            ui.draw_text(ui.styled(f"{score:.2f}", 11, color), px + x - 2, py + y - 5, 0, 1)

    # -- dragging the zone -------------------------------------------------------------------

    @objc.python_method
    def at(self, event: Any) -> tuple[float, float]:
        """The pointer's place in the picture, as fractions of it."""
        p = self.convertPoint_fromView_(event.locationInWindow(), None)
        x, y, w, h = self.fit()
        return (p.x - x) / w, (p.y - y) / h

    @objc.python_method
    def grip(self, event: Any) -> str | None:
        _, _, w, h = self.fit()
        return zone.grip(self.area, *self.at(event), GRAB / w, GRAB / h)

    @objc.python_method
    def name(self, show: bool) -> None:
        if show != self.named:
            self.named = show
            self.setNeedsDisplay_(True)

    def mouseMoved_(self, event: Any) -> None:
        grip = self.grip(event)
        self.name(grip is not None)
        cursor = NSCursor.arrowCursor()
        if grip:
            cursor = NSCursor.openHandCursor() if grip == "move" else NSCursor.crosshairCursor()
        cursor.set()

    def mouseExited_(self, _event: Any) -> None:
        self.name(False)
        NSCursor.arrowCursor().set()

    def mouseDown_(self, event: Any) -> None:
        grip = self.grip(event)
        self.held = (grip, *self.at(event), self.area) if grip else None

    def mouseUp_(self, _event: Any) -> None:
        if self.held is not None and self.area != self.held[3]:
            self.on_drop(self.area)
        self.held = None

    def mouseDragged_(self, event: Any) -> None:
        if self.held is None:
            return
        grip, fx0, fy0, start = self.held
        fx, fy = self.at(event)
        if grip == "move":
            self.area = zone.pan(start, fx - fx0, fy - fy0)
        else:
            self.area = zone.resize(self.area, grip, fx, fy)
        self.setNeedsDisplay_(True)
        self.on_zone(self.area)

    @objc.python_method
    def reset(self) -> None:
        self.area = FULL
        self.setNeedsDisplay_(True)
        self.on_zone(FULL)
        self.on_drop(FULL)
