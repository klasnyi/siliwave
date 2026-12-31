# Contributing

    uv sync --group dev
    ./build.sh test

The tests never touch the network, the screen or the sound of the computer. Set `WOWFISH_HOME` to keep the settings and the log in another folder.

    src/wowfish/
      brand.py      the name and the version of the app
      gui/          the window: native.py has the building blocks, english.py the translation
      engine/       the fishing loop: states, events, FishingEngine
      vision/       finding the gear over the bobber
      audio/        hearing the splash
      capture/      the picture of the window; input/ the key presses
      assets/       the icon, the gear, the splash clips, the default settings
    packaging/      the PyInstaller spec of the app
    tools/          icon.swift draws the icon

- Text of the window is Russian in the code and goes through `tr`; its English line is in `gui/english.py`. A test names every line that is missing there.
- Colours are only those of the system (`NSColor`), so that light and dark both work.
- A release: change `VERSION` in `brand.py`, describe it in `CHANGELOG.md`, run `./build.sh dmg`.
