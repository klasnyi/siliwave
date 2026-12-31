"""The window's language, its own settings, and the native pieces it is made of."""

from __future__ import annotations

import ast
import re
import sys
from dataclasses import replace
from pathlib import Path

import pytest

from wowfish.config import Keypress
from wowfish.gui import i18n, prefs
from wowfish.gui.english import ENGLISH
from wowfish.gui.presenter import Presenter

SRC = Path(__file__).parent.parent / "src" / "wowfish"
# not shown in the window: console commands, and the table itself
SKIPPED = {"cli.py", "doctor.py", "commands", "english.py", "i18n.py"}
RUSSIAN = re.compile("[А-Яа-яЁё]")


@pytest.fixture
def english():
    i18n.set_language("en")
    yield
    i18n.set_language("ru")


def russian_lines() -> list[tuple[str, str]]:
    """Every Russian line of the window with its place; what an f-string puts in becomes 7."""
    found = []
    for path in sorted(SRC.rglob("*.py")):
        if SKIPPED & set(path.relative_to(SRC).parts):
            continue
        tree = ast.parse(path.read_text(encoding="utf-8"))
        inside = set()  # docstrings and the pieces of f-strings
        for node in ast.walk(tree):
            if isinstance(node, ast.Expr):
                inside.add(id(node.value))
            elif isinstance(node, ast.JoinedStr):
                inside.update(id(v) for v in node.values)
                parts = [v.value if isinstance(v, ast.Constant) else "7" for v in node.values]
                found.append((f"{path.name}:{node.lineno}", "".join(parts)))
        found += [
            (f"{path.name}:{n.lineno}", n.value)
            for n in ast.walk(tree)
            if isinstance(n, ast.Constant) and isinstance(n.value, str) and id(n) not in inside
        ]
    return [(where, line) for where, line in found if RUSSIAN.search(line)]


def test_every_line_of_the_window_has_an_english_one(english):
    lines = russian_lines()
    assert len(lines) > 150  # the search itself works
    # what check() in config.py gets as a rule is shown after the setting's name
    missing = [
        f"{where}  {line}"
        for where, line in lines
        if line != "Русский"  # a language is named in itself
        and RUSSIAN.search(i18n.tr(line))
        and RUSSIAN.search(i18n.tr(f"game.key {line}"))
    ]
    assert not missing, "add to english.py:\n" + "\n".join(missing)


def test_both_sides_of_a_translation_name_the_same_fields():
    for ru, en in ENGLISH.items():
        assert set(re.findall(r"\{(\w+)\}", ru)) == set(re.findall(r"\{(\w+)\}", en)), ru
        assert not RUSSIAN.search(en), en


def test_a_finished_line_is_translated_with_what_is_inside_it(english):
    assert i18n.tr("12:00:01  Остановлено (вышло время ловли)") == "12:00:01  Stopped (session limit)"
    assert (
        i18n.tr("Нет всплеска за 30 с: лучшее совпадение 0.41 (big); забрасываю заново")
        == "No splash within 30 s: best match 0.41 (big); recasting"
    )
    assert (
        i18n.tr("Слышу всплеск (0.81), нажата f. Жду, пока поплавок исчезнет: дальше сработает Auto Loot.")
        == "Heard the splash (0.81), pressed f. Waiting for the bobber to go away so Auto Loot can finish."
    )
    assert i18n.tr("чего нет в таблице") == "чего нет в таблице"
    i18n.set_language("ru")
    assert i18n.tr("Старт") == "Старт"


def test_the_look_is_remembered_and_a_damaged_file_is_not_fatal(tmp_path, monkeypatch):
    monkeypatch.setenv("WOWFISH_HOME", str(tmp_path))
    assert prefs.load() == prefs.Prefs()
    prefs.save(prefs.Prefs("en", "dark", True, ("loot",)))
    assert prefs.load() == prefs.Prefs("en", "dark", True, ("loot",))
    for bad in ("{", "[]", '{"language": "de", "appearance": ["dark"], "done": 5, "zone": [0.5, 0, 0.4, 1]}'):
        prefs.file().write_text(bad, encoding="utf-8")
        assert prefs.load() == prefs.Prefs()


