"""The Fish page. On top what is going on, in plain words, and the one main button; then the live
picture and the catch; under them the sound graph or the log, for whoever wants the details."""

from __future__ import annotations

import re
from collections.abc import Callable, Sequence
from dataclasses import replace
from typing import Any

from AppKit import NSColor

from wowfish.config import ConfigError
from wowfish.gui import native as ui
from wowfish.gui import prefs
from wowfish.gui.i18n import tr
from wowfish.gui.live_picture import LivePicture
from wowfish.gui.permissions import missing
from wowfish.gui.presenter import Presenter, View
from wowfish.gui.score_graph import ScoreGraph
from wowfish.gui.window_picker import pick_window
from wowfish.vision.region import FULL, Region

# state -> its name and what it means; "" is filled in from what the bot itself says
STATE = {
    "CASTING": ("Забрасывает", "Ищу поплавок на воде"),
    "WAIT_BITE": ("Ждёт поклёвку", "Поплавок найден, слушаю всплеск"),
    "INTERACT": ("Вытаскивает", "Забираю добычу"),
    "PAUSED": ("На паузе", ""),
    "STOPPED": ("Ловля закончена", ""),
}
CATCH_WIDTH = 230
# The presenter only logs the first, and «stopped» covers the second at once; both have to be seen.
TROUBLES = ("Не удалось запустить: ", "Ошибка: ")


