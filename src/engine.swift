// Движок ловли как engine/engine.py: один step() за проход, всё внедряется (окно, звук,
// клавиатура, детектор, сопоставление, часы, сон, случайность). События — как engine/events.py,
// описания — как gui/presenter.py describe.
import Foundation

enum EngineState: String { case idle, casting, waitBite, interact, paused, stopped }

struct EnginePreview {
    var t: Double
    var frame: CapturedFrame
    var box: (Int, Int, Int, Int)?  // x, y, w, h в пикселях кадра
    var score: Double?
    var scan: Double?
}

struct EngineStats {
    var casts = 0
    var catches = 0
    var misses = 0
    var bitesHeard = 0
    var elapsedS = 0.0
    var asLine: String {
        let m = Int(elapsedS) / 60, s = Int(elapsedS) % 60
        return String(format: "забросов %d, поймано %d, упущено %d, поклёвок %d, %02d:%02d",
                      casts, catches, misses, bitesHeard, m, s)
    }
}

func EState(_ t: Double, _ s: EngineState, _ did: String, _ next: String) -> EngineEvent { .stateChanged(t: t, state: s, did: did, next: next) }
func EIconFound(_ t: Double, _ score: Double, _ x: Int, _ y: Int) -> EngineEvent { .iconFound(t: t, score: score, x: x, y: y) }
func ECalibrated(_ t: Double, _ size: Int, _ score: Double) -> EngineEvent { .calibrated(t: t, size: size, score: score) }
func EIconLost(_ t: Double, _ detail: String) -> EngineEvent { .iconLost(t: t, detail: detail) }
func EBiteHeard(_ t: Double, _ clip: String, _ score: Double) -> EngineEvent { .biteHeard(t: t, clip: clip, score: score) }
func EKeyPressed(_ t: Double, _ key: String, _ why: String) -> EngineEvent { .keyPressed(t: t, key: key, why: why) }
func ECaught(_ t: Double) -> EngineEvent { .caught(t: t) }
func ETimeout(_ t: Double, _ what: String, _ after: Double, _ detail: String) -> EngineEvent { .timeout(t: t, what: what, afterS: after, detail: detail) }
func EListening(_ t: Double, _ clip: String, _ score: Double, _ thr: Double) -> EngineEvent { .listening(t: t, bestClip: clip, bestScore: score, threshold: thr) }
func EScores(_ t: Double, _ peaks: [String: Double], _ thr: Double) -> EngineEvent { .scores(t: t, peaks: peaks, threshold: thr) }
func EPaused(_ t: Double, _ reason: String, _ byUser: Bool) -> EngineEvent { .paused(t: t, reason: reason, byUser: byUser) }
func EResumed(_ t: Double, _ s: EngineState) -> EngineEvent { .resumed(t: t, state: s) }
func EStats(_ t: Double, _ s: EngineStats) -> EngineEvent { .stats(t: t, s: s) }
func EError(_ t: Double, _ msg: String) -> EngineEvent { .error(t: t, message: msg) }
func EStopped(_ t: Double, _ reason: String) -> EngineEvent { .stopped(t: t, reason: reason) }

enum EngineEvent {
    case stateChanged(t: Double, state: EngineState, did: String, next: String)
    case iconFound(t: Double, score: Double, x: Int, y: Int)
    case calibrated(t: Double, size: Int, score: Double)
    case iconLost(t: Double, detail: String)
    case biteHeard(t: Double, clip: String, score: Double)
    case keyPressed(t: Double, key: String, why: String)
    case caught(t: Double)
    case timeout(t: Double, what: String, afterS: Double, detail: String)
    case listening(t: Double, bestClip: String, bestScore: Double, threshold: Double)
    case scores(t: Double, peaks: [String: Double], threshold: Double)
    case paused(t: Double, reason: String, byUser: Bool)
    case resumed(t: Double, state: EngineState)
    case stats(t: Double, s: EngineStats)
    case error(t: Double, message: String)
    case stopped(t: Double, reason: String)
}

let reasonRU = ["user": "вами", "session limit": "вышло время ловли", "error": "ошибка"]

/// fmtG: Python %g без нулей на конце.
func fmtG(_ v: Double) -> String {
    if v == v.rounded() && abs(v) < 1e6 { return String(Int(v)) }
    return String(v)
}