@pytest.fixture
def app(tmp_path, monkeypatch):
    """The real window over the real presenter, never put on the screen."""
    if sys.platform != "darwin":
        pytest.skip("AppKit")
    monkeypatch.setenv("WOWFISH_HOME", str(tmp_path))
    prefs.save(prefs.Prefs("ru", "system"))
    from wowfish.gui import app, fish_page
    from wowfish.gui.app import App

    monkeypatch.setattr(fish_page, "missing", lambda _p: [])
    monkeypatch.setattr(app, "missing", lambda _p: [])

    a = App(Presenter(build_engine=lambda *a, **k: None))
    yield a
    a.window.close()
    i18n.set_language("ru")


def find(view, kind):
    return [view] * isinstance(view, kind) + [x for s in view.subviews() for x in find(s, kind)]


def words(view):
    from AppKit import NSButton, NSTextField

    return [v.stringValue() for v in find(view, NSTextField)] + [
        v.title() for v in find(view, NSButton)
    ]


def test_choosing_a_language_saves_it_and_builds_every_page_again(app):
    from wowfish.gui import native
    from wowfish.gui.app import VIEW

    app.log = ["12:00:01  Запущено"]
    app.shell.open_page(VIEW)
    popup = find(app.shell.content.view(), native.Popup)[0]
    popup.selectItemAtIndex_(2)
    popup.fire_(None)
    assert prefs.load().language == "en"
    assert app.fish.log.words.string() == "12:00:01  Started\n"
    pages = [i for i, item in enumerate(app.shell.sidebar.items) if item.build]
    assert len(pages) == 5
    for i in pages:
        app.shell.open_page(i)
        shown = words(app.shell.content.view())
        assert len(shown) > 5
        assert [w for w in shown if RUSSIAN.search(w)] == []


def test_settings_are_saved_as_typed_and_nonsense_is_not(app):
    from wowfish.gui.setup_page import KeysPage, RulesPage

    keys, rules = KeysPage(app.p), RulesPage(app.p)
    keys.cast.setStringValue_("5")
    keys.cast.controlTextDidChange_(None)
    assert app.p.cfg.game.cast_key == "5" and keys.keys_problem.view.isHidden()
    keys.cast.setStringValue_("ctrl")
    keys.cast.controlTextDidChange_(None)
    assert app.p.cfg.game.cast_key == "5" and not keys.keys_problem.view.isHidden()

    keys.timed.append(keys._fields("6", "10", "11"))
    keys._lay_out()
    keys.save_timed()
    assert app.p.cfg.game.keypress == (Keypress("6", 10.0, 11.0),)
    keys.remove(keys.timed[0])
    assert app.p.cfg.game.keypress == ()

    rules.minutes.setStringValue_("45")
    rules.minutes.controlTextDidChange_(None)
    assert app.p.cfg.game.session_minutes == 45
    rules.minutes.setStringValue_("-")
    rules.minutes.controlTextDidChange_(None)
    assert app.p.cfg.game.session_minutes == 45 and not rules.limit_problem.view.isHidden()
    rules.bite.setDoubleValue_(0.7)
    rules.bite.fire_(None)
    assert app.p.cfg.audio.bite_threshold == 0.7


def test_the_main_button_follows_the_bot(app):
    calls = []
    app.p.pause, app.p.resume = lambda: calls.append("pause"), lambda: calls.append("resume")
    app.p.stats = "забросов 12, поймано 7, упущено 5, поклёвок 8, 03:21"
    view = app.p.poll()
    for running, paused, title in (
        (True, False, "Пауза"), (True, True, "Продолжить"), (False, False, "Старт"),
    ):  # fmt: skip
        app.fish.render(replace(view, running=running, paused=paused))
        assert app.fish.start.title() == title
        assert app.fish.stop.isHidden() != running
        if running:
            app.fish.start.fire_(None)
    assert calls == ["pause", "resume"]
    assert app.fish.caught.stringValue() == "7"
    assert [f.stringValue() for f in app.fish.facts] == ["—", "8", "5", "03:21"]
    app.fish._counts("забросов 60, поймано 45, упущено 5, поклёвок 50, 30:00")
    assert app.fish.facts[0].stringValue() == "90"  # in an hour


