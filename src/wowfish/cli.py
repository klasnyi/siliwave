"""Command-line entry point. Subcommands are registered by other modules."""

from __future__ import annotations

from pathlib import Path

import typer

from wowfish import __version__
from wowfish.commands._common import fail

_STDERR_FORMAT = "<green>{time:HH:mm:ss}</green>  <level>{level: <7}</level> {message}"
_FILE_FORMAT = "{time:YYYY-MM-DD HH:mm:ss.SSS} | {level: <7} | {name}:{line} | {message}"

app = typer.Typer(
    name="wowfish",
    help="Рыболовный бот для World of Warcraft: Forever.",
    no_args_is_help=True,
    add_completion=False,
)


def _version_callback(value: bool) -> None:
    if value:
        typer.echo(f"wowfish {__version__}")
        raise typer.Exit()


def _setup_logging(verbose: bool = False) -> Path:
    import sys

    from loguru import logger

    from wowfish import paths

    logger.remove()
    if sys.stderr is not None:  # None in the console-less wowfish-gui.exe on Windows
        logger.add(sys.stderr, level="DEBUG" if verbose else "INFO", format=_STDERR_FORMAT)
    log_path = paths.log_file()
    logger.add(log_path, level="DEBUG", format=_FILE_FORMAT, rotation="5 MB", retention=3)
    return log_path


@app.callback()
def _root(
    version: bool = typer.Option(
        False,
        "--version",
        callback=_version_callback,
        is_eager=True,
        help="Показать версию и выйти.",
    ),
    verbose: bool = typer.Option(False, "--verbose", "-v", help="Включить отладочные логи."),
) -> None:
    _setup_logging(verbose=verbose)
    _add_missing_settings()


def _add_missing_settings() -> None:
    """Give a config from an older release the settings added since. Best effort: a failure
    here must not stop wowfish from starting on the config as it is."""
    from loguru import logger

    from wowfish import paths
    from wowfish.config import add_missing_settings

    path = paths.config_file()
    try:
        added = add_missing_settings(path)
    except Exception as e:
        logger.warning(f"не удалось добавить новые настройки в {path}: {e}")
        return
    if added:
        logger.info(f"добавлены новые настройки в {path}: {', '.join(added)}")


def main() -> None:
    app()


@app.command()
def config(
    path_only: bool = typer.Option(False, "--path", help="Напечатать только путь к файлу настроек."),
) -> None:
    """Показать расположение файла настроек и его итоговое содержимое."""
    from wowfish import paths
    from wowfish.config import ConfigError, ensure_config_file, load_config, to_toml

    cfg_path = paths.config_file()
    if path_only:
        typer.echo(str(cfg_path))
        return
    if ensure_config_file(cfg_path):
        typer.echo(f"создан {cfg_path} со значениями по умолчанию")
    try:
        cfg, warnings = load_config(cfg_path)
    except ConfigError as e:
        fail(str(e))
    for w in warnings:
        typer.echo(f"предупреждение: {w}", err=True)
    typer.echo(f"# {cfg_path}")
    typer.echo(to_toml(cfg), nl=False)


@app.command()
def doctor() -> None:
    """Проверить машину: экран, OpenCV, звук, настройки. Код 1 только при серьёзных ошибках."""
    from wowfish import doctor as doc

    results = doc.run_probes(doc.default_probes())
    typer.echo(doc.render(results))
    raise typer.Exit(code=doc.exit_code(results))


from wowfish.commands import register_all  # noqa: E402

register_all(app)