func describeEngineEvent(_ e: EngineEvent) -> String {
    switch e {
    case let .stateChanged(_, _, did, next): return "\(did). \(next)."
    case let .iconFound(_, score, x, y): return String(format: "Иконка-шестерёнка найдена в (%d, %d), оценка %.2f", x, y, score)
    case let .calibrated(_, size, score): return String(format: "Измерен размер шестерёнки: %d пикс (оценка %.2f)", size, score)
    case let .iconLost(_, detail): return "Шестерёнка потеряна: \(detail)"
    case let .biteHeard(_, clip, score): return String(format: "Слышу всплеск (%.2f, %@)", score, clip)
    case let .keyPressed(_, key, why):
        switch why {
        case "cast": return "Нажата \(key) для заброса"
        case "jump": return "Нажата \(key): прыжок"
        case "quit": return "Нажата \(key) для выхода из игры"
        case "renew": return "Нажата \(key): обновление баффа или приманки"
        default: return "Нажата \(key) для взаимодействия"
        }
    case .caught: return "Поплавок исчез — что-то поймано"
    case let .timeout(_, what, afterS, detail):
        let s = fmtG(afterS)
        switch what {
        case "icon":
            return detail.isEmpty ? "Нет иконки-шестерёнки за \(s) с; забрасываю заново"
                                  : "Нет иконки-шестерёнки за \(s) с: \(detail); забрасываю заново"
        case "bite":
            return detail.isEmpty ? "Нет всплеска за \(s) с; забрасываю заново"
                                  : "Нет всплеска за \(s) с: \(detail); забрасываю заново"
        default: return "Поплавок не исчез за \(s) с после Interact; забрасываю заново"
        }
    case let .listening(_, bestClip, bestScore, threshold):
        let which = bestClip.isEmpty ? "" : " (\(bestClip))"
        return String(format: "Лучшее совпадение пока %.2f%@; порог %.2f", max(bestScore, 0.0), which, threshold)
    case .scores: return "Оценки"
    case let .paused(_, reason, byUser):
        return byUser ? "Пауза; нажмите «Продолжить», чтобы рыбачить дальше" : "Пауза: \(reason)"
    case .resumed: return "Продолжено"
    case let .stats(_, s): return s.asLine
    case let .error(_, message): return "Ошибка: \(message)"
    case let .stopped(_, reason): return "Остановлено (\(reasonRU[reason] ?? reason))"
    }
}

// Случайность с зерном, как random.Random(7) в проверках: splitmix64.
struct SeededRNG {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> Double {
        state = state &+ 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        z = z ^ (z >> 31)
        return Double(z >> 11) * (1.0 / 9007199254740992.0)
    }
    mutating func uniform(_ a: Double, _ b: Double) -> Double { a + (b - a) * next() }
}

// Внедряемые colaborator'ы как в engine.py.
typealias Box = (Int, Int, Int, Int) // x0, y0, w, h

protocol EngineCapturer: AnyObject {
    func open(_ window: WindowRef)
    func close()
    func grab(_ box: Box?) throws -> CapturedFrame
    func grabSmall(_ width: Int) throws -> CapturedFrame // весь кадр, уменьшенный, для показа
}

extension EngineCapturer {
    func grabSmall(_ width: Int) throws -> CapturedFrame { try grab(nil) }
}

protocol EngineInput: AnyObject {
    func pressKey(_ key: String, holdS: Double) throws
    func isGameFocused(_ window: WindowRef) -> Bool? // nil = неизвестно
    func currentFocus() -> Any?
    func focusWindow(_ window: WindowRef)
    func restoreFocus(_ token: Any?)
    func close()
}
extension EngineInput { func close() {} }

protocol EngineAudio: AnyObject {
    var sampleRate: Double { get }
    func read(_ n: Int) -> [Float]
    func clear()
}

protocol EngineDetector: AnyObject {
    func feed(_ samples: [Float]) -> [BiteEvent]
    func reset()
    var bestHeard: (name: String, score: Float) { get }
    var threshold: Float { get }
    func takePeaks() -> [String: Float]
}

protocol EngineMatcher: AnyObject {
    func match(_ frame: CapturedFrame, region: Region?, fullWidth: Int?) -> IconMatch
}