class FishPage:
    def __init__(
        self, presenter: Presenter, window: Any, view: View, log: Sequence[str],
        prepare: Callable[[], None],
    ) -> None:  # fmt: skip
        """`log` has the lines of `view` already."""
        self.p, self.window, self.prepare = presenter, window, prepare
        self.picker: Any = None
        self.toggle = ""  # what the main button is now: idle | running | paused
        self.ready = True
        self.dot = ui.symbol("circle.fill", 12, NSColor.systemGrayColor())
        self.state = ui.label("", 22, ui.BOLD)
        self.about = ui.label("", 13, ui.REGULAR, NSColor.secondaryLabelColor())
        self.start = ui.primary(ui.button("", lambda: self.main()))
        self.stop = ui.button(tr("Стоп"), self.p.stop, "stop.fill")
        self.main: Callable[[], None] = self._start
        top = ui.row(
            [ui.column([ui.row([self.dot, self.state], 8), self.about], 3), self.stop, self.start]
        )
        self.trouble = ui.text("", 13, NSColor.labelColor())
        sign = ui.symbol("exclamationmark.triangle.fill", 16, NSColor.systemOrangeColor())
        self.fix = ui.button(tr("К подготовке"), prepare)
        self.trouble_card = ui.box(
            [ui.row([sign, self.trouble, self.fix])],
            NSColor.systemOrangeColor().colorWithAlphaComponent_(0.12),
        )

        self.picture = LivePicture.alloc().init().setup(
            self.p.set_zone, self._keep_zone, self.p.zone
        )
        shape = self.picture.heightAnchor().constraintEqualToAnchor_multiplier_(
            self.picture.widthAnchor(), 9 / 16
        )
        shape.setPriority_(400)  # gives way to the size the user has given the window
        shape.setActive_(True)
        middle = ui.side_by_side(self.picture, self._catch_card(), CATCH_WIDTH)
        note = ui.text(
            tr(
                "Бот ищет поплавок только внутри жёлтой рамки: чем она меньше, тем быстрее. Рамка "
                "запоминается. Камеру в игре не двигайте. Прямо из игры: ⌥⌘P – пауза, ⌥⌘S – стоп."
            ),
            12,
        )
        self.whole = ui.button(tr("Искать везде"), self.picture.reset)
        self.whole.setHidden_(self.p.zone == FULL)

        self.graph = ScoreGraph.alloc().init().setup()
        self.log = ui.Log.alloc().init().setup([tr(s) for s in log])
        self.log.view.setHidden_(True)
        details = ui.side_by_side(self.graph, ui.spacer(), 0)
        ui.pin(self.log.view, details)
        details.heightAnchor().constraintGreaterThanOrEqualToConstant_(130).setActive_(True)
        self.which = ui.segments(
            [tr("Звук"), tr("Журнал")], 0, self._show_details, tr("Подробности")
        )
        self.skip = ui.checkbox(
            tr("Пока без приманок и еды"), presenter.skip_keypresses, self.p.set_skip_keypresses
        )
        self.view = ui.fill(
            [top, self.trouble_card, middle, ui.row([note, self.whole], 16), ui.row([self.which, ui.spacer(), self.skip]), details]
        )
        self.check()
        self.render(replace(view, new_lines=[]))

    def _catch_card(self) -> Any:
        grey = NSColor.secondaryLabelColor()
        self.caught, self.casts = ui.label("0", 44, ui.BOLD), ui.label("", 13, ui.REGULAR, grey)
        self.facts = [ui.label("", 13, ui.MEDIUM) for _ in range(4)]
        rows = [
            ui.row([ui.label(tr(name), 13, ui.REGULAR, grey), ui.spacer(), ui.keep_size(fact)])
            for name, fact in zip(("В час", "Поклёвок", "Упущено", "Время"), self.facts, strict=True)
        ]
        card = ui.box([ui.column([ui.section(tr("Поймано")), self.caught, self.casts], 0), *rows])
        holder = ui.column([card])  # keeps its own height beside the picture
        return holder

    def _keep_zone(self, zone: Region) -> None:
        """For the next time the app is opened."""
        whole = zone == FULL
        prefs.change(zone=() if whole else (zone.left, zone.top, zone.right, zone.bottom))
        self.whole.setHidden_(whole)

    def _show_details(self, i: int) -> None:
        self.graph.setHidden_(i != 0)
        self.log.view.setHidden_(i != 1)

    # -- what is in the way --------------------------------------------------------------------

    def check(self) -> bool:
        """Show what is missing for fishing, if anything; True when nothing is."""
        names = missing(self.p)
        self.ready = not names
        self._trouble(tr("Не хватает: ") + ", ".join(tr(n) for n in names) if names else "", True)
        self.skip.setHidden_(not self.p.cfg.game.keypress)
        return self.ready

    def _trouble(self, words: str, fixable: bool = False) -> None:
        self.trouble.setStringValue_(words)
        self.fix.setHidden_(not fixable)
        self.trouble_card.setHidden_(not words)

    # -- the buttons ---------------------------------------------------------------------------

    def _start(self) -> None:
        if self.picker is not None:
            return  # the list of windows is already open
        if not self.check():
            self.prepare()
            return
        self.picker = pick_window(self.window, self._start_with)

    def _start_with(self, window: Any) -> None:
        self.picker = None
        if window is None:
            return
        try:
            self.p.start(window)
        except (ConfigError, OSError) as e:  # the settings were damaged while the app was open
            self._trouble(tr(str(e)))

    def _show_toggle(self, view: View) -> None:
        if not view.running:
            key, words, sign, run = "idle", "Старт", "play.fill", self._start
        elif view.paused:
            key, words, sign, run = "paused", "Продолжить", "play.fill", self.p.resume
        else:
            key, words, sign, run = "running", "Пауза", "pause.fill", self.p.pause
        if key != self.toggle:
            self.toggle, self.main = key, run
            self.start.setTitle_(tr(words))
            self.start.setImage_(ui.symbol(sign, 13).image())
            self.start.setImagePosition_(self.stop.imagePosition())
            self.stop.setHidden_(not view.running)

    # -- the newest state ----------------------------------------------------------------------

    def _words(self, view: View) -> tuple[str, str]:
        """The state and what it means, both in Russian."""
        if not view.running and view.state != "STOPPED":
            if self.ready:
                return "Можно ловить", "Встаньте у воды и нажмите «Старт»"
            return "Пока не готово", "Осталось закончить подготовку"
        name, about = STATE.get(view.state, ("Между забросами", ""))
        if view.did.startswith("Ошибка: "):
            about = view.did
        elif not about:  # why it stands still, or what comes next
            about = view.did if view.state in ("PAUSED", "STOPPED") else view.next
        return name, about

    def render(self, view: View) -> None:
        if view.state == "PAUSED":
            color = NSColor.systemOrangeColor()
        else:
            color = NSColor.systemGreenColor() if view.running else NSColor.systemGrayColor()
        self.dot.setContentTintColor_(color)
        name, about = self._words(view)
        self.state.setStringValue_(tr(name))
        self.about.setStringValue_(tr(about))
        self._counts(view.stats)
        self._show_toggle(view)
        self.picture.show(view.preview)
        self.graph.show(view.trace, self.p.cfg.run.cast_timeout_s)
        self.log.add([tr(s) for s in view.new_lines])
        for line in view.new_lines:
            if (words := line.split("  ", 1)[1]).startswith(TROUBLES):
                self._trouble(tr(words))

    def _counts(self, stats: str) -> None:
        """They come as one line: «забросов 3, поймано 1, упущено 0, поклёвок 1, 02:15»."""
        casts, caught, missed, bites, minutes, seconds = map(int, re.findall(r"\d+", stats))
        self.caught.setStringValue_(str(caught))
        self.casts.setStringValue_(tr(f"забросов: {casts}"))
        time = minutes * 60 + seconds
        # the first minutes would promise anything from nothing to hundreds
        per_hour = str(round(caught * 3600 / time)) if time >= 300 else "—"
        facts = (per_hour, str(bites), str(missed), f"{minutes:02d}:{seconds:02d}")
        for label, value in zip(self.facts, facts, strict=True):
            label.setStringValue_(value)
