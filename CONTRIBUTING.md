# Contributing

    ./build.sh test

The checks never touch the network, the screen or your settings. Set `WOWFISH_HOME` to keep the settings and the log in another folder.

    src/            the app, Swift and the frameworks of macOS only
      appui.swift, pages.swift, fishui.swift, native.swift    the window and its building blocks
      i18n.swift                                              the English translation
      engine.swift                                            the fishing loop: states, events
      vision.swift, correlate.swift                           finding the gear over the bobber
      detector.swift, features.swift, fingerprint.swift       hearing the splash
      capture.swift, audiocapture.swift, keys.swift           the picture, the sound, the key presses
      config.swift, prefs.swift                               the settings
    app/            the entry point
    assets/         the icon, the gear, the splash clips
    checks/         the checks, and a pretend game with a pond for them

Whole fishing on the pretend game, after `./build.sh test`:

    build/checks pond quiet     in the background, with a quiet sound
    build/checks pond           takes the screen and the keys for about a minute: leave the Mac alone meanwhile
    build/checks pond bg        the same while another window is in front

- Comments and the text of the window are in Russian; the text goes through `tr`, its English line is in `i18n.swift`. A check names every line that is missing there.
- Colours are only those of the system (`NSColor`), so that light and dark both work.
- A release: change `appVersion` in `appui.swift`, describe it in `CHANGELOG.md`, run `./build.sh dmg`.