/// Ритм ловли как engine/behavior.py.
final class EngineBehavior {
    let cfg: BehaviorConfig
    let keyHoldMs: Int
    var rng: SeededRNG
    private var nextBreak: Double? = nil
    init(cfg: BehaviorConfig, keyHoldMs: Int, rng: SeededRNG) {
        self.cfg = cfg; self.keyHoldMs = keyHoldMs; self.rng = rng
    }
    func start(_ now: Double) { scheduleBreak(now) }
    func holdS() -> Double {
        let jitter = cfg.keyHoldJitterMs
        if jitter <= 0 { return Double(keyHoldMs) / 1000.0 }
        return (Double(keyHoldMs) + rng.uniform(Double(-jitter), Double(jitter))) / 1000.0
    }
    func reactionS() -> Double {
        let lo = cfg.reactionMinMs, hi = cfg.reactionMaxMs
        if hi <= 0 { return 0.0 }
        return rng.uniform(Double(lo), Double(hi)) / 1000.0
    }
    func skipBite() -> Bool { chance(cfg.skipBiteChance) }
    func jump() -> Bool { chance(cfg.jumpChance) }
    func breakS(_ now: Double) -> Double {
        if nextBreak == nil || now < nextBreak! { return 0.0 }
        let rest = rng.uniform(cfg.breakMinMinutes, cfg.breakMaxMinutes) * 60.0
        scheduleBreak(now + rest)
        return rest
    }
    private func scheduleBreak(_ after: Double) {
        let lo = cfg.breakEveryMinMinutes, hi = cfg.breakEveryMaxMinutes
        nextBreak = hi <= 0 ? nil : after + rng.uniform(lo, hi) * 60.0
    }
    private func chance(_ p: Double) -> Bool { p > 0 && rng.next() < p }
}

let userPauseText = "вы поставили на паузу; бот ничего не нажимает, пока вы не нажмёте «Продолжить»"
let unheardText = "игра молчит; проверьте звук в ней и доступ в системных настройках «Конфиденциальность и безопасность» → «Запись экрана и системного звука»"
let previewWidth = 1280
let audioBlock = 1024
let audioMaxS = 2.0
let statsEveryS = 10.0
let listenEveryS = 2.0
let scoresEveryS = 0.1
let sleepSliceS = 0.1
let tickS = 0.02
let resweepAfterTimeouts = 2
let jumpLandingS = (1.0, 1.5)
let quitWaitS = 30.0
let measureAfterS = 1.5
let focusWaitS = 1.0
let quitTries = 3
let iconThresholdDefault: Float = 0.75
/// Найденную шестерёнку держим мягче, чем ищем новую: на волне оценка проседает до 0,78, у исчезнувшей 0,59 (журнал 01.01.2027).
let iconKeepThreshold: Float = 0.70

typealias CalibrateFn = (CapturedFrame, Int, Region, ((Double, IconMatch?) -> Void)?) -> Calibration

final class FishingEngine {
    let cfg: Config
    var window: WindowRef
    let capturer: EngineCapturer
    let input: EngineInput
    let audio: EngineAudio
    let detector: EngineDetector
    var matcher: EngineMatcher?
    let matcherFactory: (Int) -> EngineMatcher
    let calibrate: CalibrateFn
    let refreshWindow: ((WindowRef) -> WindowRef?)?
    let clock: () -> Double
    let sleep: (Double) -> Void
    var rng: SeededRNG
    let behavior: EngineBehavior
    let sessionS: Double
    let boxIntervalS: Double
    let lostAfter: Int
    var zone: Region
    var skipKeyPresses = false
    var preview: EnginePreview? = nil
    let previewS: Double

    private var threshold: Float
    private var search: IconSearch?
    private var sweeping = true
    private var onTrust: Bool
    private var unproven: Bool
    private var askedFocus = false
    private var borrowed = false
    private var focusToken: Any? = nil
    private var beforeCast: CapturedFrame? = nil
    private var resumeState: EngineState = .idle
    private var tCast = 0.0
    private var tInteract = 0.0
    private var iconXY: (Int, Int)? = nil
    private var iconSize = 0
    private var iconFrame = (w: 0, h: 0) // снимок бывает меньше окна: окно частью за краем экрана
    private var misses = 0
    private var nothingToSee = false
    private var missed: [IconMatch] = [] // что было видно в этих промахах, для журнала
    private var lastBoxGrab = -Double.infinity
    private var lastAudio: Double? = nil
    private var audioFrames = 0
    private var lastStats = 0.0
    private var lastListen = 0.0
    private var lastScoresSent = 0.0
    private var bestHeard: (clip: String, score: Double) = ("", -1.0)
    private var renewedAt: [Double?]
    private var iconTimeouts = 0
    private var scanEndedAfter = 0.0
    private var scanInTime = false
    private var measureNote = ""
    private var candidate: IconMatch? = nil
    private var lastPreview = -Double.infinity
    private var toldPaused = false

    var events: [EngineEvent] = []
    var state: EngineState = .idle
    var stats = EngineStats()
    private var started: Double? = nil
    private var stop = false
    private var userPaused = false

