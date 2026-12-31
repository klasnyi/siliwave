"""The three pages of settings: what to do in the game, the keys, and how to fish. There is no
Save button: what is typed is saved as soon as it makes sense, and what does not is named in red."""

from __future__ import annotations

from collections.abc import Callable
from contextlib import suppress
from typing import Any

from AppKit import NSColor, NSPasteboard, NSPasteboardTypeString, NSWorkspace
from Foundation import NSURL

from wowfish.config import ConfigError, keypress_problems
from wowfish.gui import native as ui
from wowfish.gui import prefs
from wowfish.gui.i18n import tr
from wowfish.gui.lures import LURES, macro
from wowfish.gui.permissions import needs
from wowfish.gui.presenter import Presenter

GEAR_COMMAND = "/console SoftTargetIconGameObject 1"
AUDIO_MIDI = "/System/Applications/Utilities/Audio MIDI Setup.app"
# (name in the preferences, title, note)
STEPS = (
    (
        "output",
        "Создайте общий выход звука",
        "В «Настройке Audio-MIDI»: «+» → «Создать многовыходное устройство», отметьте "
        "свои динамики и BlackHole 2ch. Так звук слышите и вы, и бот.",
    ),
    (
        "sound",
        "Направьте в него звук игры",
        "В игре: Options → Audio → Output Device → это устройство. Music и Ambience убавьте до нуля.",
    ),
    ("fishing", "Поставьте Fishing на панель действий", "Её клавишу укажите на странице «Клавиши»."),
    (
        "interact",
        "Назначьте клавишу Interact With Target",
        "В игре: Options → Keybindings → Targeting. Её тоже укажите в «Клавишах».",
    ),
    ("loot", "Включите Auto Loot", "В игре: Options → Controls."),
    ("gear", "Включите значок над поплавком", f"Один раз введите в чат игры: {GEAR_COMMAND}"),
)
NO_ROUTING = (
    "music",
    "Убавьте музыку в игре",
    "В игре: Options → Audio. Music и Ambience убавьте до нуля, Output Device оставьте по умолчанию.",
)
SAVED = "Изменения сохраняются сразу и действуют со следующего старта."


def steps_for(p: Presenter) -> tuple[tuple[str, str, str], ...]:
    """The bot that hears the game by itself needs no shared sound output."""
    return (NO_ROUTING, *STEPS[2:]) if p.audio_follows_window else STEPS


def copy(s: str) -> None:
    board = NSPasteboard.generalPasteboard()
    board.clearContents()
    board.setString_forType_(s, NSPasteboardTypeString)


def _copy_button(s: str) -> Any:
    b = ui.button(tr("Копировать"), lambda: (copy(s), b.setTitle_(tr("Скопировано"))))
    return b


class Problem:
    """A red line under a card, there only while something typed cannot be saved."""

    def __init__(self) -> None:
        self.view = ui.text("", 12, NSColor.systemRedColor())
        self.view.setHidden_(True)

    def watch(self, save: Callable[[], Any]) -> None:
        words = ""
        try:
            save()
        except (ValueError, ConfigError, OSError) as e:
            words = tr(f"Не сохранено: {e}")
        self.view.setStringValue_(words)
        self.view.setHidden_(not words)


# -- before fishing -----------------------------------------------------------------------------


class ReadyPage:
    def __init__(self, presenter: Presenter, changed: Callable[[], None]) -> None:
        """`changed` is called when something here was put right without leaving the app."""
        self.p = presenter
        self.rows = []
        cards = []
        for need in needs(presenter):
            sign = ui.symbol("checkmark.circle.fill", 20, width=26)
            fix = ui.button("", lambda need=need: need.fix(changed))
            words = ui.column([ui.label(tr(need.name), 13, ui.MEDIUM), ui.text(tr(need.why), 12)], 2)
            cards.append(ui.row([sign, words, fix], 12))
            self.rows.append((need, sign, fix))
        done = prefs.load().done
        steps = []
        self.steps = steps_for(presenter)
        for name, title, note in self.steps:
            tick = ui.checkbox("", name in done, lambda on, name=name: self.tick(name, on))
            tick.setAccessibilityLabel_(tr(title))
            parts = [tick, ui.column([ui.label(tr(title), 13, ui.MEDIUM), ui.text(tr(note), 12)], 2)]
            if name == "output":
                parts.append(ui.button(tr("Открыть"), _open_audio_midi))
            if name == "gear":
                parts.append(_copy_button(GEAR_COMMAND))
            steps.append(ui.row(parts, 12))
        self.count = ui.label("", 12, ui.REGULAR, NSColor.secondaryLabelColor())
        self.view = ui.page(
            [
                ui.heading(tr("Подготовка"), tr("Это нужно сделать один раз.")),
                ui.section(tr("Разрешения")),
                ui.box(cards),
                ui.row([ui.section(tr("Звук и игра")), ui.spacer(), self.count]),
                ui.box(steps),
            ]
        )
        self.check()
        self.show_count()

    def check(self) -> None:
        for need, sign, fix in self.rows:
            ok = need.ok()
            name = "checkmark.circle.fill" if ok else "exclamationmark.triangle.fill"
            sign.setImage_(ui.symbol(name, 20).image())
            sign.setContentTintColor_(
                NSColor.systemGreenColor() if ok else NSColor.systemOrangeColor()
            )
            fix.setTitle_(tr(need.button()))
            fix.setHidden_(ok)

    def tick(self, name: str, on: bool) -> None:
        done = [s for s in prefs.load().done if s != name]
        prefs.change(done=(*done, name) if on else tuple(done))
        self.show_count()

    def show_count(self) -> None:
        n = sum(name in prefs.load().done for name, _, _ in self.steps)
        self.count.setStringValue_(tr(f"Готово {n} из {len(self.steps)}"))


