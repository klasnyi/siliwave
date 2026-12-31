"""The window: the list of pages on the left, the open one on the right, all over one Presenter."""

from __future__ import annotations

import os
import re
from pathlib import Path
from typing import Any

from AppKit import (
    NSAlert,
    NSAlertFirstButtonReturn,
    NSApplication,
    NSApplicationActivationPolicyRegular,
    NSImage,
)
from Foundation import NSObject, NSRunLoop, NSRunLoopCommonModes, NSTimer
from loguru import logger

from wowfish import assets, paths
from wowfish.brand import NAME, VERSION
from wowfish.config import ConfigError
from wowfish.gui import hotkeys, notify, prefs
from wowfish.gui import native as ui
from wowfish.gui.fish_page import FishPage
from wowfish.gui.i18n import tr
from wowfish.gui.permissions import missing
from wowfish.gui.presenter import Presenter, View
from wowfish.gui.setup_page import KeysPage, ReadyPage, RulesPage
from wowfish.gui.view_page import apply, view_page
from wowfish.vision.region import Region

POLL_S = 0.05
LOG_KEPT = 1000  # lines put back into the log when the pages are built again
FISH, READY, KEYS, RULES, VIEW = 1, 3, 4, 5, 7  # lines of the sidebar


class App:
    def __init__(self, presenter: Presenter | None = None) -> None:
        self.p = presenter or Presenter()
        if zone := prefs.load().zone:
            self.p.set_zone(Region(*zone))
        self.p.gears = self.kept_gears = prefs.load().gears
        self.running = False
        self.error = ""  # what went wrong last in this run
        self.monitors: list[Any] = []  # of the keys that work from inside the game
        self.log: list[str] = []  # as the presenter wrote them, before translation
        apply(prefs.load())
        self.window, self.shell = ui.make_window(NAME, (1040, 760))
        apply(prefs.load(), self.window)
        self.build(READY if missing(self.p) else FISH)

    def build(self, selected: int) -> None:
        """Make the menu and the pages, again after a change of language: they hold ready words."""
        self._menu()
        view = self._poll()
        self.fish = FishPage(
            self.p, self.window, view, self.log, lambda: self.shell.select(READY)
        )
        self.ready = ReadyPage(self.p, self.came_back)
        self.rules: Any = None
        self.shell.show_items(
            [
                ui.Item(tr("Рыбалка")),
                ui.Item(tr("Ловля"), "play.circle", lambda: self.fish.view),
                ui.Item(tr("Настройка")),
                ui.Item(tr("Подготовка"), "checklist", lambda: self.ready.view),
                ui.Item(tr("Клавиши"), "keyboard", self._keys),
                ui.Item(tr("Параметры"), "slider.horizontal.3", self._rules),
                ui.Item(tr("Программа")),
                ui.Item(
                    tr("Вид"), "paintbrush", lambda: view_page(self.window, lambda: self.build(VIEW))
                ),
            ],
            selected,
        )

    def _keys(self) -> Any:
        self.keys = KeysPage(self.p)  # kept: its buttons call it
        return self.keys.view

    def _rules(self) -> Any:
        self.rules = RulesPage(self.p)
        return self.rules.view

    def _menu(self) -> None:
        def page(i: int) -> Any:
            return lambda: self.shell.select(i)

        def main() -> None:
            self.shell.select(FISH)
            self.fish.main()

        ui.make_menu(
            [
                (
                    NAME,
                    (
                        (tr(f"О программе {NAME}"), "", self.about),
                        None,
                        (tr(f"Скрыть {NAME}"), "h", "hide:"),
                        (tr("Показать все"), "", "unhideAllApplications:"),
                        None,
                        (tr(f"Завершить {NAME}"), "q", "terminate:"),
                    ),
                ),
                (
                    tr("Рыбалка"),
                    ((tr("Старт или пауза"), "r", main), (tr("Стоп"), ".", self.p.stop)),
                ),
                (
                    tr("Правка"),
                    (
                        (tr("Вырезать"), "x", "cut:"),
                        (tr("Скопировать"), "c", "copy:"),
                        (tr("Вставить"), "v", "paste:"),
                        (tr("Выбрать все"), "a", "selectAll:"),
                    ),
                ),
                (
                    tr("Страницы"),
                    (
                        (tr("Ловля"), "1", page(FISH)),
                        (tr("Подготовка"), "2", page(READY)),
                        (tr("Клавиши"), "3", page(KEYS)),
                        (tr("Параметры"), "4", page(RULES)),
                        (tr("Вид"), "5", page(VIEW)),
                    ),
                ),
                (
                    tr("Окно"),
                    (
                        (tr("Свернуть"), "m", "performMiniaturize:"),
                        (tr("Закрыть окно"), "w", "performClose:"),
                    ),
                ),
            ]
        )

    def about(self) -> None:
        words = tr("Бот для рыбалки в World of Warcraft. Основан на WoW Fishing Forever, MIT.")
        NSApplication.sharedApplication().orderFrontStandardAboutPanelWithOptions_(
            {
                "ApplicationName": NAME,
                "ApplicationVersion": VERSION,
                "Version": "",
                "Credits": ui.styled(words, 11),
            }
        )

    def _poll(self) -> View:
        view = self.p.poll()
        self.log = (self.log + view.new_lines)[-LOG_KEPT:]
        if self.p.gears != self.kept_gears:
            self.kept_gears = self.p.gears
            try:
                prefs.change(gears=self.p.gears)
            except OSError as e:  # a full disk: the bot goes on, and so does the window
                logger.warning(f"the size of the gear is not saved: {e}")
        if view.running and view.state != "STOPPED" and not self.running:
            self.running = True
            self._began()
        for line in view.new_lines:
            words = line.split("  ", 1)[1]
            if words.startswith("Ошибка: "):
                self.error = words
            elif view.state == "STOPPED" and words == view.did:
                # its last words, not the end of its thread: they may come before it or after
                self._ended(view)
                self.running, self.error = False, ""
        return view

    def _began(self) -> None:
        notify.ask()
        if not self.monitors:  # by now the permission they need is there
            self.monitors = hotkeys.listen(
                {hotkeys.P: self._pause_or_resume, hotkeys.S: self.p.stop}, self._listens_to
            )

    def _listens_to(self, front: int) -> bool:
        """Only the game and this window: elsewhere the same keys mean something else."""
        return front in (os.getpid(), self.p.game_pid)

    def _pause_or_resume(self) -> None:
        if self.p.paused:
            self.p.resume()
        else:
            self.p.pause()  # nothing happens when the bot does not run

    def _ended(self, view: View) -> None:
        """Say so, unless it was the user who stopped it."""
        if view.did == "Остановлено (вами)":
            return
        _casts, caught, *_, minutes, seconds = re.findall(r"\d+", view.stats)
        result = tr(f"Поймано {caught} за {minutes}:{seconds}")
        if self.error:
            notify.show(tr("Ловля остановилась"), tr(self.error) + "\n" + result)
        else:
            notify.show(tr("Ловля закончена"), result)

    def tick(self) -> None:
        self.fish.render(self._poll())

    def came_back(self) -> None:
        """The user may have just given a permission in System Settings."""
        if not self.p.running:
            self.fish.check()
            self.ready.check()
            self._refresh_devices()

    def _refresh_devices(self) -> None:
        """BlackHole installed meanwhile has to turn up in the list."""
        if self.rules is None or self.p.audio_follows_window:
            return
        if self.rules.device_names != [d.name for d in self.p.audio_devices()]:
            self.shell.pages.pop(RULES, None)
            if self.shell.sidebar.table.selectedRow() == RULES:
                self.shell.open_page(RULES)


