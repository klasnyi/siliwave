# Changes

## 2.1.1

- Fixed: when the game window was off the screen for a moment, Siliwave could take its size for half of the real one. After that it saw the gear in a wrong place and counted no fish until a restart
- When the game window gets another size, the gear is measured anew instead of being looked for in the old size

## 2.1

- Loses far fewer casts: a gear that is already found is now held also when it fades a little
- Works lighter: while it waits for the bite, it takes only the piece of the screen around the bobber, and the live picture is taken small at once
- When the gear is lost, the log says what was seen: how close the picture was and what was needed
- Stop and Pause work at once also while macOS fails to give a picture of the game
- When the permission for the screen is taken away during the fishing, Siliwave says exactly that
- A game window resized in the middle of a cast costs this cast and is not counted as a fish

## 2.0

Written anew in Swift. No Python, no OpenCV, no other libraries inside: only what macOS has.

- It has caught fish in the real game, with the direct sound and while other windows were in use
- When macOS fails to give a picture of the game for a moment, the fishing goes on instead of stopping
- The settings, the search zone and the permissions of 0.2 are kept
- The window, the pages and the keys are the same
- Needs macOS 15 or later. The commands for the terminal and for Linux and Windows are gone; they stay in [0.2](https://github.com/klasnyi/siliwave/tree/v0.2)

## 0.2

- BlackHole is not needed any more: from macOS 14.2 on Siliwave hears the game directly, and only the game
- After an update from 0.1 set Output Device in the game back to the default before removing BlackHole
- When the game is silent, the bot says so and where to look
- The Microphone permission and the shared sound output are gone from the Get ready page

## 0.1

The first version under this name, made from WoW Fishing Forever 1.5.0.

- A native macOS window instead of Tk: pages in a sidebar, light and dark, a menu bar with shortcuts
- English and Russian, changed on the fly
- The Get ready page checks the permissions of macOS and leads to the right place in System Settings
- Settings are saved as they are typed; what does not fit is named
- The bite threshold is 0.60 instead of 0.66: in the game 5 of 17 bites scored in between
- The search zone can be set before the start and is remembered
- ⌥⌘P and ⌥⌘S pause and stop from inside the game, and a notification comes when the fishing has stopped by itself
- The size of the gear is remembered, so the first casts after a start are not lost
- An app and an installer for Apple Silicon
- The window works only on macOS. On Linux and Windows the commands for the terminal are left