    init(_ cfg: Config, _ window: WindowRef, capturer: EngineCapturer, input: EngineInput,
         audio: EngineAudio, detector: EngineDetector,
         matcher: EngineMatcher? = nil,
         matcherFactory: ((Int) -> EngineMatcher)? = nil,
         calibrate: CalibrateFn? = nil,
         refreshWindow: ((WindowRef) -> WindowRef?)? = nil,
         clock: @escaping () -> Double = { Date.timeIntervalSinceReferenceDate },
         sleep: @escaping (Double) -> Void = { usleep(UInt32($0 * 1_000_000)) },
         rng: SeededRNG = SeededRNG(seed: 7),
         sessionS: Double? = nil, boxIntervalS: Double = 0.25, lostAfter: Int = 3,
         previewS: Double = 0.0, zone: Region = fullRegion, knownGear: (Int, Double)? = nil) {
        self.cfg = cfg; self.window = window
        self.capturer = capturer; self.input = input; self.audio = audio; self.detector = detector
        self.matcher = matcher
        self.matcherFactory = matcherFactory ?? { _ in matcher! }
        self.calibrate = calibrate ?? FishingEngine.realCalibrate
        self.refreshWindow = refreshWindow
        self.clock = clock; self.sleep = sleep; self.rng = rng
        self.behavior = EngineBehavior(cfg: cfg.behavior, keyHoldMs: cfg.run.keyHoldMs, rng: rng)
        self.sessionS = sessionS ?? Double(cfg.game.sessionMinutes) * 60.0
        self.boxIntervalS = boxIntervalS
        self.lostAfter = lostAfter
        self.zone = zone
        self.previewS = previewS
        self.threshold = iconThresholdDefault
        self.matcher = matcher
        self.onTrust = knownGear != nil
        self.unproven = self.onTrust
        if let m = matcher { search = IconSearch(matcher: m, threshold: threshold) }
        sweeping = true
        if let (size, score) = knownGear {
            self.matcher = self.matcherFactory(size)
            threshold = Calibration(iconSizePx: size, score: Float(score), x: 0, y: 0, gold: 0, prominence: 0).suggestedThreshold()
            search = IconSearch(matcher: self.matcher!, threshold: threshold)
            sweeping = false
        }
        self.renewedAt = Array(repeating: nil, count: cfg.game.keypress.count)
    }

    static let realCalibrate: CalibrateFn = { frame, matchWidth, zone, progress in
        let templates = (try? loadIconTemplates(asset("interact_icon"))) ?? []
        return calibrateIconScale(frame.bgr, fw: frame.width, fh: frame.height, templates: templates, zone: zone, matchWidth: matchWidth, progress: progress)
    }

    /// Не запустился: сказать почему и закончить.
    func failed(_ error: Error) {
        emit(EError(t(), saidError(error)))
        _finish("error")
    }

    func stopEngine() { stop = true }
    var interrupted: Bool { stop || userPaused }
    func pause() { userPaused = true }
    func resume() { userPaused = false }
    func setZone(_ z: Region) { zone = z }
    func setSkipKeyPresses(_ skip: Bool) { skipKeyPresses = skip }

    func run() {
        capturer.open(window)
        while state != .stopped { step() }
        capturer.close()
        input.close()
    }

    func step() {
        if state == .stopped { return }
        let now = clock()
        if started == nil { started = now; lastAudio = now; behavior.start(now) }
        if stop { _finish("user"); return }
        if userPaused { _handsOff(now); return }
        if toldPaused {
            toldPaused = false
            state = resumeState
            emit(EResumed(t(), state))
        }
        let busy = state == .casting || state == .waitBite || state == .interact
        if _timeUp() && !(cfg.game.quitKey.isEmpty || busy) {
            _quitGame()
            _finish(stop ? "user" : "session limit")
            return
        }
        do { try _step(now) } catch {
            if interrupted { return } // «Стоп» и «Пауза» важнее сбоя, следующий шаг их выполнит
            emit(EError(t(), saidError(error)))
            _finish("error")
        }
    }

    private func _step(_ now: Double) throws {
        if state != .casting { _maybePreview(now) }
        let background = cfg.run.background
        if !askedFocus {
            askedFocus = true
            _borrowFocus()
            if !background { borrowed = false }
        }
        let focused = input.isGameFocused(window)
        if focused == false && (!background || state == .paused) {
            _pause(state)
            _drainAudio(now)
            sleep(sleepSliceS)
            return
        }
        if state == .paused {
            state = resumeState
            emit(EResumed(t(), state))
        }
        let chunks = _drainAudio(now)
        var bites: [BiteEvent] = []
        if state == .waitBite {
            for chunk in chunks { bites += detector.feed(chunk) }
            _noteScores()
            _sendScores(now, flush: !bites.isEmpty)
        }
        if state == .idle {
            if !_readyToPress() { _pause(.idle); return }
            try _cast(now)
        } else if state == .casting {
            try _acquire(now)
        } else if state == .waitBite {
            try _waitBite(now, bites)
        } else if state == .interact {
            try _afterInteract(now)
        }
        _maybeStats(now)
        sleep(tickS)
    }