def _open_audio_midi() -> None:
    NSWorkspace.sharedWorkspace().openURL_(NSURL.fileURLWithPath_(AUDIO_MIDI))


# -- the keys -----------------------------------------------------------------------------------


class KeysPage:
    def __init__(self, presenter: Presenter) -> None:
        self.p = presenter
        game = presenter.cfg.game
        self.keys_problem, self.timed_problem = Problem(), Problem()

        def key(value: str, name: str) -> Any:
            return ui.field(value, name, 70, lambda _s: self.save_keys())

        self.cast = key(game.cast_key, tr("Заброс"))
        self.interact = key(game.interact_key, tr("Взаимодействие"))
        self.quit = key(game.quit_key, tr("Выход из игры"))
        self.timed = [
            self._fields(k.key, f"{k.every_minutes:g}", f"{k.cast_s:g}") for k in game.keypress
        ]
        self.timed_place = ui.column([])
        self._lay_out()
        macros = [
            ui.setting(
                lure.name, tr(f"+{lure.bonus} к рыбалке на {lure.minutes} мин"),
                _copy_button(macro(lure)),
            )
            for lure in LURES
        ]  # fmt: skip
        self.view = ui.page(
            [
                ui.heading(tr("Клавиши"), tr(SAVED)),
                ui.box(
                    [
                        ui.setting(tr("Заброс"), tr("Клавиша с Fishing."), self.cast),
                        ui.setting(
                            tr("Взаимодействие"), tr("Клавиша Interact With Target."), self.interact
                        ),
                        ui.setting(
                            tr("Выход из игры"),
                            tr(
                                "Необязательно. Клавиша с макросом /quit: бот нажмёт её, когда "
                                "выйдет время ловли."
                            ),
                            self.quit,
                        ),
                    ]
                ),
                self.keys_problem.view,
                ui.section(tr("Приманки и еда")),
                ui.text(
                    tr("Бот нажимает эти клавиши между забросами и ждёт, пока действие закончится."),
                    12,
                ),
                self.timed_place,
                self.timed_problem.view,
                ui.row(
                    [
                        ui.button(tr("Добавить приманку"), lambda: self.add("10", "6"), "plus"),
                        ui.button(tr("Добавить еду"), lambda: self.add("10", "11"), "plus"),
                        ui.spacer(),
                    ]
                ),
                ui.section(tr("Готовые макросы для приманок")),
                ui.text(
                    tr("Вставьте макрос в игре через /macro и поставьте на панель действий."), 12
                ),
                ui.box(macros),
            ]
        )

    def save_keys(self) -> None:
        now = [str(f.stringValue()) for f in (self.cast, self.interact, self.quit)]
        self.keys_problem.watch(lambda: self.p.save_keys(*now))

    # -- keys on a timer ---------------------------------------------------------------------

    def _fields(self, key: str, minutes: str, wait: str) -> tuple[Any, Any, Any]:
        def make(value: str, name: str) -> Any:
            return ui.field(value, name, 56, lambda _s: self.save_timed())

        return make(key, tr("Клавиша")), make(minutes, tr("Каждые, мин")), make(wait, tr("Ждать, с"))

    def _lay_out(self) -> None:
        for old in list(self.timed_place.arrangedSubviews()):
            old.removeFromSuperview()
        self.timed_place.setHidden_(not self.timed)
        if not self.timed:
            return
        rows = [
            ui.row(
                [
                    ui.label(tr("Клавиша")), key, ui.label(tr("каждые")), minutes,
                    ui.label(tr("мин, ждать")), wait, ui.label(tr("с")), ui.spacer(),
                    ui.button(tr("Убрать"), lambda f=(key, minutes, wait): self.remove(f)),
                ],
                8,
            )
            for key, minutes, wait in self.timed
        ]  # fmt: skip
        card = ui.box(rows)
        self.timed_place.addArrangedSubview_(card)
        card.widthAnchor().constraintEqualToAnchor_(self.timed_place.widthAnchor()).setActive_(True)

    def add(self, minutes: str, wait: str) -> None:
        self.timed.append(self._fields("", minutes, wait))
        self._lay_out()
        self.view.window().makeFirstResponder_(self.timed[-1][0])  # the key is still to be typed

    def remove(self, fields: tuple[Any, Any, Any]) -> None:
        self.timed.remove(fields)
        self._lay_out()
        self.save_timed()

    def save_timed(self) -> None:
        rows = [tuple(str(f.stringValue()) for f in fields) for fields in self.timed]
        self.timed_problem.watch(lambda: self._save_timed(rows))

    def _save_timed(self, rows: list[tuple[str, str, str]]) -> None:
        """All of them; or those that are right, and then say what is wrong with the others. So a
        row taken away is gone from the file too, whatever is typed in the rest."""
        try:
            self.p.save_keypresses(rows)
        except ValueError:
            good: list[tuple[str, str, str]] = []
            for row in rows:
                with suppress(ValueError):
                    if not keypress_problems(self.p.parse_keypresses([*good, row])):
                        good.append(row)
            self.p.save_keypresses(good)
            raise


