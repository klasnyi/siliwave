"""Entry point of Siliwave.app: `wowfish gui`, no console."""

import sys

from wowfish.cli import main

if __name__ == "__main__":
    if "--version" in sys.argv[1:]:
        import wowfish.gui.app  # noqa: F401  # build.sh asks for the version to try the app out
        from wowfish.audio.devices import audio_follows_window

        audio_follows_window()  # fails if the way to the sound of the game is not in the app
    else:
        sys.argv = [sys.argv[0], "gui", *sys.argv[1:]]
    main()
