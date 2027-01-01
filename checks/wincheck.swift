
/// Экран заблокирован? Тогда клавиши GUI-приложениям не уходят.
func screenLocked() -> Bool {
    guard let d = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
    return (d["CGSSessionScreenIsLocked"] as? Bool) ?? false
}

// Проверка шага 4: список окон, снимок окна открытым и закрытым другим окном,
// размеры в пикселях, нажатие буквы в TextEdit, переключение окон вперёд и назад.
import AppKit
import CoreGraphics
import Foundation

func runWinCheck(log: @escaping (String) -> Void) async -> Int32 {
    var failures = 0

    let screenOk = CGPreflightScreenCaptureAccess()
    let axOk = accessibilityAvailable()
    log("запись экрана: \(screenOk ? "разрешена" : "ЗАПРЕЩЕНА"); универсальный доступ: \(axOk ? "разрешён" : "ЗАПРЕЩЕН")")
    if !screenOk || !axOk {
        log("НЕ СОВПАЛО: да разрешения и перезапусти")
        return 1
    }

    // 1. TextEdit с пустым документом.
    let beforePids = Set(listWindowsQuartz().filter { w in
        w.pid.map { (NSRunningApplication(processIdentifier: $0)?.localizedName ?? "").contains("TextEdit") } ?? false
    }.compactMap { $0.pid })
    // Запускаем TextEdit через NSWorkspace, затем создаём документ через osascript
    if NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.TextEdit").isEmpty {
        let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.TextEdit")
        if let url = appURL { try? await NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) }
        usleep(2_000_000)
    }
    let osa = Process()
    osa.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
    osa.arguments = ["-e", "tell application \"TextEdit\" to activate", "-e", "tell application \"TextEdit\" to make new document"]
    try? osa.run()
    osa.waitUntilExit()
    log("osascript завершился, код=\(osa.terminationStatus)")
    usleep(2_000_000)
    let teRunning = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.TextEdit").count
    log("TextEdit процессов: \(teRunning)")

    let tePid = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.TextEdit").first?.processIdentifier
    log("pid TextEdit: \(tePid.map(String.init) ?? "nil")")
    var te: WindowRef?
    for _ in 0..<30 {
        let infos = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], 0) as? [[String: Any]]) ?? []
        for info in infos {
            let pid = (info[kCGWindowOwnerPID as String] as? Int).map { Int32($0) }
            guard pid == tePid else { continue }
            let layer = (info[kCGWindowLayer as String] as? Int) ?? -1
            let alpha = (info[kCGWindowAlpha as String] as? Double) ?? 1.0
            let title = (info[kCGWindowName as String] as? String) ?? ""
            let bounds = (info[kCGWindowBounds as String] as? [String: Any]) ?? [:]
            let x = (bounds["X"] as? Double) ?? 0, y = (bounds["Y"] as? Double) ?? 0
            let w = (bounds["Width"] as? Double) ?? 0, h = (bounds["Height"] as? Double) ?? 0
            log("окно TextEdit: layer=\(layer) alpha=\(alpha) title=«\(title)» \(w)x\(h) pt")
            if layer == 0 && alpha > 0 && !title.isEmpty {
                let scale = displayScale(for: CGRect(x: x, y: y, width: w, height: h)) ?? 1
                te = WindowRef(title: title, pid: pid, left: Int(x.rounded()), top: Int(y.rounded()),
                               width: Int((w * scale).rounded()), height: Int((h * scale).rounded()),
                               handle: (info[kCGWindowNumber as String] as? Int) ?? 0, scale: scale)
                break
            }
        }
        if te != nil { break }
        usleep(1_000_000)
    }
    guard let textEdit = te else {
        log("НЕ СОВПАЛО: окно TextEdit не появилось")
        return 1
    }
    log("окно TextEdit: \(textEdit.width)x\(textEdit.height) px, точка \(textEdit.left),\(textEdit.top), масштаб \(textEdit.scale)")

    // 2. Список окон.
    let wins = listWindows()
    log("список окон: \(wins.count)")
    if wins.isEmpty { log("НЕ СОВПАЛО: список окон пуст"); failures += 1 }

    // 3. Снимок окна открытым: ровно width×height пикселей.
    do {
        let snap = try await snapshotWindow(textEdit)
        let ok = snap.width == textEdit.width && snap.height == textEdit.height
        log("снимок открытого окна: \(snap.width)x\(snap.height) px \(ok ? "(размеры сошлись)" : "НЕ СОВПАЛО: ждали \(textEdit.width)x\(textEdit.height)")")
        if !ok { failures += 1 }
    } catch {
        log("НЕ СОВПАЛО: снимок открытого окна: \(error)"); failures += 1
    }

    // 4. Закрыть TextEdit другим окном на весь экран и снять снова.
    let locked = screenLocked()
    let cover = Process()
    cover.executableURL = URL(fileURLWithPath: "build/cover")
    try? cover.run()
    usleep(800_000)
    let coverPid = cover.processIdentifier
    do {
        let snap = try await snapshotWindow(textEdit)
        let covered = frontmostPID() == coverPid
        let ok = snap.width == textEdit.width && snap.height == textEdit.height
        if locked {
            log("снимок закрытого окна: \(snap.width)x\(snap.height) px (размеры сошлись); экран заблокирован — «cover сверху» проверить нельзя")
        } else {
            log("снимок закрытого окна: \(snap.width)x\(snap.height) px, сверху окно cover: \(covered ? "да" : "нет") \(ok ? "(размеры сошлись)" : "НЕ СОВПАЛО")")
        }
        if !ok || (!locked && !covered) { failures += 1 }
    } catch {
        log("НЕ СОВПАЛО: снимок закрытого окна: \(error)"); failures += 1
    }
    kill(coverPid, SIGKILL)

    // 5. Буква в пустый документ TextEdit: activate, снимок до и после, пиксели изменились.
    let prevFront = frontmostPID()
    _ = activateApp(textEdit.pid ?? 0)
    usleep(700_000)
    if locked {
        log("буква «q»: экран заблокирован — клавишу напечатать нельзя, проверка пропущена")
    } else {
        do {
            let before = try await snapshotWindow(textEdit)
            try pressKey("q")
            usleep(700_000)
            let after = try await snapshotWindow(textEdit)
            var diff = 0
            for i in 0..<min(before.bgr.count, after.bgr.count) where before.bgr[i] != after.bgr[i] { diff += 1 }
            let typed = diff > 0
            log("буква «q» напечатана: пикселей изменилось \(diff) \(typed ? "(напечаталась)" : "НЕ СОВПАЛО: ничего не изменилось")")
            if !typed { failures += 1 }
        } catch {
            log("НЕ СОВПАЛО: буква: \(error)"); failures += 1
        }
    }

    // 6. Вернуть прежнюю программу вперёд.
    if let prev = prevFront {
        _ = activateApp(prev)
        usleep(700_000)
        let back = frontmostPID() == prev
        log("прежняя программа вернулась вперёд: \(back ? "да" : "НЕ СОВПАЛО")")
        if !back { failures += 1 }
    }

    // 7. Убрать запущенный TextEdit, если его до нас не было.
    if beforePids.isEmpty, let pid = textEdit.pid {
        kill(pid, SIGKILL)
    }

    if failures == 0 { log("ШАГ 4: ВСЕ ПРОВЕРКИ ПРОШЛИ") } else { log("ШАГ 4: НЕ СОВПАЛО, провалов \(failures)") }
    return failures == 0 ? 0 : 1
}