def test_start_leads_to_the_missing_permission_and_a_failure_is_seen(app, monkeypatch):
    from wowfish.gui import fish_page
    from wowfish.gui.app import FISH, READY

    monkeypatch.setattr(fish_page, "missing", lambda _p: ["Микрофон"])
    app.shell.select(FISH)
    app.fish.start.fire_(None)
    assert app.shell.sidebar.table.selectedRow() == READY
    assert app.fish.trouble.stringValue() == "Не хватает: Микрофон"
    monkeypatch.setattr(fish_page, "missing", lambda _p: [])
    app.came_back()
    assert app.fish.trouble_card.isHidden()
    app.p._failures.put("Не удалось запустить: окно закрыто")
    app.tick()
    assert app.fish.trouble.stringValue() == "Не удалось запустить: окно закрыто"


def test_ticked_steps_are_remembered(app):
    app.ready.tick("loot", True)
    app.ready.tick("gear", True)
    app.ready.tick("loot", False)
    assert prefs.load().done == ("gear",)
    assert app.ready.count.stringValue() == "Готово 1 из 5"


def test_nothing_is_squeezed_out_of_the_fish_page(app):
    from Foundation import NSMakeSize

    app.fish._trouble("Не хватает: Микрофон", True)
    for width, height in ((900, 700), (1040, 760), (1700, 1000)):
        app.window.setContentSize_(NSMakeSize(width, height))
        app.window.contentView().layoutSubtreeIfNeeded()
        assert app.fish.picture.frame().size.height > 200, (width, height)
        assert app.fish.log.view.frame().size.height >= 130, (width, height)
        assert app.window.contentView().frame().size.height == height


def test_the_search_zone_is_kept_for_the_next_time(app):
    from types import SimpleNamespace

    from Foundation import NSMakePoint

    from wowfish.gui.app import App
    from wowfish.vision.region import FULL, Region

    app.window.contentView().layoutSubtreeIfNeeded()
    picture = app.fish.picture

    def at(fx, fy):
        x, y, w, h = picture.fit()
        p = picture.convertPoint_toView_(NSMakePoint(x + fx * w, y + fy * h), None)
        return SimpleNamespace(locationInWindow=lambda: p)

    assert app.p.zone == FULL and app.fish.whole.isHidden()
    picture.mouseDown_(at(0, 0))  # before the first start, over the empty picture
    picture.mouseDragged_(at(0.25, 0.4))
    assert prefs.load().zone == ()  # not on every move
    picture.mouseUp_(None)
    zone = app.p.zone
    assert zone.left == pytest.approx(0.25, abs=0.01) and zone.top == pytest.approx(0.4, abs=0.01)
    again = App(Presenter(build_engine=lambda *a, **k: None))
    assert again.p.zone == Region(*prefs.load().zone) == zone
    assert not again.fish.whole.isHidden()
    again.fish.whole.fire_(None)
    assert again.p.zone == FULL and prefs.load().zone == () and again.fish.whole.isHidden()
    again.window.close()


def test_the_window_can_stay_above_the_others(app):
    from AppKit import NSFloatingWindowLevel, NSNormalWindowLevel

    from wowfish.gui import native
    from wowfish.gui.app import VIEW

    app.shell.select(VIEW)
    switch = find(app.shell.content.view(), native.Switch)[0]
    for on, level in ((1, NSFloatingWindowLevel), (0, NSNormalWindowLevel)):
        switch.setState_(on)
        switch.fire_(None)
        assert app.window.level() == level and prefs.load().on_top == bool(on)


def test_quitting_stops_the_bot(app):
    from wowfish.gui.app import Delegate

    stopped = []
    app.p.shutdown = lambda: stopped.append(True)
    delegate = Delegate.alloc().init()
    delegate.app = app
    delegate.applicationWillTerminate_(None)
    assert stopped == [True]


