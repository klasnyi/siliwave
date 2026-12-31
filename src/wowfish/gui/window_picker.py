"""The window picker: every open window with its snapshot, the likely game first.

The user says which window is the game, as in a screen share; the bot never picks one itself.
Snapshots are made on a worker thread and handed over to the main one."""

from __future__ import annotations

import threading
from collections.abc import Callable
from typing import Any

import objc
from AppKit import (
    NSBackingStoreBuffered,
    NSColor,
    NSImageScaleProportionallyUpOrDown,
    NSImageView,
    NSPanel,
    NSView,
    NSWindowStyleMaskTitled,
)
from Foundation import NSMakeRect, NSObject
from PyObjCTools import AppHelper

from wowfish.capture import WindowRef
from wowfish.capture.choices import WindowChoice, window_choices, window_snapshot
from wowfish.errors import NotSupported
from wowfish.gui import native as ui
from wowfish.gui.i18n import tr

THUMB_W, THUMB_H = 160, 90


class PickRow(NSView):
    """A click anywhere in the row chooses it, a double click takes it."""

    def mouseDown_(self, event: Any) -> None:
        self.choose()
        if event.clickCount() == 2:
            self.take()


class Picker(NSObject):
    @objc.python_method
    def setup(
        self, parent: Any, on_done: Callable[[WindowRef | None], None],
        choices: Callable[[], list[WindowChoice]],
    ) -> Any:  # fmt: skip
        self.parent, self.on_done, self.choices = parent, on_done, choices
        self.found: list[WindowChoice] = []
        self.selected = 0
        self.generation = 0  # snapshots of an older list are dropped
        self.panel = NSPanel.alloc().initWithContentRect_styleMask_backing_defer_(
            NSMakeRect(0, 0, 620, 520), NSWindowStyleMaskTitled, NSBackingStoreBuffered, True
        )
        self.refresh()
        return self

    @objc.python_method
    def refresh(self) -> None:
        self.generation += 1
        self.selected, self.radios, self.thumbs = 0, [], []
        trouble = ""
        try:
            self.found = self.choices()
        except (NotSupported, OSError) as e:
            self.found, trouble = [], tr(str(e))
        again = ui.button(tr("Обновить"), self.refresh, "arrow.clockwise")
        cancel = ui.button(tr("Отмена"), lambda: self.finish(None))
        cancel.setKeyEquivalent_("\x1b")
        use = ui.primary(ui.button(tr("Выбрать"), self.use))
        use.setEnabled_(bool(self.found))
        if self.found:
            body = [ui.box([self.row(i, c) for i, c in enumerate(self.found)])]
        else:
            body = [ui.warning(trouble or tr("Окон не видно. Запустите игру и нажмите «Обновить»."))]
        title = ui.heading(tr("Где игра?"), tr("Выберите окно World of Warcraft."))
        view = ui.page([title, *body], left=[again], right=[cancel, use])
        view.setFrame_(NSMakeRect(0, 0, 620, 520))
        self.panel.setContentView_(view)
        if self.found:
            self.choose(0)
            threading.Thread(
                target=self.make_snapshots, args=(self.generation, list(self.found)),
                name="wowfish-snapshots", daemon=True,
            ).start()  # fmt: skip

    @objc.python_method
    def row(self, i: int, choice: WindowChoice) -> Any:
        w = choice.window
        thumb = NSImageView.alloc().init()
        thumb.setImageScaling_(NSImageScaleProportionallyUpOrDown)
        thumb.widthAnchor().constraintEqualToConstant_(THUMB_W).setActive_(True)
        thumb.heightAnchor().constraintEqualToConstant_(THUMB_H).setActive_(True)
        about = " · ".join(x for x in (choice.app, f"{w.width}×{w.height}") if x)
        lines = [
            ui.label(w.title, 13, ui.MEDIUM),
            ui.label(about, 12, ui.REGULAR, NSColor.secondaryLabelColor()),
        ]
        if choice.guess:
            lines.append(
                ui.label(tr("Похоже на игру"), 12, ui.MEDIUM, NSColor.systemGreenColor())
            )
        dot = ui.radio(w.title, lambda: self.choose(i))
        self.radios.append(dot)
        self.thumbs.append(thumb)
        holder = PickRow.alloc().init()
        holder.choose, holder.take = lambda: self.choose(i), self.use
        ui.pin(ui.row([dot, thumb, ui.column(lines, 2)], 12), holder)
        return holder

    @objc.python_method
    def choose(self, i: int) -> None:
        self.selected = i
        for n, dot in enumerate(self.radios):
            dot.setState_(int(n == i))

    @objc.python_method
    def make_snapshots(self, generation: int, found: list[WindowChoice]) -> None:
        for i, choice in enumerate(found):
            if generation != self.generation:
                return  # closed or refreshed: nobody is waiting for these
            shot = window_snapshot(choice.window, THUMB_W * 2)
            if shot is not None:
                AppHelper.callAfter(self.put_snapshot, generation, i, shot)

    @objc.python_method
    def put_snapshot(self, generation: int, i: int, shot: Any) -> None:
        if generation == self.generation:
            self.thumbs[i].setImage_(ui.picture(shot))

    @objc.python_method
    def use(self) -> None:
        if self.found:
            self.finish(self.found[self.selected].window)

    @objc.python_method
    def finish(self, picked: WindowRef | None) -> None:
        self.generation += 1
        self.parent.endSheet_(self.panel)
        self.panel.orderOut_(None)
        on_done, self.on_done = self.on_done, lambda _picked: None
        on_done(picked)


def pick_window(
    parent: Any,
    on_done: Callable[[WindowRef | None], None],
    *,
    choices: Callable[[], list[WindowChoice]] = window_choices,
) -> Any:
    """Open the picker over the window `parent` and return it at once; keep it until `on_done`,
    which gets the picked window, or None when the user cancelled."""
    picker = Picker.alloc().init().setup(parent, on_done, choices)
    parent.beginSheet_completionHandler_(picker.panel, lambda _code: None)
    return picker
