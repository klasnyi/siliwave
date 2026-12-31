"""`wowfish gui`: the setup and fishing window."""

from __future__ import annotations

import typer

from wowfish.commands._common import fail


def gui() -> None:
    """Открыть окно wowfish: настройка, проверка поклёвки и сам бот."""
    try:
        import AppKit  # noqa: F401
    except ImportError:
        fail("окно работает только на macOS; используйте `wowfish run`")
    from wowfish.gui.app import run

    try:
        run()
    except Exception as e:  # e.g. no display
        fail(f"не удалось открыть окно: {e}")


def register(app: typer.Typer) -> None:
    app.command("gui")(gui)