def test_the_picker_gives_the_window_that_was_chosen(app, monkeypatch):
    from wowfish.capture import WindowRef
    from wowfish.capture.choices import WindowChoice
    from wowfish.gui import window_picker

    monkeypatch.setattr(window_picker, "window_snapshot", lambda *_a: None)
    windows = [WindowRef(name, 1, 0, 0, 800, 600, handle=i) for i, name in enumerate("abc")]
    picked = []
    picker = window_picker.Picker.alloc().init().setup(
        app.window, picked.append, lambda: [WindowChoice(w, "", False) for w in windows]
    )
    picker.radios[1].fire_(None)
    assert [r.state() for r in picker.radios] == [0, 1, 0]
    picker.use()
    picker.use()  # a second click while the sheet goes away
    assert picked == [windows[1]]


def test_the_chosen_sound_device_is_saved(app, monkeypatch):
    from types import SimpleNamespace

    from wowfish.gui import native
    from wowfish.gui.setup_page import RulesPage

    app.p.audio_follows_window = False  # macOS before 14.2
    devices = [SimpleNamespace(id=f"id{i}", name=f"Device {i}", is_default=False) for i in range(3)]
    monkeypatch.setattr(app.p, "audio_devices", lambda: devices)
    popup = find(RulesPage(app.p).view, native.Popup)[0]
    assert popup.titleOfSelectedItem() == "Не выбрано"
    popup.selectItemAtIndex_(2)  # the first line only says that nothing is chosen
    popup.fire_(None)
    assert app.p.cfg.audio.device == "id1"


def test_settings_are_replaced_whole(app, monkeypatch):
    from wowfish import config

    app.p.save_keys("5", "6")
    monkeypatch.setattr(config.os, "replace", lambda *_a: (_ for _ in ()).throw(OSError("full")))
    with pytest.raises(OSError):
        app.p.save_keys("7", "8")
    app.p.reload()
    assert app.p.cfg.game.cast_key == "5"


def test_damaged_settings_are_named_and_kept(tmp_path, monkeypatch):
    if sys.platform != "darwin":
        pytest.skip("AppKit")
    from wowfish import paths
    from wowfish.gui import app

    monkeypatch.setenv("WOWFISH_HOME", str(tmp_path))
    said = []

    class Alert:
        alloc = init = classmethod(lambda cls: cls())
        setMessageText_ = setInformativeText_ = lambda _s, words: said.append(words)
        addButtonWithTitle_ = lambda *_a: None  # noqa: E731
        runModal = lambda _s: answer  # noqa: E731

    monkeypatch.setattr(app, "NSAlert", Alert)
    paths.config_file().write_text("[run]\nkey_hold_ms = 5\n")
    answer = 0
    with pytest.raises(SystemExit):
        app._presenter()
    assert paths.config_file().exists() and "key_hold_ms" in said[1]
    answer = app.NSAlertFirstButtonReturn
    assert app._presenter().cfg.run.key_hold_ms == 60
    assert "= 5" in paths.config_file().with_name("config-damaged.toml").read_text()
    i18n.set_language("ru")


def test_the_reason_of_a_sudden_stop_stays_on_the_page(app):
    app.fish.render(replace(app.p.poll(), new_lines=["12:00:00  Ошибка: окно закрыто",
                                                     "12:00:00  Остановлено (ошибка)"]))  # fmt: skip
    assert app.fish.trouble.stringValue() == "Ошибка: окно закрыто"


def test_a_removed_lure_is_gone_even_beside_an_unfinished_one(app):
    from wowfish.gui.setup_page import KeysPage

    keys = KeysPage(app.p)
    for fields in (("6", "10", "6"), ("7", "30", "11"), ("", "10", "6")):
        keys.timed.append(keys._fields(*fields))
    keys._lay_out()
    keys.remove(keys.timed[0])
    assert [k.key for k in app.p.cfg.game.keypress] == ["7"]
    assert not keys.timed_problem.view.isHidden()  # the unfinished one is named