    private func _handsOff(_ now: Double) {
        _maybePreview(now)
        _returnFocus()
        iconXY = nil; candidate = nil
        resumeState = .idle
        if !toldPaused {
            toldPaused = true
            state = .paused
            emit(EPaused(t(), userPauseText, true))
        }
        _drainAudio(now)
        sleep(sleepSliceS)
    }

    private func _gameInFront() -> Bool { input.isGameFocused(window) != false }

    private func _readyToPress() -> Bool {
        cfg.run.background ? _borrowFocus() : _gameInFront()
    }

    private func _pause(_ resume: EngineState) {
        if state == .paused { return }
        resumeState = resume
        state = .paused
        emit(EPaused(t(), "\(window.title) не в фокусе; кликните в игру", false))
    }

    private func _borrowFocus() -> Bool {
        if _gameInFront() { return true }
        let token = input.currentFocus()
        input.focusWindow(window)
        let deadline = clock() + focusWaitS
        while !_gameInFront() {
            if stop || clock() >= deadline { return false }
            sleep(tickS)
        }
        if !borrowed { borrowed = true; focusToken = token }
        return true
    }

    private func _returnFocus() {
        if borrowed {
            borrowed = false
            if input.isGameFocused(window) == true { input.restoreFocus(focusToken) }
        }
    }

    private func _followWindow() {
        guard let refreshWindow else { return }
        guard let found = refreshWindow(window) else { return }
        let old = window
        window = found
        if (found.width, found.height) != (old.width, old.height) { search = nil } // прежний размер шестерёнки нашёл бы постороннее: измерить заново
        if (found.left, found.top, found.width, found.height, found.handle) != (old.left, old.top, old.width, old.height, old.handle) {
            capturer.close()
            capturer.open(found)
        }
    }

    private func _cast(_ now: Double) throws {
        if let (i, kp) = _dueKeypress(now) { try _renew(i, kp); return }
        _followWindow()
        if behavior.jump() {
            try _press(cfg.behavior.jumpKey, "jump")
            _wait(rng.uniform(jumpLandingS.0, jumpLandingS.1))
            if stop || userPaused || input.isGameFocused(window) == false { return }
        }
        let now = clock()
        let key = cfg.game.castKey
        audio.clear()
        let measuring = sweeping || search == nil || unproven
        beforeCast = try (measuring ? capturer.grab(nil) : nil)
        try _press(key, "cast")
        _returnFocus()
        stats.casts += 1
        stats.elapsedS = elapsed()
        tCast = now
        candidate = nil; scanEndedAfter = 0; scanInTime = false; measureNote = ""
        search?.reset()
        _change(.casting, "Нажата клавиша \(key) для заброса",
                "Ищу иконку-шестерёнку над поплавком до \(fmtG(cfg.run.iconTimeoutS)) с")
    }

    private func _acquire(_ now: Double) throws {
        let frame = try capturer.grab(nil)
        iconFrame = (frame.width, frame.height)
        _maybePreview(now, frame)
        let zone = self.zone
        if let search {
            let (_, m) = search.step(frame, zone)
            var taken = m.accepted(threshold)
            if taken && unproven {
                let found = Calibration(iconSizePx: m.size, score: m.score, x: m.x, y: m.y, gold: m.gold, prominence: 0)
                if _wasThereBeforeCast(found) { taken = false; sweeping = true }
                else { unproven = false; beforeCast = nil }
            }
            if taken {
                iconTimeouts = 0; sweeping = false
                _found(frame, m)
                return
            }
            _noteCandidate(m)
        }
        let landed = now - tCast >= measureAfterS
        if landed && (sweeping || search == nil) {
            let cal = calibrate(frame, cfg.vision.matchWidth, zone, { done, best in
                if let best { self._noteCandidate(best) }
                self._maybePreview(self.clock(), frame, done)
            })
            let ended = clock()
            scanEndedAfter = max(scanEndedAfter, ended - tCast)
            if ended - tCast <= cfg.run.iconTimeoutS { scanInTime = true }
            let m = IconMatch(score: cal.score, gold: cal.gold, x: cal.x, y: cal.y, size: cal.iconSizePx)
            if cal.valid && !_wasThereBeforeCast(cal) {
                _useCalibration(cal)
                iconTimeouts = 0
                _found(frame, m)
                return
            }
            _noteCandidate(m)
            if cal.score > 0 {
                let what = String(format: "лучшее измерение (%d пикс, оценка %.2f)", cal.iconSizePx, Double(cal.score))
                measureNote = cal.valid ? "\(what) уже было на экране до заброса"
                                        : "\(what) отклонено: \(cal.shortfall())"
            }
        }
        if now - tCast > cfg.run.iconTimeoutS {
            var notes = [measureNote]
            if scanEndedAfter > 0 && !scanInTime {
                notes.append(String(format: "размер шестерёнки определился только через %.1f с после заброса, а отведено %@ с; уменьшите зону поиска",
                                    scanEndedAfter, fmtG(cfg.run.iconTimeoutS)))
            }
            let detail = notes.filter { !$0.isEmpty }.joined(separator: "; ")
            emit(ETimeout(t(), "icon", cfg.run.iconTimeoutS, detail))
            iconTimeouts += 1
            if onTrust || iconTimeouts >= resweepAfterTimeouts { sweeping = true }
            _miss(detail.isEmpty ? "Нет иконки-шестерёнки над поплавком" : "Нет иконки-шестерёнки: \(detail)")
        }
    }

