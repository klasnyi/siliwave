// Вся программа целиком, кроме игры: настоящие снимок, звук, клавиши, движок и презентер.
// ./checks pond quiet — в фоне: клавиши идут прямо в окно «игры», экран и фокус не трогаются.
// ./checks pond — ловит, пока игра впереди; ./checks pond bg — «пока я в других окнах».
import AppKit
import CoreAudio

func aggregateDevices() -> Int {
    var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    var size: UInt32 = 0
    AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size)
    return Int(size) / MemoryLayout<AudioObjectID>.size
}

/// Нажатия прямо в программу, без смены фокуса.
final class QuietInput: EngineInput {
    var sent: [String] = []
    func pressKey(_ key: String, holdS: Double) throws {
        sent.append(key)
        for down in [true, false] { CGEvent(keyboardEventSource: nil, virtualKey: macKeycodes[key]!, keyDown: down)?.postToPid(pid) }
    }
    let pid: Int32
    init(pid: Int32) { self.pid = pid }
    func isGameFocused(_ window: WindowRef) -> Bool? { true }
    func currentFocus() -> Any? { nil }
    func focusWindow(_ window: WindowRef) {}
    func restoreFocus(_ token: Any?) {}
}

func runPondCheck(background: Bool, quiet: Bool) -> Int32 {
    let background = background || quiet
    _ = NSApplication.shared
    let home = "build/tmp/pond-\(getpid())"
    setenv("WOWFISH_HOME", home, 1)
    defer { try? FileManager.default.removeItem(atPath: home) }
    var cfg = Config(); cfg.run.background = background
    try! saveConfig(cfg)
    let devices = aggregateDevices()
    let game = Process()
    game.executableURL = URL(fileURLWithPath: "build/pond")
    game.arguments = ["checks/samples", "assets/clips"] + (quiet ? ["quiet", ProcessInfo.processInfo.environment["POND_VOLUME"] ?? "0.3"] : [])
    try! game.run()
    defer { game.terminate() }
    func spin(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
    spin(2)
    guard let win = windowChoices().first(where: { $0.window.pid == game.processIdentifier }) else { print("НЕ СОВПАЛО: окна игры нет в списке"); return 1 }
    print("окно в списке: \(win.window.title) \(win.window.width)x\(win.window.height), похоже на игру: \(win.guess)")
    // кусок и уменьшенный снимок — те же пиксели, что у полного; снимать можно только не с главного потока
    var same: Bool?
    Thread.detachNewThread {
        let eye = ScreenCapturer(ownPixels: background)
        eye.open(win.window)
        let box: Box = (301, 203, 333, 211)
        guard let whole = try? eye.grab(nil), let part = try? eye.grab(box), let small = try? eye.grabSmall(640) else { same = false; return }
        same = part.bgr == cropped(whole, box).bgr && small.width == min(640, whole.width)
    }
    let asked = Date()
    while same == nil, Date().timeIntervalSince(asked) < 20 { spin(0.05) }
    if same != true { print("НЕ СОВПАЛО: кусок снимка"); return 1 }
    print("ок: кусок снимка совпал до пикселя")
    let p = try! Presenter()
    if quiet { p.input = QuietInput(pid: game.processIdentifier) }
    let t = Date()
    try! p.start(win.window)
    let began = Date().timeIntervalSince(t)
    print(String(format: "запуск занял %.2f с", began))
    var view = p.poll(), slowest = 0.0, pictures = 0, last = -1.0, strayed = 0.0
    while Date().timeIntervalSince(t) < 42, (allDigits(view.stats).compactMap { Int($0) }[1]) < 2 {
        let a = Date()
        view = p.poll()
        slowest = max(slowest, Date().timeIntervalSince(a))
        if let n = view.preview?.t, n != last { last = n; pictures += 1
            if let b = view.preview?.box, view.preview?.score == nil { // рамка обязана стоять на поплавке (721, 501)
                let k = Double(view.preview!.frame.width) / Double(win.window.width)
                strayed = max(strayed, abs((Double(b.0) + Double(b.2) / 2) / k - 721))
            }
        }
        for line in view.newLines { print("  " + line) }
        spin(0.05)
    }
    let caught = allDigits(view.stats).compactMap { Int($0) }[1]
    p.stop()
    let stopAt = Date()
    while p.running, Date().timeIntervalSince(stopAt) < 5 { _ = p.poll(); spin(0.05) }
    let stopped = Date().timeIntervalSince(stopAt)
    _ = p.poll(); spin(0.3)
    let left = aggregateDevices() - devices
    let logged = (try? String(contentsOf: logFileURL(), encoding: .utf8))?.contains("Поплавок исчез") == true
    let ok = caught >= 2 && !p.running && left == 0 && logged && strayed < 20 && began < 2 && slowest < 0.5 && view.trace.points.count > 0
    print("\(ok ? "ок" : "НЕ СОВПАЛО"): поймано \(caught), картинок \(pictures), опрос не дольше \(String(format: "%.3f", slowest)) с, остановка \(String(format: "%.2f", stopped)) с, незакрытых звуковых устройств \(left), журнал пишется: \(logged), рамка уходила на \(Int(strayed)) точек")
    return ok ? 0 : 1
}
