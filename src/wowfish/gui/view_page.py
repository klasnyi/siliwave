"""The View page: language, appearance, and a word about the app itself."""

from __future__ import annotations

from collections.abc import Callable
from typing import Any

from AppKit import (
    NSAppearance,
    NSAppearanceNameAqua,
    NSAppearanceNameDarkAqua,
    NSApplication,
    NSFloatingWindowLevel,
    NSNormalWindowLevel,
    NSWorkspace,
)
from Foundation import NSURL

from wowfish import paths
from wowfish.brand import NAME, VERSION
from wowfish.gui import native as ui
from wowfish.gui import prefs
from wowfish.gui.i18n import set_language, tr

_APPEARANCE = {"light": NSAppearanceNameAqua, "dark": NSAppearanceNameDarkAqua}


def apply(p: prefs.Prefs, window: Any = None) -> None:
    """Call before the first window is made, and with the window after it and on every change."""
    set_language(p.language)
    name = _APPEARANCE.get(p.appearance)  # None: follow the system
    NSApplication.sharedApplication().setAppearance_(
        NSAppearance.appearanceNamed_(name) if name else None
    )
    if window is not None:
        window.setLevel_(NSFloatingWindowLevel if p.on_top else NSNormalWindowLevel)


def _show_log() -> None:
    url = NSURL.fileURLWithPath_(str(paths.log_file()))
    NSWorkspace.sharedWorkspace().activateFileViewerSelectingURLs_([url])


def view_page(window: Any, language_changed: Callable[[], None]) -> Any:
    """`language_changed` has to build the menu and the pages again: they hold ready words."""

    def change(**what: Any) -> None:
        apply(prefs.change(**what), window)

    def set_words(i: int) -> None:
        change(language=prefs.LANGUAGES[i])
        language_changed()

    now = prefs.load()
    language = ui.popup(
        [tr("Как в системе"), "Русский", "English"],  # a language is named in itself
        prefs.LANGUAGES.index(now.language), set_words, tr("Язык"),
    )  # fmt: skip
    appearance = ui.popup(
        [tr("Как в системе"), tr("Светлое"), tr("Тёмное")],
        prefs.APPEARANCES.index(now.appearance),
        lambda i: change(appearance=prefs.APPEARANCES[i]), tr("Оформление"),
    )  # fmt: skip
    on_top = ui.switch(now.on_top, lambda on: change(on_top=on), tr("Поверх других окон"))
    return ui.page(
        [
            ui.heading(tr("Вид"), tr("Меняется сразу и на саму ловлю не влияет.")),
            ui.box(
                [
                    ui.setting(tr("Язык"), "", language),
                    ui.setting(tr("Оформление"), "", appearance),
                    ui.setting(
                        tr("Поверх других окон"), tr("Удобно следить за ловлей, пока открыта игра."),
                        on_top,
                    ),
                ]
            ),
            ui.section(tr("О программе")),
            ui.box(
                [
                    ui.setting(
                        f"{NAME} {VERSION}",
                        tr("Бот для рыбалки в World of Warcraft. Основан на WoW Fishing Forever, MIT."),
                    ),
                    ui.setting(
                        tr("Файл журнала"), tr("Пригодится, если что-то пошло не так."),
                        ui.button(tr("Показать"), _show_log),
                    ),
                ]
            ),
        ]
    )  # fmt: skip