    private func _noteCandidate(_ m: IconMatch?) {
        if let m, m.score > 0 { candidate = m }
    }

    private func _wasThereBeforeCast(_ cal: Calibration) -> Bool {
        guard let before = beforeCast else { return false }
        let region = Region.around(cal.x, cal.y, before.width, before.height, margin: 0.10)
        let m = matcherFactory(cal.iconSizePx).match(before, region: region, fullWidth: nil)
        let near = max(abs(m.x - cal.x), abs(m.y - cal.y)) <= cal.iconSizePx
        return near && m.accepted(cal.suggestedThreshold())
    }

    private func _useCalibration(_ cal: Calibration) {
        matcher = matcherFactory(cal.iconSizePx)
        threshold = cal.suggestedThreshold()
        search = IconSearch(matcher: matcher!, threshold: threshold)
        sweeping = false; onTrust = false; unproven = false
        beforeCast = nil
        emit(ECalibrated(t(), cal.iconSizePx, Double(cal.score)))
    }

    private func _found(_ frame: CapturedFrame, _ m: IconMatch) {
        iconXY = (m.x, m.y)
        iconSize = m.size
        misses = 0; missed = []
        lastBoxGrab = clock()
        emit(EIconFound(t(), Double(m.score), m.x, m.y))
        lastPreview = -Double.infinity
        _maybePreview(clock(), frame)
        detector.reset()
        bestHeard = ("", -1.0)
        lastListen = clock(); lastScoresSent = clock()
        _change(.waitBite, "Иконка-шестерёнка найдена в (\(m.x), \(m.y))",
                "Жду всплеск; нажму \(cfg.game.interactKey), когда услышу")
    }

    private func _waitBite(_ now: Double, _ bites: [BiteEvent]) throws {
        if !bites.isEmpty {
            let bite = bites[0]
            stats.bitesHeard += 1
            stats.elapsedS = elapsed()
            emit(EBiteHeard(t(), bite.clip, Double(bite.score)))
            if behavior.skipBite() { _miss("Эта поклёвка пропущена намеренно"); return }
            _wait(behavior.reactionS())
            if stop || userPaused { return }
            if !_readyToPress() { _pause(.waitBite); return }
            let key = cfg.game.interactKey
            try _press(key, "bite")
            tInteract = clock()
            lastBoxGrab = -Double.infinity
            _change(.interact, String(format: "Слышу всплеск (%.2f), нажата %@", Double(bite.score), key),
                    "Жду, пока поплавок исчезнет: дальше сработает Auto Loot")
            return
        }
        let seen = try _track(now)
        if seen == false && misses >= lostAfter {
            let scores = missed.map { String(format: "%.2f", Double($0.score)) }.joined(separator: ", ")
            let golds = missed.map { String(format: "%.2f", Double($0.gold)) }.joined(separator: ", ")
            emit(EIconLost(t(), String(format: "оценки %@ при пороге %.2f, золотистость %@ при пороге %.2f", scores, Double(min(threshold, iconKeepThreshold)), golds, Double(goldMin))))
            _miss("Шестерёнка потеряна из виду")
            return
        }
        if now - tCast > cfg.run.castTimeoutS {
            let (clip, score) = bestHeard
            let detail = clip.isEmpty ? unheardText : String(format: "лучшее совпадение %.2f (%@)", score, clip)
            emit(ETimeout(t(), "bite", cfg.run.castTimeoutS, detail))
            _miss("Всплеска не слышно")
        }
    }

