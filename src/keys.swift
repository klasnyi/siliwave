
// Ввод клавиш как input/_quartz.py + input/keys.py: клавиши Quartz, коды macOS,
// переключение приложений через Accessibility (AXFrontmost) с запасным путём AppKit.
import AppKit
import ApplicationServices
import CoreGraphics

let macKeycodes: [String: UInt16] = [
    "a": 0x00, "s": 0x01, "d": 0x02, "f": 0x03, "h": 0x04, "g": 0x05, "z": 0x06, "x": 0x07, "c": 0x08, "v": 0x09,
    "b": 0x0B, "q": 0x0C, "w": 0x0D, "e": 0x0E, "r": 0x0F, "t": 0x10, "y": 0x11,
    "1": 0x12, "2": 0x13, "3": 0x14, "4": 0x15, "6": 0x16, "5": 0x17, "=": 0x18, "9": 0x19,
    "7": 0x1A, "-": 0x1B, "8": 0x1C, "0": 0x1D, "]": 0x1E, "o": 0x1F, "u": 0x20, "[": 0x21,
    "i": 0x22, "p": 0x23, "enter": 0x24, "l": 0x25, "j": 0x26, "'": 0x27, "k": 0x28, ";": 0x29,
    "\\": 0x2A, ",": 0x2B, "/": 0x2C, "n": 0x2D, "m": 0x2E, ".": 0x2F, "tab": 0x30,
    "space": 0x31, "`": 0x32, "escape": 0x35,
    "f1": 0x7A, "f2": 0x78, "f3": 0x63, "f4": 0x76, "f5": 0x60, "f6": 0x61, "f7": 0x62,
    "f8": 0x64, "f9": 0x65, "f10": 0x6D, "f11": 0x67, "f12": 0x6F,
]

func normalizeKey(_ name: String) -> String { name.trimmingCharacters(in: .whitespaces).lowercased() }
func isSupportedKey(_ name: String) -> Bool { macKeycodes[normalizeKey(name)] != nil }
func accessibilityAvailable() -> Bool { AXIsProcessTrusted() }

func pressKeyCode(_ code: UInt16, holdS: Double = 0.06) {
    let source = CGEventSource(stateID: .hidSystemState)
    let down = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: true)
    down?.flags = .maskNonCoalesced
    down?.post(tap: .cghidEventTap)
    usleep(UInt32(holdS * 1_000_000))
    let up = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: false)
    up?.flags = .maskNonCoalesced
    up?.post(tap: .cghidEventTap)
}

func pressKey(_ key: String, holdS: Double = 0.06) throws {
    let name = normalizeKey(key)
    guard let code = macKeycodes[name] else {
        throw NSError(domain: "input", code: 1, userInfo: [NSLocalizedDescriptionKey: "key \(key) — не поддерживается"])
    }
    guard accessibilityAvailable() else {
        throw NSError(domain: "input", code: 2, userInfo: [NSLocalizedDescriptionKey: "Универсальный доступ выключен для Siliwave: включите в системных настройках"])
    }
    pressKeyCode(code, holdS: holdS)
}

/// Вывести приложение вперёд: Accessibility (AXFrontmost), запасной путь — AppKit. Дождаться — дело вызвавшего.
@discardableResult
func activateApp(_ pid: Int32) -> Bool {
    if AXUIElementSetAttributeValue(AXUIElementCreateApplication(pid), "AXFrontmost" as CFString, kCFBooleanTrue) == .success { return true }
    return NSRunningApplication(processIdentifier: pid)?.activate() ?? false
}
