// Проверка шага 6: движок ловли на ненастоящих окне, звуке и клавиатуре, как _Pond
// в tests/test_wowfish.py. Проверки движка: пауза, ритм, окно, измерение иконки,
// известная шестерёнка, зона, медленный скан, живая картинка, фон, лимит сессии, тайминги.
import Foundation

let engineTemplatesDir = asset("interact_icon")

// ---- Пруд: игра, где каждый заброс даёт поплавок, который кусает через bite_after_s ----
final class Pond: EngineCapturer, EngineInput, EngineAudio, EngineDetector, EngineMatcher {
    var t = 0.0
    let sampleRate = 22050.0
    var bobber = false
    var castAt = 0.0
    var biteAfterS: Double
    var ignoredQuits: Int
    var closesAt = Double.infinity
    var window = WindowRef(title: "World of Warcraft", pid: nil, left: 0, top: 0, width: 10, height: 10, handle: 1, scale: 1)
    var moves: [(Double, WindowRef?)] = []
    var opened: [WindowRef] = []
    var decoy = false
    var front = "game"
    var refuseFocus = false
    var focusLog: [String] = []
    var pressedInto: [String] = []
    var pressed: [(Double, String, Double)] = []
    var pressedWithBobber: [String] = []
    var reads: [Double] = []
    var bites: [Double] = []
    var cleared: [Double] = []
    weak var engine: FishingEngine?
    var previews: [EnginePreview] = []

    init(biteAfterS: Double = 0, ignoredQuits: Int = 0) {
        self.biteAfterS = biteAfterS
        self.ignoredQuits = ignoredQuits
    }

    func clock() -> Double { t }
    func sleep(_ s: Double) { t += s; look() }

    private func look() {
        if let engine, let newest = engine.preview {
            if previews.isEmpty || previews.last!.t != newest.t { previews.append(newest) }
        }
    }

    func open(_ window: WindowRef) { opened.append(window) }
    func close() {}
    var onFail: () -> Void = {}
    var emptyAfterF = false, empty = false // окно растянули сразу после нажатия
    var grabFailsAt = Double.infinity, keyFails = "", blindAfterF = false
    func grab(_ box: Box?) throws -> CapturedFrame {
        if t >= grabFailsAt { onFail(); throw PlainError("снимка нет") }
        if empty && box != nil { return emptyFrame }
        return CapturedFrame(bgr: [UInt8](repeating: (bobber || decoy) ? 255 : 0, count: 300), width: 10, height: 10)
    }
    var tracked: Float = 0.9 // оценка уже найденной шестерёнки
    var small = false // снимок для показа вдвое меньше полного
    func grabSmall(_ width: Int) throws -> CapturedFrame {
        if !small { return try grab(nil) }
        return CapturedFrame(bgr: [UInt8](repeating: bobber ? 255 : 0, count: 75), width: 5, height: 5)
    }
    func match(_ frame: CapturedFrame, region: Region?, fullWidth: Int?) -> IconMatch {
        let r = region ?? fullRegion
        let any = frame.bgr.contains { $0 != 0 }
        let seen = any && r.left <= 0.5 && 0.5 <= r.right && r.top <= 0.5 && 0.5 <= r.bottom
        return IconMatch(score: seen ? (engine?.state == .casting ? 0.9 : tracked) : 0.0, gold: 1.0, x: 5, y: 5, size: 4)
    }
    func pressKey(_ key: String, holdS: Double) throws {
        if key == keyFails { throw PlainError("клавиша не нажалась") }
        if key == "f" && blindAfterF { grabFailsAt = t }
        if emptyAfterF { empty = key == "f" }
        pressed.append((t, key, holdS))
        pressedInto.append(front)
        if bobber { pressedWithBobber.append(key) }
        if key == "1" || key == "f" { bobber = (key == "1"); castAt = t }
        if key == "0" {
            ignoredQuits -= 1
            if ignoredQuits < 0 { closesAt = min(closesAt, t + 20) }
        }
    }
    func refresh(_ window: WindowRef) -> WindowRef? {
        if t >= closesAt { return nil }
        var found: WindowRef? = self.window
        for (at, moved) in moves { if t >= at { found = moved } }
        return found
    }
    func isGameFocused(_ window: WindowRef) -> Bool? { front == "game" }
    func currentFocus() -> Any? { front }
    func focusWindow(_ window: WindowRef) { if !refuseFocus { front = "game"; focusLog.append("game") } }
    func restoreFocus(_ token: Any?) { if let s = token as? String { front = s }; focusLog.append(front) }
    func closeInput() {}
    func read(_ n: Int) -> [Float] { reads.append(t); t += 0.01; look(); return [Float](repeating: 0, count: n) }
    func clear() { cleared.append(t) }
    func feed(_ samples: [Float]) -> [BiteEvent] {
        if !bobber || t - castAt < biteAfterS { return [] }
        bites.append(t)
        return [BiteEvent(clip: "fishingbobber_1", score: 0.9, onset: 0.0)]
    }
    func reset() {}
    var bestHeard: (name: String, score: Float) { ("", -1.0) }
    var threshold: Float { 0.6 }
    func takePeaks() -> [String: Float] { [:] }
}