def test_a_device_that_is_gone_is_said_so_and_blackhole_is_connected(app, monkeypatch):
    from types import SimpleNamespace

    from wowfish.gui import native, permissions
    from wowfish.gui.setup_page import RulesPage

    app.p.audio_follows_window = False  # macOS before 14.2
    app.p.save_audio_device("Old one")
    hole = SimpleNamespace(id="bh", name="BlackHole 2ch", is_default=True)
    monkeypatch.setattr(app.p, "audio_devices", lambda: [hole])
    popup = find(RulesPage(app.p).view, native.Popup)[0]
    assert popup.titleOfSelectedItem() == "Old one (не подключено)"
    need, done = permissions.needs(app.p)[-1], []
    assert need.button() == "Подключить"
    need.fix(lambda: done.append(True))
    assert app.p.cfg.audio.device == "" and done == [True]
    monkeypatch.setattr(app.p, "audio_devices", list)
    assert need.button() == "Скачать"


def test_a_new_macos_needs_no_blackhole(app):
    from wowfish.gui import permissions, setup_page

    app.p.save_audio_device("BlackHole 2ch")  # left over from 0.1
    app.p.audio_follows_window = True
    assert [n.name for n in permissions.needs(app.p)] == ["Запись экрана", "Универсальный доступ"]
    assert "BlackHole" not in str(setup_page.steps_for(app.p))
    assert not any("BlackHole" in reason for reason in app.p.prerequisites())
    app.p.audio_follows_window = False
    assert len(permissions.needs(app.p)) == 4 and setup_page.steps_for(app.p) is setup_page.STEPS


def test_the_game_is_heard_directly_whatever_device_is_saved():
    if sys.platform != "darwin":
        pytest.skip("Core Audio")
    from types import SimpleNamespace

    import numpy as np

    from wowfish.audio import _coretap, devices

    source = devices.open_game_audio(SimpleNamespace(pid=77, title="game"), "BlackHole 2ch")
    assert isinstance(source, _coretap.ProcessTapSource) and source.pid == 77
    assert source.sample_rate == 22050

    queue = [np.arange(5, dtype=np.float32), np.arange(5, 8, dtype=np.float32)]
    recorder = SimpleNamespace(_queue=queue, record=lambda numframes: queue.pop(0)[:, None])
    source._source = SimpleNamespace(_rec=recorder)
    got = [source.read(4) for _ in range(4)]  # nothing lost or doubled, and silence does not block
    assert np.concatenate(got).tolist() == list(range(8)) and len(got[-1]) == 0


def test_coming_back_after_the_options_page(app):
    app.p.audio_follows_window = True  # nothing to choose, so there is no list of devices to renew
    from wowfish.gui.app import RULES

    app.shell.open_page(RULES)
    assert app.rules is not None
    app.came_back()


def test_a_failure_of_the_sound_is_told_in_plain_words(english):
    from types import SimpleNamespace

    from wowfish.audio import AudioUnavailable
    from wowfish.engine import engine, events
    from wowfish.engine.thread import EngineThread
    from wowfish.gui.presenter import describe

    told = []

    def run():
        raise AudioUnavailable("игра ещё не играла звук; включите в ней звук и попробуйте снова")

    EngineThread(SimpleNamespace(run=run, events=SimpleNamespace(put=told.append)))._run()
    lines = [describe(told[0]), describe(events.Timeout(0.0, "bite", 30.0, engine.UNHEARD))]
    for line in map(i18n.tr, lines):
        assert not RUSSIAN.search(line) and "AudioUnavailable" not in line, line


