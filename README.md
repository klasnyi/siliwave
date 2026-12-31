# Siliwave

[По-русски](README.ru.md)

A fishing bot for World of Warcraft with a native macOS window. It finds the bobber on the screen, hears the splash and presses your keys, so that fishing is possible also for those who find it hard to look, listen and react for hours.

**Free and open source** under the [MIT license](LICENSE): use it, read the code, change it, share it. For a Mac with Apple Silicon.

> **Before you use it.** Playing by a program is against the rules of Blizzard and of many private servers, and an account can be banned for it. Siliwave does not hide its name or its window. The settings file has a `[behavior]` section with random pauses, delays and skipped bites; it comes from the original bot and is off by default. None of this protects from a ban. Ask the rules of your server first; the risk is yours.

![Siliwave: the picture of the game with the search zone, the catch and the sound graph](docs/siliwave.png)

*The water here is drawn for the picture; in the app you see your game.*

## What it does

- **Shows what it sees**: a live picture of the game with the bobber marked. Drag the frame to the place where the bobber lands, and it is found faster.
- **Hears the bite**: the sound of the game is compared with the splash, and a graph shows how close it was.
- **Says in plain words what is going on**, counts the catch, and keeps a log.
- **Leads through the setup**: every permission of macOS has its line with a button, and the steps in the game can be ticked off.
- **Renews lures and food** by a timer, with ready-made macros for the lures.
- **Stops by itself** after the time you set, can close the game, and sends a notification when it has stopped.
- Speaks English and Russian, light and dark, as the system or as you choose.

It looks at the picture and listens to the sound, as a person does. It does not read the memory of the game, change its files or touch its network traffic.

## Install

1. Download the `.dmg` file from [Releases](../../releases/latest), open it and drag Siliwave into Applications.
2. Open Siliwave. macOS will refuse the first time, because the app is not notarized by Apple.
3. Go to System Settings → Privacy & Security, find the message about Siliwave at the bottom and click **Open Anyway**. This is needed once for each version.

Then follow the **Get ready** page. Siliwave hears the game directly, nothing else has to be installed. Only on macOS older than 14.2 it needs [BlackHole 2ch](https://existential.audio/blackhole/), a free program that passes the sound of the game on.

At the first start of fishing macOS may ask whether Siliwave can record system audio: allow it, this is the sound of the game.

After an update macOS may ask for the permissions again. If a permission is on and the app does not see it, remove Siliwave from that list in System Settings and add it anew.

## Fishing

Stand at the water, press **Start** and pick the window of the game. Do not move the camera in the game. By default the bot waits whenever the game is not in front; the Options page can let it fish while you use other windows.

| Keys | |
|---|---|
| ⌘R | Start, pause, resume |
| ⌘. | Stop |
| ⌘1 – ⌘5 | Pages |

These work while Siliwave is in front. From inside the game: ⌥⌘P pauses and resumes, ⌥⌘S stops.

## What it needs

macOS 14 or later on Apple Silicon. So far it has been opened only on a MacBook Pro with M5 Max and macOS 27.3. Version 0.1 has caught fish there; the direct sound of 0.2 has been checked with the game running, but not yet in a whole fishing session. If something is wrong, [write about it](../../issues).

The settings are in `~/Library/Application Support/wowfish`, the log in `~/Library/Logs/wowfish`. They are in the same place as in WoW Fishing Forever, so its settings go on working here. To remove Siliwave, move it and these two folders to the Trash.

## Build it yourself

    git clone https://github.com/klasnyi/siliwave && cd siliwave
    ./build.sh key     # once, so that macOS keeps the permissions after your next build
    ./build.sh test    # lint and tests
    ./build.sh dmg     # dist/Siliwave-<version>.dmg

Only [uv](https://docs.astral.sh/uv/) and the Command Line Tools of Xcode are needed. The first build takes a few minutes: it makes its own OpenCV without the video codecs, which are not needed and have another license.

Ideas, errors and changes are welcome: see [CONTRIBUTING.md](CONTRIBUTING.md).

## Where it comes from

Siliwave grew from [WoW Fishing Forever](https://github.com/rsamf/wow-fishing-forever) by Richard Franklin. The recognition and the fishing itself are his work; the window, the languages and the installer are new. The package inside is still called `wowfish`.

The code is under the MIT license, the parts of other people are listed in [THIRD-PARTY.md](THIRD-PARTY.md). The four splash sounds and the picture of the gear, by which the bot knows a bite and the bobber, come from the game and belong to Blizzard Entertainment. World of Warcraft is a trademark of Blizzard Entertainment, which has nothing to do with this project.