func fishPond(behavior: BehaviorConfig, minutes: Double, game: GameConfig? = nil, pond: Pond? = nil,
              runCfg: RunConfig? = nil, eachStep: ((FishingEngine) -> Void)? = nil,
              setup: ((FishingEngine) -> Void)? = nil, matcherOverride: Pond? = nil,
              matcherFactoryOverride: ((Int) -> EngineMatcher)? = nil,
              calibrateOverride: CalibrateFn? = nil, sessionS: Double? = nil,
              previewS: Double = 0, zone: Region = fullRegion, knownGear: (Int, Double)? = nil, matcherNil: Bool = false) -> (Pond, [String]) {
    let pond = pond ?? Pond()
    var cfg = Config()
    cfg.game = game ?? GameConfig()
    cfg.run = runCfg ?? RunConfig()
    cfg.behavior = behavior
    let engine = FishingEngine(cfg, pond.window, capturer: pond, input: pond, audio: pond, detector: pond,
        matcher: matcherNil ? nil : matcherOverride ?? pond, matcherFactory: matcherFactoryOverride, calibrate: calibrateOverride,
        refreshWindow: pond.refresh, clock: pond.clock, sleep: pond.sleep, rng: SeededRNG(seed: 7),
        sessionS: sessionS, previewS: previewS, zone: zone, knownGear: knownGear)
    pond.engine = engine
    setup?(engine)
    while pond.t < minutes * 60 && engine.state != .stopped {
        eachStep?(engine)
        engine.step()
    }
    return (pond, engine.events.map(describeEngineEvent))
}

final class TimesBox { var times: [Double] = [] }

func pauseBetween(_ pond: Pond, start: Double, end: Double, when: EngineState) -> ((FishingEngine) -> Void, TimesBox) {
    let box = TimesBox()
    let control: (FishingEngine) -> Void = { engine in
        if box.times.isEmpty && engine.state == when && pond.t >= start {
            engine.pause()
            box.times.append(pond.t)
        } else if box.times.count == 1 && pond.t >= end {
            engine.resume()
            box.times.append(pond.t)
        }
    }
    return (control, box)
}