    private func _afterInteract(_ now: Double) throws {
        let seen = try _track(now)
        if seen == false && nothingToSee { // окно растянули или увели за край: про поплавок ничего не известно
            _miss("Окно игры изменилось, улов не засчитан")
            return
        }
        if seen == false {
            stats.catches += 1
            stats.elapsedS = elapsed()
            emit(ECaught(t()))
            _pauseThenIdle("Что-то поймано; поплавок исчез")
            return
        }
        if now - tInteract > cfg.run.lootTimeoutS {
            emit(ETimeout(t(), "loot", cfg.run.lootTimeoutS, ""))
            _miss("Поплавок не исчез после Interact")
        }
    }

    private func _dueKeypress(_ now: Double) -> (Int, Keypress)? {
        if skipKeyPresses { return nil }
        for (i, kp) in cfg.game.keypress.enumerated() {
            let last = renewedAt[i]
            if last == nil || now - last! >= kp.everyMinutes * 60.0 { return (i, kp) }
        }
        return nil
    }

    private func _renew(_ i: Int, _ kp: Keypress) throws {
        try _press(kp.key, "renew")
        _change(.idle, "Нажата \(kp.key): обновляю бафф или приманку",
                "Заброс через \(fmtG(kp.castS)) с; обновление каждые \(fmtG(kp.everyMinutes)) мин")
        _wait(kp.castS)
        renewedAt[i] = clock()
    }

    private func _track(_ now: Double) throws -> Bool? {
        if now - lastBoxGrab < boxIntervalS || iconXY == nil { return nil }
        lastBoxGrab = now
        let (x, y) = iconXY!
        let (w, h) = iconFrame
        let (x0, y0, x1, y1) = Region.around(x, y, w, h, margin: 0.10).toBox(w, h)
        let crop = try capturer.grab((x0, y0, x1 - x0, y1 - y0))
        nothingToSee = crop.width == 0
        let m = matcher!.match(crop, region: nil, fullWidth: w)
        if m.accepted(min(threshold, iconKeepThreshold)) {
            iconXY = (x0 + m.x, y0 + m.y)
            misses = 0; missed = []
            return true
        }
        misses += 1; missed.append(m)
        return false
    }

    private func _timeUp() -> Bool {
        sessionS != 0 && elapsed() >= sessionS
    }

    private func _quitGame() {
        let key = cfg.game.quitKey
        if key.isEmpty { return }
        do {
            for _ in 0..<quitTries {
                if !_readyToPress() {
                    emit(EError(t(), "время вышло, но игра не в фокусе; оставил её работать"))
                    return
                }
                try _press(key, "quit")
                guard let refreshWindow else { return }
                _change(.idle, "Время вышло; нажата \(key) для выхода из игры",
                        "Жду закрытия игры до \(fmtG(quitWaitS)) с")
                if _waitGameToClose() {
                    borrowed = false
                    _change(.idle, "Игра закрылась", "Останавливаюсь")
                    return
                }
                if stop { return }
            }
            emit(EError(t(), "клавиша \(key) нажата \(quitTries) раза, но игра всё ещё открыта; проверьте, стоит ли /quit-макрос на этой клавише"))
        } catch {
            emit(EError(t(), "не удалось закрыть игру: \(saidError(error))"))
        }
    }

    private func _waitGameToClose() -> Bool {
        let deadline = clock() + quitWaitS
        while !stop {
            if refreshWindow?(window) == nil { return true }
            if clock() >= deadline { return false }
            _wait(1.0)
        }
        return false
    }

    private func _press(_ key: String, _ why: String) throws {
        try input.pressKey(key, holdS: behavior.holdS())
        emit(EKeyPressed(t(), key, why))
    }

    private func _miss(_ did: String) {
        stats.misses += 1
        stats.elapsedS = elapsed()
        _pauseThenIdle(did)
    }

    private func _pauseThenIdle(_ did: String) {
        let pause = rng.uniform(cfg.run.pauseMinS, cfg.run.pauseMaxS)
        var rest = behavior.breakS(clock())
        if rest > 0 && sessionS != 0 { rest = min(rest, max(0.0, sessionS - elapsed())) }
        let nxt: String
        if _timeUp() { nxt = cfg.game.quitKey.isEmpty ? "Время вышло" : "Время вышло; закрываю игру" }
        else if rest > 0 { nxt = String(format: "Перерыв %.1f мин, потом новый заброс", rest / 60.0) }
        else { nxt = String(format: "Заброс через %.1f с", pause) }
        _change(.idle, did, nxt)
        iconXY = nil; candidate = nil
        if rest > 0 { _returnFocus() }
        _wait(rest + pause)
    }

