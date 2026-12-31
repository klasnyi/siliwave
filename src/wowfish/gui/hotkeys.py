"""Pause and stop from inside the game: ⌥⌘P and ⌥⌘S.

macOS lets an app see the keys of others only with the Accessibility permission, which the bot has
anyway to press them. The places of the keys are compared, not the letters: the layout may be
Russian."""

from __future__ import annotations

from collections.abc import Callable
from typing import Any

from AppKit import (
    NSEvent,
    NSEventMaskKeyDown,
    NSEventModifierFlagCommand,
    NSEventModifierFlagControl,
    NSEventModifierFlagOption,
    NSEventModifierFlagShift,
    NSWorkspace,
)

P, S = 35, 1  # kVK_ANSI_P, kVK_ANSI_S
WANTED = NSEventModifierFlagCommand | NSEventModifierFlagOption
ALL = WANTED | NSEventModifierFlagControl | NSEventModifierFlagShift


def handler(
    actions: dict[int, Callable[[], None]], listens_to: Callable[[int], bool]
) -> Callable[[Any], bool]:
    """What does the action of a key press, if it has one, and says whether it had. `listens_to`
    judges the app in front by its process."""

    def handle(event: Any) -> bool:
        action = actions.get(event.keyCode())
        if action is None or event.modifierFlags() & ALL != WANTED:
            return False
        front = NSWorkspace.sharedWorkspace().frontmostApplication()
        if front is None or not listens_to(front.processIdentifier()):
            return False
        if not event.isARepeat():
            action()
        return True

    return handle


def listen(
    actions: dict[int, Callable[[], None]], listens_to: Callable[[int], bool]
) -> list[Any]:
    """Keep what it returns: these are the monitors, for other apps and for this one."""
    handle = handler(actions, listens_to)

    def elsewhere(event: Any) -> None:
        handle(event)

    return [
        NSEvent.addGlobalMonitorForEventsMatchingMask_handler_(
            NSEventMaskKeyDown, elsewhere
        ),
        NSEvent.addLocalMonitorForEventsMatchingMask_handler_(
            NSEventMaskKeyDown, lambda event: None if handle(event) else event
        ),
    ]