class Delegate(NSObject):
    def applicationShouldTerminateAfterLastWindowClosed_(self, _app: Any) -> bool:
        return True

    def applicationDidBecomeActive_(self, _note: Any) -> None:
        self.app.came_back()

    def applicationWillTerminate_(self, _note: Any) -> None:
        self.app.p.shutdown()


def _presenter() -> Presenter:
    """With settings that cannot be read the app has nowhere to complain but a window of its own."""
    try:
        return Presenter()
    except ConfigError as e:
        apply(prefs.load())
        path = paths.config_file()
        kept = path.with_name("config-damaged.toml")
        alert = NSAlert.alloc().init()
        alert.setMessageText_(tr("Файл настроек повреждён"))
        alert.setInformativeText_(
            tr(str(e)) + "\n\n" + tr(f"Можно начать с обычных настроек. Прежние останутся в {kept.name}.")
        )
        alert.addButtonWithTitle_(tr("Начать заново"))
        alert.addButtonWithTitle_(tr("Закрыть"))
        NSApplication.sharedApplication().activate()
        if alert.runModal() != NSAlertFirstButtonReturn:
            raise SystemExit(1) from e
        path.replace(kept)
        return Presenter()


def run() -> None:
    ns = NSApplication.sharedApplication()
    ns.setActivationPolicy_(NSApplicationActivationPolicyRegular)
    # the app bundle has its icon already; started from Terminal it would be Python's
    icon = Path(assets.__file__).with_name(f"{NAME}.icns")
    ns.setApplicationIconImage_(NSImage.alloc().initWithContentsOfFile_(str(icon)))
    app, delegate = App(_presenter()), Delegate.alloc().init()
    delegate.app = app
    ns.setDelegate_(delegate)

    def tick(_timer: Any) -> None:
        try:
            app.tick()
        except Exception:  # one bad frame must not stop the window
            logger.exception("window update failed")

    timer = NSTimer.timerWithTimeInterval_repeats_block_(POLL_S, True, tick)
    # common modes: the picture goes on while a menu is open or the window is being resized
    NSRunLoop.mainRunLoop().addTimer_forMode_(timer, NSRunLoopCommonModes)
    app.window.makeKeyAndOrderFront_(None)
    ns.activate()
    ns.run()