    private func _wait(_ seconds: Double) {
        var remaining = seconds
        while remaining > 0 && !(stop || userPaused) {
            let step = min(sleepSliceS, remaining)
            sleep(step)
            remaining -= step
            _maybePreview(clock())
        }
    }

    private func _maybePreview(_ now: Double, _ frame: CapturedFrame? = nil, _ scan: Double? = nil) {
        if previewS == 0 || now - lastPreview < previewS { return }
        lastPreview = now
        var f = frame
        if f == nil {
            guard let grabbed = try? capturer.grabSmall(previewWidth) else { return }
            f = grabbed
        }
        var fr = f!
        let taken = frame == nil && iconFrame.w > 0 ? Double(fr.width) / Double(iconFrame.w) : 1.0 // уже уменьшен при съёмке
        var scale = min(1.0, Double(previewWidth) / Double(max(1, fr.width)))
        if scale < 1.0 && fr.width > 0 {
            let dw = max(1, Int((Double(fr.width) * scale).rounded(.toNearestOrEven)))
            let dh = max(1, Int((Double(fr.height) * scale).rounded(.toNearestOrEven)))
            fr = CapturedFrame(bgr: resizeAreaBgr(fr.bgr, srcW: fr.width, srcH: fr.height, dstW: dw, dstH: dh), width: dw, height: dh)
        }
        scale *= taken // место шестерёнки — в пикселях полного кадра
        var box: (Int, Int, Int, Int)? = nil
        var score: Double? = nil
        var x = 0, y = 0, side = 0
        if let (ix, iy) = iconXY { x = ix; y = iy; side = iconSize }
        else if let c = candidate { x = c.x; y = c.y; side = c.size; score = Double(c.score) }
        if side > 0 {
            side = max(2, Int((Double(side) * scale).rounded(.toNearestOrEven)))
            box = (max(0, Int((Double(x) * scale - Double(side) / 2).rounded(.toNearestOrEven))),
                   max(0, Int((Double(y) * scale - Double(side) / 2).rounded(.toNearestOrEven))),
                   side, side)
        }
        let newPreview = EnginePreview(t: t(), frame: fr, box: box, score: score, scan: scan)
        previewLock.lock(); preview = newPreview; previewLock.unlock()
    }

    private func _drainAudio(_ now: Double) -> [[Float]] {
        let rate = audio.sampleRate
        let last = lastAudio ?? now
        var n = Int((now - last) * rate)
        n = max(audioBlock, min(n, Int(audioMaxS * rate)))
        lastAudio = now
        let samples = audio.read(n)
        audioFrames += samples.count
        return [samples]
    }

    private func _change(_ state: EngineState, _ did: String, _ next: String) {
        self.state = state
        emit(EState(t(), state, did, next))
        _emitStats()
    }

    private func _noteScores() {
        let best = detector.bestHeard
        if Double(best.score) > bestHeard.score { bestHeard = (best.name, Double(best.score)) }
    }

    private func _biteThreshold() -> Double { Double(detector.threshold) }

    private func _sendScores(_ now: Double, flush: Bool) {
        if !flush && now - lastScoresSent < scoresEveryS { return }
        lastScoresSent = now
        emit(EScores(t(), detector.takePeaks().mapValues { Double($0) }, _biteThreshold()))
    }

    private func _maybeStats(_ now: Double) {
        if state != .waitBite { return }
        if now - lastListen >= listenEveryS {
            lastListen = now
            emit(EListening(t(), bestHeard.clip, bestHeard.score, _biteThreshold()))
        }
        if now - lastStats >= statsEveryS { _emitStats() }
    }

    private func _emitStats() {
        lastStats = clock()
        stats.elapsedS = elapsed()
        emit(EStats(t(), stats))
    }

    private func _finish(_ reason: String) {
        if state == .stopped { return }
        _returnFocus()
        _emitStats()
        state = .stopped
        emit(EStopped(t(), reason))
    }

    private let eventsLock = NSLock()
    private let previewLock = NSLock()
    private func emit(_ e: EngineEvent) { eventsLock.lock(); events.append(e); eventsLock.unlock() }
    /// Забрать все события и очистить: забирает главный поток, двигает движок.
    func drainEvents() -> [EngineEvent] {
        eventsLock.lock(); defer { eventsLock.unlock() }
        let out = events
        events.removeAll(keepingCapacity: true)
        return out
    }
    /// Последний снимок для живой картинки: пишет движок, читает окно.
    func peekPreview() -> EnginePreview? {
        previewLock.lock(); defer { previewLock.unlock() }
        return preview
    }
    private func elapsed() -> Double { started == nil ? 0.0 : clock() - started! }
    private func t() -> Double { elapsed() }
}
