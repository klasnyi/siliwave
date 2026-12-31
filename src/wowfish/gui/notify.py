"""Notifications of macOS. Only the app has them: Python started from Terminal is not one."""

from __future__ import annotations

import sys
import uuid
from functools import cache
from typing import Any

import objc

ALERT_AND_SOUND = 4 | 2  # UNAuthorizationOptions


@cache
def _center() -> Any:
    """The notification centre, without one more package for the sake of three calls."""
    if not getattr(sys, "frozen", False):
        return None
    path = "/System/Library/Frameworks/UserNotifications.framework"
    objc.loadBundle("UserNotifications", {}, path, scan_classes=False)
    answer = {
        "callable": {
            "retval": {"type": b"v"},
            "arguments": {0: {"type": b"^v"}, 1: {"type": b"Z"}, 2: {"type": b"@"}},
        }
    }
    objc.registerMetaDataForSelector(
        b"UNUserNotificationCenter", b"requestAuthorizationWithOptions:completionHandler:",
        {"arguments": {3: answer}},
    )  # fmt: skip
    return objc.lookUpClass("UNUserNotificationCenter").currentNotificationCenter()


def ask() -> None:
    """macOS shows its question once; later calls do nothing."""
    if center := _center():
        center.requestAuthorizationWithOptions_completionHandler_(
            ALERT_AND_SOUND, lambda _ok, _error: None
        )


def show(title: str, words: str) -> None:
    if (center := _center()) is None:
        return
    content = objc.lookUpClass("UNMutableNotificationContent").alloc().init()
    content.setTitle_(title)
    content.setBody_(words)
    content.setSound_(objc.lookUpClass("UNNotificationSound").defaultSound())
    request = objc.lookUpClass("UNNotificationRequest")
    center.addNotificationRequest_withCompletionHandler_(
        request.requestWithIdentifier_content_trigger_(str(uuid.uuid4()), content, None), None
    )