# -- how to fish --------------------------------------------------------------------------------


class RulesPage:
    def __init__(self, presenter: Presenter) -> None:
        self.p = presenter
        cfg = presenter.cfg
        self.limit_problem, self.sound_problem = Problem(), Problem()
        self.minutes = ui.field(
            str(cfg.game.session_minutes), tr("Время ловли, мин"), 70, self.save_limit
        )
        self.bite_value = ui.label(f"{cfg.audio.bite_threshold:.2f}", 13)
        self.bite = ui.slider(
            cfg.audio.bite_threshold, 0.05, 1.0, self.save_bite, tr("Порог поклёвки")
        )
        self.view = ui.page(
            [
                ui.heading(tr("Параметры"), tr(SAVED)),
                ui.section(tr("Ловля")),
                ui.box(
                    [
                        ui.setting(
                            tr("Время ловли, мин"),
                            tr("Потом бот остановится сам. 0 — без ограничения."),
                            self.minutes,
                        ),
                        ui.setting(
                            tr("Ловить, пока я в других окнах"),
                            tr(
                                "На каждую рыбу бот на несколько секунд выводит игру вперёд; всё, "
                                "что вы наберёте в это время, уйдёт в неё. Включите в игре Sound in "
                                "Background и не сворачивайте её окно. Если выключено, бот ждёт, "
                                "пока вы вернётесь в игру."
                            ),
                            ui.switch(
                                cfg.run.background,
                                lambda on: self.limit_problem.watch(lambda: self.p.save_background(on)),
                                tr("Ловить, пока я в других окнах"),
                            ),
                        ),
                    ]
                ),
                self.limit_problem.view,
                ui.section(tr("Звук")),
                ui.box(
                    [
                        self._device_row(),
                        ui.setting(
                            tr("Порог поклёвки"),
                            tr(
                                "Насколько звук должен быть похож на всплеск. Бот пропускает "
                                "поклёвки — уменьшите, дёргает зря — увеличьте."
                            ),
                            ui.row([self.bite, self.bite_value]),
                        ),
                    ]
                ),
                self.sound_problem.view,
            ]
        )  # fmt: skip

    def _device_row(self) -> Any:
        name = tr("Откуда бот слышит игру")
        if self.p.audio_follows_window:
            return ui.setting(name, tr("Из того окна, которое вы выберете."))
        devices = self.p.audio_devices()
        current = self.p.cfg.audio.device
        chosen = next((i for i, d in enumerate(devices) if current and current in (d.id, d.name)), None)
        if chosen is None and not current and (default := self.p.default_device()) in devices:
            chosen = devices.index(default)
        self.device_names = [d.name for d in devices]
        # one that is gone is named so; the devices that are there start from the second line
        gone = tr(f"{current} (не подключено)") if current else tr("Не выбрано")
        first = [] if chosen is not None else [gone]

        def picked(i: int) -> None:
            device = devices[i - len(first)].id if i >= len(first) else current
            self.sound_problem.watch(lambda: self.p.save_audio_device(device))

        control = ui.popup([*first, *(d.name for d in devices)], chosen or 0, picked, name)
        return ui.setting(name, tr("Здесь нужен BlackHole 2ch, а не микрофон."), control)

    def save_limit(self, typed: str) -> None:
        def save() -> None:
            if not typed.strip().isdecimal():
                raise ValueError("время ловли — целое число минут, 0 — без ограничения")
            self.p.save_session_minutes(int(typed))

        self.limit_problem.watch(save)

    def save_bite(self, value: float) -> None:
        self.bite_value.setStringValue_(f"{value:.2f}")
        self.sound_problem.watch(lambda: self.p.save_bite_threshold(f"{value:.2f}"))