func runEngineCheck(log: @escaping (String) -> Void) -> Int32 {
    var failures = 0
    func check(_ cond: Bool, _ msg: String) { if !cond { log("НЕ СОВПАЛО: \(msg)"); failures += 1 } }

    // 1. Пауза держит руки в стороне до «Продолжить».
    do {
        var game = GameConfig(); game.keypress = [Keypress(key: "3", everyMinutes: 10.0, castS: 6.0)]
        let pond = Pond(biteAfterS: 5)
        let (control, timesBox) = pauseBetween(pond, start: 30, end: 120, when: .waitBite)
        var p1State = "?"
        let (p1, lines) = fishPond(behavior: BehaviorConfig(), minutes: 4, game: game, pond: pond, eachStep: { e in p1State = "\(e.state)"; control(e) }, previewS: 0.2)
        let pausedAt = timesBox.times[0], resumedAt = timesBox.times[1]
        let during = pond.pressed.filter { $0.0 > pausedAt && $0.0 < resumedAt }.map { $0.1 }
        check(during.isEmpty && !pond.bites.isEmpty && pond.pressed.count > 6, "пауза: нажатия во время паузы \(during)")
        check(pond.previews.contains { $0.t > pausedAt && $0.t <= resumedAt }, "пауза: нет картинки во время паузы")
        check(pond.reads.filter { $0 > pausedAt && $0 <= resumedAt }.count > 100, "пауза: мало чтений звука")
        let after = pond.pressed.filter { $0.0 > resumedAt }.map { $0.1 }
        check(after.first == "1" && after.contains("f") && !after.contains("3"), "пауза: после продолжения \(after.prefix(4))")
        check(pond.pressed.filter { $0.1 == "3" }.count == 1, "пауза: клавиша 3 нажата лишний раз")
        check(lines.contains("Пауза; нажмите «Продолжить», чтобы рыбачить дальше") && lines.contains("Продолжено"), "пауза: нет строк паузы")
    }
    do {
        var game = GameConfig(); game.sessionMinutes = 1; game.quitKey = "0"
        let pond = Pond(biteAfterS: 30)
        let (control, timesBox) = pauseBetween(pond, start: 20, end: 90, when: .waitBite)
        let (p2, lines) = fishPond(behavior: BehaviorConfig(), minutes: 5, game: game, pond: pond, eachStep: control)
        let pausedAt = timesBox.times[0], resumedAt = timesBox.times[1]
        check(!p2.pressed.contains { $0.0 > pausedAt && $0.0 < resumedAt }, "сессия: нажатия во время паузы")
        let first = p2.pressed.first { $0.0 >= resumedAt }
        check(first?.1 == "0", "сессия: первая клавиша после продолжения \(first?.1 ?? "нет")")
        check(lines.last == "Остановлено (вышло время ловли)", "сессия: последняя строка \(lines.last ?? "нет")")
    }
    do {
        let pond = Pond(biteAfterS: 5)
        pond.front = "editor"
        let (control, timesBox) = pauseBetween(pond, start: 10, end: 60, when: .interact)
        var inFront: Set<String> = []
        let watch: (FishingEngine) -> Void = { engine in
            control(engine)
            if timesBox.times.count == 1 && engine.state == .paused { inFront.insert(pond.front) }
        }
        let (p3, _) = fishPond(behavior: BehaviorConfig(), minutes: 2, pond: pond, runCfg: RunConfig(background: true), eachStep: watch)
        let pausedAt = timesBox.times[0], resumedAt = timesBox.times[1]
        check(Set(p3.pressedInto) == ["game"] && inFront == ["editor"], "фон-пауза: \(Set(p3.pressedInto)) / \(inFront)")
        check(!p3.pressed.contains { $0.0 > pausedAt && $0.0 < resumedAt }, "фон-пауза: нажатия во время паузы")
        check(p3.pressed.contains { $0.0 > resumedAt && $0.1 == "f" }, "фон-пауза: рыбалка не продолжилась")
    }
    log("пауза: руки в стороне до «Продолжить», сессия с quit_key, фон возвращает фокус — ок")

    log("секция 1 готова")
    // 2. Ритм меняется только когда просишь.
    do {
        let (pond, _) = fishPond(behavior: BehaviorConfig(), minutes: 1)
        check(Set(pond.pressed.map { $0.1 }) == Set(["1", "f"]), "ритм: клавиши \(Set(pond.pressed.map { $0.1 }))")
        check(Set(pond.pressed.map { $0.2 }) == Set([0.06]), "ритм: удержание \(Set(pond.pressed.map { $0.2 }))")
        let castTimes = pond.pressed.filter { $0.1 == "1" }.map { $0.0 }
        check(pond.cleared == castTimes, "ритм: очистка звука не на забросах")
    }
    do {
        var b = BehaviorConfig()
        b.breakEveryMinMinutes = 1; b.breakEveryMaxMinutes = 1; b.breakMinMinutes = 2; b.breakMaxMinutes = 2
        b.reactionMinMs = 200; b.reactionMaxMs = 400; b.skipBiteChance = 0.3; b.keyHoldJitterMs = 20; b.jumpChance = 1
        let (pond, lines) = fishPond(behavior: b, minutes: 5)
        var maxGap = 0.0
        for i in 1..<pond.pressed.count { maxGap = max(maxGap, pond.pressed[i].0 - pond.pressed[i - 1].0) }
        check(maxGap >= 120, "перерыв: максимальная пауза \(maxGap)")
        check(lines.contains { $0.contains("Перерыв 2.0 мин") }, "перерыв: нет строки «Перерыв 2.0 мин»")
        for press in pond.pressed where press.1 == "f" {
            let heard = pond.bites.filter { $0 <= press.0 }.max() ?? -1
            check(press.0 - heard >= 0.2 - 1e-9 && press.0 - heard <= 0.4 + 1e-9, "реакция: \(press.0 - heard)")
        }
        let fCount = pond.pressed.filter { $0.1 == "f" }.count
        check(fCount > 0 && fCount < pond.bites.count, "пропуск: f \(fCount) поклёвок \(pond.bites.count)")
        check(lines.contains { $0.contains("Эта поклёвка пропущена намеренно") }, "пропуск: нет строки")
        let holds = Set(pond.pressed.map { $0.2 })
        check(holds.count > 1 && holds.allSatisfy { $0 >= 0.04 && $0 <= 0.08 }, "удержание: \(holds)")
        check(pond.pressed.first?.1 == "space", "прыжок: первая клавиша \(pond.pressed.first?.1 ?? "нет")")
        for i in 1..<pond.pressed.count where pond.pressed[i].1 == "1" {
            check(pond.pressed[i - 1].1 == "space" && pond.pressed[i].0 - pond.pressed[i - 1].0 >= 1.0, "прыжок: перед забросом \(pond.pressed[i - 1].1)")
        }
    }
    log("ритм: заброс+Interact, перерыв 2 мин, реакция 0.2–0.4, пропуск, джиттер, прыжок — ок")

    log("секция 2 готова")
    // 3. Движок следует за окном.
    do {
        let pond = Pond()
        pond.window = WindowRef(title: "Mundo de Warcraft", pid: nil, left: 0, top: 0, width: 10, height: 10, handle: 1, scale: 1)
        let moved = WindowRef(title: "Mundo de Warcraft", pid: nil, left: 100, top: 0, width: 10, height: 10, handle: 1, scale: 1)
        let resized = WindowRef(title: "Mundo de Warcraft", pid: nil, left: 100, top: 0, width: 20, height: 20, handle: 1, scale: 1)
        pond.moves = [(30.0, moved), (60.0, nil), (90.0, resized)]
        let (p4, _) = fishPond(behavior: BehaviorConfig(), minutes: 2, pond: pond)
        check(p4.opened.map { $0.left } == [100, 100] && p4.opened.last?.width == 20, "окно: открыто \(p4.opened.map { "\($0.left)x\($0.width)" })")
        check(p4.pressed.filter { $0.1 == "1" }.count > 10, "окно: мало забросов")
    }
    do {
        let pond = Pond()
        pond.window = WindowRef(title: "Mundo de Warcraft", pid: nil, left: 0, top: 0, width: 10, height: 10, handle: 1, scale: 1)
        pond.front = "elsewhere"; pond.refuseFocus = true
        let (_, lines) = fishPond(behavior: BehaviorConfig(), minutes: 1, pond: pond)
        check(lines.contains { $0.hasPrefix("Пауза") && $0.contains("Mundo de Warcraft") }, "окно: нет строки паузы с именем")
    }
    do { // другой размер окна: прежний размер шестерёнки нашёл бы на экране постороннее (01.01.2027)
        final class Old: EngineMatcher {
            let pond: Pond
            init(_ pond: Pond) { self.pond = pond }
            func match(_ frame: CapturedFrame, region: Region?, fullWidth: Int?) -> IconMatch {
                pond.t < 60 ? pond.match(frame, region: region, fullWidth: fullWidth) : IconMatch(score: 0.9, gold: 1.0, x: 5, y: 5, size: 40)
            }
        }
        let pond = Pond(biteAfterS: 5), old = Old(pond)
        var larger = pond.window; larger.width = 20; larger.height = 20
        pond.moves = [(60.0, larger)]
        let measure: CalibrateFn = { _, _, _, _ in
            Calibration(iconSizePx: 20, score: pond.bobber ? 0.9 : 0.0, x: 5, y: 5, gold: pond.bobber ? 1.0 : 0.0, prominence: 0.5)
        }
        let (_, lines) = fishPond(behavior: BehaviorConfig(), minutes: 2, pond: pond, matcherFactoryOverride: { size -> EngineMatcher in size == 40 ? old : pond },
                                  calibrateOverride: measure, knownGear: (40, 0.9), matcherNil: true)
        check(lines.filter { $0.hasPrefix("Измерен размер") }.count == 1 && lines.filter { $0.contains("Поплавок не исчез за") }.count <= 1, // заброс, посреди которого окно сменилось
              "другой размер окна: \(lines.filter { $0.contains("Измерен размер") || $0.contains("Поплавок не исчез за") })")
    }
    log("окно: переезд и размер, имя в паузе — ок")

    log("секция 3 готова")
    // 4. Иконка измеряется только когда поплавок успел упасть.
    func measureFish(_ pond: Pond) -> [String] {
        var asked: [Double] = []
        let measure: CalibrateFn = { frame, _, _, _ in
            asked.append(pond.t - pond.castAt)
            let found = frame.bgr.contains { $0 != 0 }
            return Calibration(iconSizePx: 40, score: found ? 0.84 : 0.0, x: 5, y: 5, gold: found ? 1.0 : 0.0, prominence: 0.5)
        }
        let (_, lines) = fishPond(behavior: BehaviorConfig(), minutes: 0.5, pond: pond, matcherFactoryOverride: { _ in pond }, calibrateOverride: measure, matcherNil: true)
        if let mn = asked.min() { check(mn >= 1.5, "измерение: раньше 1.5 с \(mn)") }
        return lines
    }
    do {
        let pond = Pond(biteAfterS: 5)
        let lines = measureFish(pond)
        check(lines.contains { $0.hasPrefix("Измерен размер") }, "измерение: нет строки «Измерен размер»")
    }
    do {
        let pond = Pond(biteAfterS: 5); pond.decoy = true
        let lines = measureFish(pond)
        check(!lines.contains { $0.hasPrefix("Измерен размер") }, "приманка: измерение с приманкой")
        check(lines.contains { $0.contains("уже было на экране до заброса") }, "приманка: нет объяснения")
    }
    log("измерение: после 1.5 с, золотая кнопка отклонена — ок")

    log("секция 4 готова")
    // 5. Известная шестерёнка не измеряется, пока не перестает подходить.
    do {
        var measured: [Double] = []
        var at = 5
        let pond5 = Pond(biteAfterS: 5)
        let measure: CalibrateFn = { _, _, _, _ in
            measured.append(pond5.t)
            let found = pond5.bobber || pond5.decoy
            return Calibration(iconSizePx: 40, score: found ? 0.84 : 0.0, x: at, y: at, gold: found ? 1.0 : 0.0, prominence: 0.5)
        }
        let (_, lines) = fishPond(behavior: BehaviorConfig(), minutes: 0.5, pond: pond5, matcherFactoryOverride: { _ in pond5 }, calibrateOverride: measure, knownGear: (40, 0.84), matcherNil: true)
        check(measured.isEmpty, "шестерёнка: измерение с known_gear \(measured)")
        check(lines.contains { $0.contains("что-то поймано") }, "шестерёнка: нет улова")
    }
    do {
        var measured: [Double] = []
        var at = 500
        final class Blind: EngineMatcher {
            func match(_ frame: CapturedFrame, region: Region?, fullWidth: Int?) -> IconMatch {
                IconMatch(score: 0.1, gold: 0.0, x: 0, y: 0, size: 20)
            }
        }
        let pond5 = Pond(biteAfterS: 5)
        let measure: CalibrateFn = { _, _, _, _ in
            measured.append(pond5.t)
            let found = pond5.bobber || pond5.decoy
            return Calibration(iconSizePx: 40, score: found ? 0.84 : 0.0, x: at, y: at, gold: found ? 1.0 : 0.0, prominence: 0.5)
        }
        let (_, lines) = fishPond(behavior: BehaviorConfig(), minutes: 1, pond: pond5, matcherFactoryOverride: { size -> EngineMatcher in size == 40 ? pond5 : Blind() }, calibrateOverride: measure, knownGear: (20, 0.84), matcherNil: true)
        check(!measured.isEmpty && lines.contains { $0.contains("что-то поймано") }, "шестерёнка 20: \(measured)")
        let casts = pond5.pressed.filter { $0.1 == "1" && $0.0 < measured[0] }.count
        check(casts == 2, "шестерёнка 20: забросов до измерения \(casts)")
    }
    do {
        var measured: [Double] = []
        let pond5 = Pond(biteAfterS: 5); pond5.decoy = true
        let measure: CalibrateFn = { _, _, _, _ in
            measured.append(pond5.t)
            return Calibration(iconSizePx: 40, score: 0.84, x: 5, y: 5, gold: 1.0, prominence: 0.5)
        }
        let (_, lines) = fishPond(behavior: BehaviorConfig(), minutes: 0.5, pond: pond5, matcherFactoryOverride: { _ in pond5 }, calibrateOverride: measure, knownGear: (40, 0.84), matcherNil: true)
        check(!measured.isEmpty && !lines.contains { $0.contains("найдена") }, "шестерёнка приманка: \(measured)")
    }
    log("известная шестерёнка: не измеряется, перепроверка, приманка — ок")

    log("секция 5 готова")
    // 6. Зона поиска.
    do {
        let templates = try! loadIconTemplates(engineTemplatesDir)
        let fw = 960, fh = 540
        var frame = [UInt8](repeating: 0, count: fw * fh * 3)
        var rng = SeededRNG(seed: 0)
        for i in 0..<(fw * fh) {
            frame[3 * i] = UInt8(90 + Int(rng.next() * 20))
            frame[3 * i + 1] = UInt8(60 + Int(rng.next() * 20))
            frame[3 * i + 2] = UInt8(30 + Int(rng.next() * 20))
        }
        let t42 = templateForSize(templates, 42)
        for dy in 0..<42 {
            for dx in 0..<42 where t42.mask[dy * 42 + dx] != 0 {
                let dst = ((150 + dy) * fw + (200 + dx)) * 3
                frame[dst] = t42.bgr[(dy * 42 + dx) * 3]
                frame[dst + 1] = t42.bgr[(dy * 42 + dx) * 3 + 1]
                frame[dst + 2] = t42.bgr[(dy * 42 + dx) * 3 + 2]
            }
        }
        let inside = calibrateIconScale(frame, fw: fw, fh: fh, templates: templates, zone: Region(left: 0.1, top: 0.15, right: 0.4, bottom: 0.5))
        check(inside.valid && abs(inside.iconSizePx - 42) <= 2 && abs(inside.x - 221) <= 2 && abs(inside.y - 171) <= 2,
              "зона внутри: \(inside.iconSizePx) (\(inside.x),\(inside.y)) valid=\(inside.valid)")
        let outside = calibrateIconScale(frame, fw: fw, fh: fh, templates: templates, zone: Region(left: 0.5, top: 0.5, right: 0.8, bottom: 0.9))
        check(!outside.valid, "зона снаружи: найдено")

        var measuredIn: [Region] = []
        let measure: CalibrateFn = { _, _, zone, _ in
            measuredIn.append(zone)
            return Calibration(iconSizePx: 40, score: 0.0, x: 5, y: 5, gold: 0, prominence: 0)
        }
        let (_, lines) = fishPond(behavior: BehaviorConfig(), minutes: 1, calibrateOverride: measure, zone: Region(left: 0.3, top: 0.3, right: 0.8, bottom: 0.8))
        check(lines.contains { $0.hasPrefix("Поплавок исчез") }, "зона ловли: нет «Поплавок исчез»")
        let off = Region(left: 0.0, top: 0.0, right: 0.4, bottom: 0.4)
        let (pond, _) = fishPond(behavior: BehaviorConfig(), minutes: 1, calibrateOverride: measure, zone: off)
        check(!pond.pressed.contains { $0.1 == "f" }, "зона ловли: Interact вне зоны")
        check(!measuredIn.isEmpty && Set(measuredIn.map { "\($0.left),\($0.top),\($0.right),\($0.bottom)" }) == Set(["0.0,0.0,0.4,0.4"]), "зона: \(measuredIn.count) измерений")

        let zone = Region(left: 0.3, top: 0.3, right: 0.8, bottom: 0.8)
        let resized = zoneResize(fullRegion, corner: "se", fx: -0.5, fy: 2.0)
        check(abs(resized.left) < 1e-9 && abs(resized.top) < 1e-9 && abs(resized.right - zoneMinSide) < 1e-9 && abs(resized.bottom - 1.0) < 1e-9, "зона resize \(resized)")
        let moved = zonePan(Region(left: 0.2, top: 0.2, right: 0.5, bottom: 0.6), dfx: 0.9, dfy: -0.9)
        check(abs(moved.left - 0.7) < 1e-9 && abs(moved.top) < 1e-9 && abs(moved.right - 1.0) < 1e-9 && abs(moved.bottom - 0.4) < 1e-9, "зона pan \(moved)")
    }
    log("зона: внутри/снаружи, resize, pan — ок")

    log("секция 6 готова")
    // 7. Медленный скан говорит «уменьшите зону поиска».
    do {
        func fishScan(_ scanS: Double) -> [String] {
            let pond = Pond()
            let measure: CalibrateFn = { _, _, _, _ in
                pond.sleep(scanS)
                return Calibration(iconSizePx: 40, score: 0.0, x: 5, y: 5, gold: 0, prominence: 0)
            }
            let off = Region(left: 0.0, top: 0.0, right: 0.4, bottom: 0.4)
            let (_, lines) = fishPond(behavior: BehaviorConfig(), minutes: 0.5, pond: pond, calibrateOverride: measure, zone: off)
            return lines.filter { $0.hasPrefix("Нет иконки-шестерёнки за") }
        }
        let slow = fishScan(6.0), quick = fishScan(0.5)
        check(!slow.isEmpty && slow.allSatisfy { $0.contains("уменьшите зону поиска") && $0.contains("после заброса") }, "скан медленный: \(slow)")
        check(!quick.isEmpty && !quick.contains { $0.contains("уменьшите зону поиска") }, "скан быстрый: \(quick)")
        let flat: CalibrateFn = { _, _, _, _ in Calibration(iconSizePx: 40, score: 0.84, x: 5, y: 5, gold: 0.3, prominence: 0.10) }
        let (_, lines) = fishPond(behavior: BehaviorConfig(), minutes: 0.5, calibrateOverride: flat, matcherNil: true)
        check(lines.contains { $0.contains("(40 пикс, оценка 0.84) отклонено: выраженность 0.10 ниже 0.25") }, "скан плоский: \(lines.filter { $0.contains("отклонено") })")
    }
    log("скан: медленный/быстрый/плоский — ок")

    log("секция 7 готова")
    // 8. Живая картинка в своём темпе, даже во время скана.
    do {
        let (pond, _) = fishPond(behavior: BehaviorConfig(), minutes: 0.2, pond: Pond(biteAfterS: 3))
        check(pond.previews.isEmpty, "картинка: не просили — а картинки есть")
    }
    do {
        let (pond, _) = fishPond(behavior: BehaviorConfig(), minutes: 1, pond: Pond(biteAfterS: 3), previewS: 0.2)
        var maxGap = 0.0
        for i in 1..<pond.previews.count { maxGap = max(maxGap, pond.previews[i].t - pond.previews[i - 1].t) }
        check(pond.previews.count > 2 && maxGap < 0.5, "картинка: разрыв \(maxGap)")
        check(pond.previews.contains { $0.box != nil && $0.score == nil }, "картинка: нет рамкиfollowing gear")
        check(pond.previews.contains { $0.box == nil }, "картинка: нет без рамки")
    }
    do {
        let pond = Pond()
        let measure: CalibrateFn = { frame, _, _, progress in
            for i in 1...50 {
                pond.sleep(0.1)
                progress?(Double(i) / 50.0, IconMatch(score: 0.4, gold: 1.0, x: 6, y: 6, size: 4))
            }
            return Calibration(iconSizePx: 4, score: 0.4, x: 6, y: 6, gold: 1.0, prominence: 0.5)
        }
        let off = Region(left: 0.0, top: 0.0, right: 0.4, bottom: 0.4)
        fishPond(behavior: BehaviorConfig(), minutes: 0.1, pond: pond, calibrateOverride: measure, previewS: 0.2, zone: off)
        let scanning = pond.previews.filter { $0.scan != nil }
        check(scanning.count > 10 && scanning.allSatisfy { $0.box != nil && $0.score != nil }, "картинка скан: \(scanning.count)")
    }
    log("картинка: темп, рамка, скан — ок")

    log("секция 8 готова")
    // 9. Фоновая ловля берёт фокус и возвращает.
    do {
        let pond = Pond(biteAfterS: 5)
        pond.front = "editor"
        let (_, lines) = fishPond(behavior: BehaviorConfig(), minutes: 3, pond: pond, runCfg: RunConfig(background: true))
        let keys = pond.pressed.map { $0.1 }
        check(keys.filter { $0 == "f" }.count > 5 && Set(pond.pressedInto) == ["game"], "фон: клавиши \(Set(pond.pressedInto))")
        check(pond.front == "editor", "фон: фокус не вернулся \(pond.front)")
        check(pond.focusLog.filter { $0 == "game" }.count == keys.filter { $0 == "1" }.count, "фон: походов \(pond.focusLog.filter { $0 == "game" }.count) на \(keys.filter { $0 == "1" }.count) забросов")
        check(!lines.contains { $0.hasPrefix("Пауза") }, "фон: пауза не нужна")
    }
    do {
        let pond = Pond()
        pond.front = "elsewhere"; pond.refuseFocus = true
        let (_, lines) = fishPond(behavior: BehaviorConfig(), minutes: 1, pond: pond, runCfg: RunConfig(background: true))
        check(pond.pressed.isEmpty && lines.contains { $0.hasPrefix("Пауза") }, "фон-отказ: \(pond.pressed.count)")
    }
    do {
        let (pond, _) = fishPond(behavior: BehaviorConfig(), minutes: 1, runCfg: RunConfig(background: true))
        check(pond.focusLog.isEmpty && pond.pressed.count > 5, "фон-в игре: \(pond.focusLog)")
    }
    do {
        let pond = Pond()
        pond.front = "editor"
        let (_, _) = fishPond(behavior: BehaviorConfig(), minutes: 1, pond: pond)
        check(pond.focusLog == ["game"] && pond.pressed.count > 5, "фон-выкл: \(pond.focusLog)")
    }
    log("фон: фокус на один поход, отказ, выкл — ок")

    log("секция 9 готова")
    // 10. Лимит сессии закрывает игру только когда просишь.
    do {
        var game = GameConfig(); game.sessionMinutes = 1; game.quitKey = "0"
        let (pond, lines) = fishPond(behavior: BehaviorConfig(), minutes: 5, game: game, pond: Pond(biteAfterS: 15))
        let keys = pond.pressed.map { $0.1 }
        check(keys.suffix(3) == ["1", "f", "0"] && keys.filter { $0 == "0" }.count == 1, "сессия: последние клавиши \(keys.suffix(4))")
        let last3 = pond.pressed.suffix(3).map { $0.0 }
        check(Array(last3).count == 3 && last3[0] < 60 && 60 < last3[1] && last3[1] <= last3[2], "сессия: времена \(last3)")
        check(lines.contains("Игра закрылась. Останавливаюсь.") && lines.last == "Остановлено (вышло время ловли)", "сессия: строки")
    }
    do {
        var game = GameConfig(); game.sessionMinutes = 1; game.quitKey = "0"
        let (pIgn1, linesIgn1) = fishPond(behavior: BehaviorConfig(), minutes: 5, game: game, pond: Pond(ignoredQuits: 1))
        check(pIgn1.pressed.filter { $0.1 == "0" }.count == 2 && linesIgn1.last == "Остановлено (вышло время ловли)", "сессия ignored 1")
        let (pIgn9, linesIgn9) = fishPond(behavior: BehaviorConfig(), minutes: 5, game: game, pond: Pond(ignoredQuits: 9))
        check(pIgn9.pressed.filter { $0.1 == "0" }.count == 3 && linesIgn9.contains { $0.contains("но игра всё ещё открыта") }, "сессия ignored 9")
    }
    do {
        var game = GameConfig(); game.sessionMinutes = 1
        let (pond, _) = fishPond(behavior: BehaviorConfig(), minutes: 5, game: game)
        check(!pond.pressed.contains { $0.1 == "0" }, "сессия без quit: 0 нажата")
    }
    do {
        var game = GameConfig(); game.sessionMinutes = 1; game.quitKey = "0"
        let pond = Pond()
        pond.front = "elsewhere"; pond.refuseFocus = true
        let (_, lines) = fishPond(behavior: BehaviorConfig(), minutes: 5, game: game, pond: pond)
        check(pond.pressed.isEmpty && lines.contains { $0.contains("оставил её работать") }, "сессия без фокуса: \(pond.pressed.count)")
    }
    log("сессия: quit между забросами, 3 попытки, без quit — ок")

    log("секция 10 готова")
    // 11. Тайминговые клавиши между забросами, каждая на своих часах.
    do {
        var game = GameConfig()
        game.keypress = [Keypress(key: "3", everyMinutes: 1.0, castS: 6.0), Keypress(key: "4", everyMinutes: 2.0, castS: 2.0)]
        let (pond, lines) = fishPond(behavior: BehaviorConfig(), minutes: 5, game: game)
        check(pond.pressed.count >= 3 && pond.pressed[0].1 == "3" && pond.pressed[1].1 == "4" && pond.pressed[2].1 == "1" && pond.pressed[0].0 < 1, "тайминг: начало \(pond.pressed.prefix(3).map { "\($0.1)@\($0.0)" })")
        check(pond.pressed[1].0 - pond.pressed[0].0 >= 6.0 - 1e-6 && pond.pressed[2].0 - pond.pressed[1].0 >= 2.0 - 1e-6, "тайминг: ожидания")
        for (key, every, slack) in [("3", 60.0, 8.0), ("4", 120.0, 8.0)] {
            let times = pond.pressed.filter { $0.1 == key }.map { $0.0 }
            check(times.count >= 2, "тайминг \(key): нажатий \(times.count)")
            for i in 1..<times.count {
                let gap = times[i] - times[i - 1]
                check(gap >= every - 1e-6 && gap <= every + slack + 10.0, "тайминг \(key): интервал \(gap)")
            }
        }
        check(Set(pond.pressedWithBobber).isSubset(of: Set(["f"])), "тайминг: с поплавком \(Set(pond.pressedWithBobber))")
        check(lines.contains("Нажата 3: обновление баффа или приманки"), "тайминг: строка")
        let (pNoKey, _) = fishPond(behavior: BehaviorConfig(), minutes: 5)
        check(Set(pNoKey.pressed.map { $0.1 }) == Set(["1", "f"]), "тайминг без: \(Set(pNoKey.pressed.map { $0.1 }))")
    }
    do {
        var game = GameConfig()
        game.keypress = [Keypress(key: "3", everyMinutes: 1.0, castS: 6.0), Keypress(key: "4", everyMinutes: 2.0, castS: 2.0)]
        let pond = Pond()
        let untick: (FishingEngine) -> Void = { engine in
            if engine.skipKeyPresses && pond.t >= 120 { engine.setSkipKeyPresses(false) }
        }
        let (pSkip, _) = fishPond(behavior: BehaviorConfig(), minutes: 3, game: game, pond: pond, eachStep: untick, setup: { $0.setSkipKeyPresses(true) })
        let renewals = pSkip.pressed.filter { $0.1 == "3" || $0.1 == "4" }.map { ($0.0, $0.1) }
        check(!renewals.isEmpty && renewals.allSatisfy { $0.0 >= 120 && $0.0 < 135 }, "снятие: \(renewals)")
        check(renewals.map { $0.1 } == ["3", "4"], "снятие: порядок \(renewals.map { $0.1 })")
    }
    log("тайминги: порядок, интервалы, между забросами, снятие — ок")

    // Найденную держим с 0,70, новую ищем с прежним порогом.
    for (score, kept) in [(Float(0.72), true), (0.65, false)] {
        let pond = Pond(); pond.biteAfterS = 10; pond.tracked = score
        let (_, lines) = fishPond(behavior: BehaviorConfig(), minutes: 0.5, pond: pond)
        check(lines.contains { $0.contains("потеряна") } != kept && lines.contains { $0.contains("что-то поймано") } == (kept && !pond.pressed.filter { $0.1 == "f" }.isEmpty), "слежение при оценке \(score): \(lines.suffix(3))")
    }

    // Потеря шестерёнки: в журнале все три оценки, заброс продолжается.
    do {
        let pond = Pond(); pond.biteAfterS = 60
        let (_, lines) = fishPond(behavior: BehaviorConfig(), minutes: 1, pond: pond, eachStep: { e in
            // на миг пропала и вернулась: в журнал идут только оценки самой потери
            let age = pond.t - pond.castAt
            if e.state == .waitBite { pond.bobber = age < 2 || (2.3...4).contains(age) }
        })
        check(lines.contains("Шестерёнка потеряна: оценки 0.00, 0.00, 0.00 при пороге 0.70, золотистость 1.00, 1.00, 1.00 при пороге 0.12"), "оценки при потере: \(lines.first { $0.contains("потеряна") } ?? "нет")")
    }

    // Рамка на уменьшенной картинке стоит там же, где на полной.
    do {
        let pond = Pond(); pond.small = true; pond.biteAfterS = 5
        _ = fishPond(behavior: BehaviorConfig(), minutes: 0.5, pond: pond, previewS: 0.2)
        let boxes = pond.previews.filter { $0.frame.width == 5 }.compactMap(\.box)
        check(boxes.count > 5 && boxes[0] == (2, 2, 2, 2), "рамка на уменьшенной картинке: \(boxes.count), \(boxes.first.map { "\($0)" } ?? "нет")")
    }

    do {
        let pond = Pond(); pond.emptyAfterF = true
        let (_, lines) = fishPond(behavior: BehaviorConfig(), minutes: 1, pond: pond)
        check(!lines.contains { $0.contains("что-то поймано") } && lines.contains { $0.contains("улов не засчитан") }, "растянутое окно — не улов: \(lines.suffix(3))")
    }

    // «Стоп» во время сбоя снимка — это «вами», а не ошибка; «Пауза» ловлю не заканчивает.
    for pauses in [false, true] {
        let pond = Pond(); pond.biteAfterS = 60
        pond.onFail = { [weak pond] in pauses ? pond?.engine?.pause() : pond?.engine?.stopEngine() }
        pond.grabFailsAt = 5
        let (_, lines) = fishPond(behavior: BehaviorConfig(), minutes: 0.5, pond: pond)
        check(!lines.contains { $0.contains("Ошибка") } && (pauses ? lines.last?.contains("Остановлено") == false : lines.last == "Остановлено (вами)"),
              "\(pauses ? "пауза" : "стоп") во время сбоя снимка: \(lines.suffix(2))")
    }

    // 12. Сбой снимка или клавиши — ошибка и остановка, а не пойманная рыба.
    for at in [1.0, 2.0, 3.0, 5.0, 8.0] {
        let pond = Pond(); pond.grabFailsAt = at
        let (_, lines) = fishPond(behavior: BehaviorConfig(), minutes: 2, pond: pond)
        let broke = lines.firstIndex { $0.contains("Ошибка: снимка нет") }
        check(broke != nil && lines.last?.contains("Остановлено (ошибка)") == true, "сбой снимка на \(at) с: \(lines.suffix(2))")
    }
    do {
        let blind = Pond(); blind.blindAfterF = true
        let (_, said) = fishPond(behavior: BehaviorConfig(), minutes: 2, pond: blind)
        check(!said.contains { $0.contains("что-то поймано") } && said.contains { $0.contains("Ошибка: снимка нет") }, "без снимка рыба не засчитывается: \(said.suffix(3))")
        var game = GameConfig(); game.keypress = [Keypress(key: "3", everyMinutes: 1, castS: 6)]
        let pond = Pond(); pond.keyFails = "3"
        let (_, lines) = fishPond(behavior: BehaviorConfig(), minutes: 2, game: game, pond: pond)
        check(lines.contains { $0.contains("Ошибка: клавиша не нажалась") }, "сбой клавиши приманки: \(lines.suffix(2))")
    }

    if failures == 0 { log("ШАГ 6: ВСЕ ПРОВЕРКИ ПРОШЛИ"); return 0 }
    log("ШАГ 6: НЕ СОВПАЛО, провалов \(failures)")
    return 1
}
