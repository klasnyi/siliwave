# Other people's work in Siliwave

Siliwave is made from [WoW Fishing Forever](https://github.com/rsamf/wow-fishing-forever), Copyright (c) 2019-2026 Richard Franklin, MIT license.

These programs are inside the app:

| Part | Version | License |
|---|---|---|
| [Python](https://www.python.org), as built by [python-build-standalone](https://github.com/astral-sh/python-build-standalone) | 3.13 | PSF-2.0 |
| [OpenCV](https://opencv.org) with [opencv-python](https://github.com/opencv/opencv-python), only core, imgproc and imgcodecs, no video codecs | 5.0.0 | Apache-2.0 |
| [libpng](http://www.libpng.org/pub/png/libpng.html), [zlib](https://zlib.net), inside OpenCV | | libpng-2.0, Zlib |
| [NumPy](https://numpy.org) | 2.5.4 | BSD-3-Clause |
| [PyObjC](https://github.com/ronaldoussoren/pyobjc) | 13.1 | MIT |
| [SoundCard](https://github.com/bastibe/SoundCard) | 0.4.6 | BSD-3-Clause |
| [cffi](https://cffi.readthedocs.io) | 2.1.1 | MIT-0 |
| [pycparser](https://github.com/eliben/pycparser) | 3.11 | BSD-3-Clause |
| [Typer](https://github.com/fastapi/typer) | 0.28.0 | MIT |
| [Rich](https://github.com/Textualize/rich), [markdown-it-py](https://markdown-it-py.readthedocs.io), [mdurl](https://github.com/executablebooks/mdurl) | 15.0.0, 4.2.0, 0.1.2 | MIT |
| [Pygments](https://pygments.org) | 2.21.0 | BSD-2-Clause |
| [shellingham](https://github.com/sarugaku/shellingham) | 1.5.4 | ISC |
| [platformdirs](https://github.com/tox-dev/platformdirs) | 4.14.5 | MIT |
| [Loguru](https://github.com/Delgan/loguru) | 0.7.3 | MIT |
| [MSS](https://github.com/BoboTiG/python-mss) | 10.2.0 | MIT |
| [TOML Kit](https://github.com/python-poetry/tomlkit), [Tomli-W](https://github.com/hukkin/tomli-w) | 0.15.2, 1.2.0 | MIT |
| [PyInstaller](https://pyinstaller.org), only the part that starts the app | 6 | GPL-2.0 with an exception that lets the app have any license |

The texts of the licenses are inside the app, in `Contents/Resources/licenses`.

The four splash sounds (`src/wowfish/assets/clips`) and the pictures of the gear (`src/wowfish/assets/interact_icon`) come from World of Warcraft and belong to Blizzard Entertainment. The MIT license does not cover them.

[BlackHole](https://existential.audio/blackhole/) is not inside: only macOS older than 14.2 needs it, and there the user installs it separately.