def test_the_tap_is_removed_even_if_the_recorder_breaks(monkeypatch):
    if sys.platform != "darwin":
        pytest.skip("Core Audio")
    from types import SimpleNamespace

    from wowfish.audio import _coretap

    gone = []
    lib = SimpleNamespace(AudioHardwareDestroyAggregateDevice=lambda i: gone.append(i),
                          AudioHardwareDestroyProcessTap=lambda i: gone.append(i))  # fmt: skip
    monkeypatch.setattr(_coretap, "_core", lambda: (lib, None))
    source = _coretap.ProcessTapSource(77)
    source._device, source._tap = 5, 6

    def broken(*_exc):
        raise RuntimeError("stop")

    source._source = SimpleNamespace(__exit__=broken)
    with pytest.raises(RuntimeError):
        source._close()
    assert gone == [5, 6] and source._tap == source._device == 0


def test_keys_from_inside_the_game():
    if sys.platform != "darwin":
        pytest.skip("AppKit")
    from types import SimpleNamespace

    from wowfish.gui import hotkeys

    done = []
    handle = hotkeys.handler({hotkeys.P: lambda: done.append("P"), hotkeys.S: lambda: done.append("S")},
                             lambda _pid: game_in_front)
    game_in_front = True

    def press(code, flags, repeat=False):
        return handle(SimpleNamespace(
            keyCode=lambda: code, modifierFlags=lambda: flags, isARepeat=lambda: repeat
        ))  # fmt: skip

    caps_lock = 1 << 16
    assert press(hotkeys.P, hotkeys.WANTED) and press(hotkeys.S, hotkeys.WANTED | caps_lock)
    assert press(hotkeys.S, hotkeys.WANTED, repeat=True)  # held down: once is enough
    assert not press(hotkeys.S, 0) and not press(hotkeys.P, hotkeys.ALL) and not press(5, hotkeys.WANTED)
    game_in_front = False  # ⌥⌘P means something else in Finder
    assert not press(hotkeys.P, hotkeys.WANTED)
    assert done == ["P", "S"]


def test_a_stop_that_was_not_asked_for_is_told(app, monkeypatch):
    from wowfish.gui import app as module

    told = []
    monkeypatch.setattr(module.notify, "show", lambda *words: told.append(words))
    began = []
    monkeypatch.setattr(module.notify, "ask", lambda: began.append(True))
    monkeypatch.setattr(module.hotkeys, "listen", lambda actions, _listens_to: [actions])
    base = replace(app.p.poll(), stats="забросов 60, поймано 45, упущено 5, поклёвок 50, 90:00")

    def fish(did, *lines):
        for view in (
            replace(base, running=True),
            replace(base, state="WAIT_BITE"),  # already gone, its last words not read yet
            replace(base, state="STOPPED", did=did, new_lines=[*lines, f"12:00:00  {did}"]),
            replace(base, state="STOPPED", did=did, running=True),  # still closing the sound
            replace(base, state="STOPPED", did=did),
        ):
            app.p.poll = lambda view=view: view
            app.tick()

    app.p.game_pid = 77
    assert app._listens_to(77) and not app._listens_to(78)

    fish("Остановлено (вами)")
    assert told == []
    fish("Остановлено (вышло время ловли)")
    fish("Остановлено (ошибка)", "12:00:00  Ошибка: окно закрыто")
    fish("Остановлено (вышло время ловли)")  # the old error is not told again
    assert told == [
        ("Ловля закончена", "Поймано 45 за 90:00"),
        ("Ловля остановилась", "Ошибка: окно закрыто\nПоймано 45 за 90:00"),
        ("Ловля закончена", "Поймано 45 за 90:00"),
    ]
    assert len(began) == 4  # once for each time
    # it broke before the window has looked at it even once
    last = replace(base, state="STOPPED", did="Остановлено (ошибка)", new_lines=[
        "12:00:00  Ошибка: нет звука", "12:00:00  Остановлено (ошибка)"])  # fmt: skip
    app.p.poll = lambda: last
    app.tick()
    assert told[-1][1].startswith("Ошибка: нет звука")
    calls = []
    app.p.pause, app.p.resume = lambda: calls.append("pause"), lambda: calls.append("resume")
    pause = app.monitors[0][module.hotkeys.P]
    pause()
    app.p.paused = True
    pause()
    assert calls == ["pause", "resume"]


def test_the_stop_key_stops_and_the_game_is_the_picked_window(app, monkeypatch):
    from wowfish.capture import WindowRef
    from wowfish.gui import app as module

    monkeypatch.setattr(module.notify, "ask", lambda: None)
    monkeypatch.setattr(module.hotkeys, "listen", lambda actions, listens_to: [actions, listens_to])
    calls = []
    app.p.stop = lambda: calls.append("stop")
    app.p._build_engine = lambda *_a, **_k: {}["no game"]  # the start itself fails
    app.p.start(WindowRef("World of Warcraft", 77, 0, 0, 2560, 1440))
    app._began()
    actions, listens_to = app.monitors
    actions[module.hotkeys.S]()
    assert calls == ["stop"] and listens_to(77)


def test_the_size_of_the_gear_is_kept_for_the_same_window(app, monkeypatch, tmp_path):
    from types import SimpleNamespace

    from wowfish.capture import WindowRef
    from wowfish.engine import events as ev
    from wowfish.gui.app import App

    asked = []

    def build(_cfg, _window, **args):
        asked.append(args["known_gear"])
        raise RuntimeError("no game")

    window = WindowRef("World of Warcraft", 1, 0, 0, 2560, 1440)
    app.p._build_engine = build
    app.p.start(window)
    app.p._apply(ev.Calibrated(1.0, 43, 0.92))
    app.tick()
    app.p.stats = "забросов 60, поймано 45, упущено 5, поклёвок 50, 90:00"
    app.p._thread = SimpleNamespace(engine=SimpleNamespace(window=replace(window, width=1920)))
    app.p._apply(ev.Calibrated(2.0, 32, 0.9))  # the game was made smaller meanwhile
    app.p._thread = None
    assert app.p.gears == {"2560x1440": (43, 0.92), "1920x1440": (32, 0.9)}

    def full(**_):
        raise OSError("disk full")

    monkeypatch.setattr(prefs, "change", full)
    app.tick()  # goes on
    monkeypatch.undo()
    monkeypatch.setenv("WOWFISH_HOME", str(tmp_path))
    again = App(Presenter(build_engine=build))
    again.p.start(window)
    again.p.start(SimpleNamespace(width=800, height=600))
    assert asked == [None, (43, 0.92), None]
    again.window.close()
    prefs.file().write_text('{"gears": {"a": [43], "b": 5, "c": ["x", 1], "d": [43, 0.9]}}')
    assert prefs.load().gears == {"d": (43, 0.9)}


def test_a_new_start_begins_its_own_count(app):
    from types import SimpleNamespace

    engine = SimpleNamespace(set_skip_keypresses=lambda _s: None, run=lambda: None, preview=None)
    app.p._build_engine = lambda *_a, **_k: engine
    app.p.stats = "забросов 60, поймано 45, упущено 5, поклёвок 50, 90:00"
    app.p.start(None)
    assert app.p.stats.startswith("забросов 0, поймано 0")
    app.p._thread = None


def test_what_macos_calls_on_a_key_press_gives_nothing_back(monkeypatch):
    if sys.platform != "darwin":
        pytest.skip("AppKit")
    from types import SimpleNamespace

    from wowfish.gui import hotkeys

    given = {}
    monkeypatch.setattr(hotkeys, "NSEvent", SimpleNamespace(
        addGlobalMonitorForEventsMatchingMask_handler_=lambda _m, f: given.update(other=f),
        addLocalMonitorForEventsMatchingMask_handler_=lambda _m, f: given.update(own=f),
    ))  # fmt: skip
    hotkeys.listen({hotkeys.S: lambda: None}, lambda _pid: True)
    letter = SimpleNamespace(keyCode=lambda: 5, modifierFlags=lambda: 0, isARepeat=lambda: False)
    ours = SimpleNamespace(
        keyCode=lambda: hotkeys.S, modifierFlags=lambda: hotkeys.WANTED, isARepeat=lambda: False
    )
    assert given["other"](letter) is None and given["other"](ours) is None
    assert given["own"](letter) is letter and given["own"](ours) is None
