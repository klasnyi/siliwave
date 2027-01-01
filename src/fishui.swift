// Страница «Ловля», живая картинка, график оценок, выбор окна и презентер —
// как gui/fish_page.py, gui/live_picture.py, gui/score_graph.py, gui/window_picker.py,
// gui/presenter.py, engine/thread.py.
import AppKit
import ScreenCaptureKit
import ApplicationServices

// MARK: - Презентер: события движка в строки журнала и слова окна

struct ScoreTrace {
    var t0: Double = 0
    var points: [(Double, [String: Double])] = []
    var threshold: Double? = nil
    var bite: (Double, String, Double)? = nil
    var timedOut = false
    var version = 0
}

struct FishView {
    var state: String
    var did: String
    var next: String
    var stats: String
    var preview: EnginePreview?
    var running: Bool
    var paused = false
    var newLines: [String] = []
    var trace = ScoreTrace()
}

let previewS: Double = 0.2

let stampFormatter: DateFormatter = {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "HH:mm:ss"
    return f
}()

func stamp(_ text: String) -> String { "\(stampFormatter.string(from: Date()))  \(text)" }

let digitsRE = try! NSRegularExpression(pattern: #"\d+"#)
func allDigits(_ s: String) -> [String] {
    let ns = s as NSString
    return digitsRE.matches(in: s, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range) }
}

// MARK: - Настоящие части движка

/// Синхронный вызов async-кода с фонового потока движка.
func runSync<T>(_ body: @escaping () async throws -> T) throws -> T {
    let sem = DispatchSemaphore(value: 0)
    var result: Result<T, Error>? = nil
    Task.detached {
        do { result = .success(try await body()) } catch { result = .failure(error) }
        sem.signal()
    }
    _ = sem.wait(timeout: .now() + 30)
    switch result {
    case .success(let v): return v
    case .failure(let e): throw e
    case nil: throw NSError(domain: "capture", code: 11, userInfo: [NSLocalizedDescriptionKey: "таймаут снимка"])
    }
}

final class RealMatcher: EngineMatcher {
    let template: IconTemplate
    let matchWidth: Int
    init(template: IconTemplate, matchWidth: Int) { self.template = template; self.matchWidth = matchWidth }
    func match(_ frame: CapturedFrame, region: Region?, fullWidth: Int?) -> IconMatch {
        iconMatch(frame.bgr, fw: frame.width, fh: frame.height, template: template, matchWidth: matchWidth,
                  region: region, fullWidth: fullWidth)
    }
}

func cropped(_ f: CapturedFrame, _ box: Box) -> CapturedFrame {
    let x0 = min(max(box.0, 0), f.width), y0 = min(max(box.1, 0), f.height)
    let w = min(box.2, f.width - x0), h = min(box.3, f.height - y0)
    var out = [UInt8]()
    out.reserveCapacity(w * h * 3)
    for y in y0..<(y0 + h) {
        let from: Int = (y * f.width + x0) * 3
        out += f.bgr[from..<(from + w * 3)]
    }
    return CapturedFrame(bgr: out, width: w, height: h)
}

/// Повторяет неудавшееся, пока есть смысл: окно игры на миг уходит с экрана, и macOS не даёт снимок.
func retried<T>(forS: Double = 5, pauseS: Double = 0.25, while worth: (Error) -> Bool, _ body: () throws -> T) throws -> T {
    let deadline = Date().addingTimeInterval(forS)
    while true {
        do { return try body() } catch {
            if !worth(error) { throw error }
            if Date() >= deadline {
                throw NSError(domain: "capture", code: 12, userInfo: [NSLocalizedDescriptionKey:
                    "macOS не даёт снимок окна игры (\(error.localizedDescription)); верните окно на экран и нажмите «Старт»"])
            }
            usleep(UInt32(pauseS * 1_000_000))
        }
    }
}
let noScreenAccessText = "macOS запрещает запись экрана для Siliwave: включите её в системных настройках «Конфиденциальность и безопасность» → «Запись экрана и системного звука», затем закройте и снова откройте программу"
func accessDenied(_ error: Error) -> Bool {
    let e = error as NSError
    return e.domain == SCStreamErrorDomain && e.code == SCStreamError.Code.userDeclined.rawValue
}

/// Захват как capture/__init__.py get_capturer: свои пиксели окна (SCScreenshotManager)
/// при «ловить, пока я в других окнах», иначе область экрана.
final class ScreenCapturer: EngineCapturer {
    let ownPixels: Bool
    private var win: WindowRef? = nil
    private var content: (list: SCShareableContent, at: Date)? = nil
    init(ownPixels: Bool) { self.ownPixels = ownPixels }
    func open(_ window: WindowRef) { win = window; content = nil }
    func close() { win = nil; content = nil }
    /// Ловлю остановили или поставили на паузу: ждать снимка незачем.
    var givenUp: () -> Bool = { false }
    func grab(_ box: Box?) throws -> CapturedFrame {
        guard let w = win else {
            throw NSError(domain: "capture", code: 10, userInfo: [NSLocalizedDescriptionKey: "окно закрыто"])
        }
        do {
            return try retried(while: { refreshedWindow(w) != nil && !accessDenied($0) && !givenUp() }) {
                // окно растянули: место в прежнем кадре больше ничего не значит, пустой кусок — шестерёнки не видно
                if box != nil, let now = refreshedWindow(w), (now.width, now.height) != (w.width, w.height) { return emptyFrame }
                return try take(w, box.map(Shot.piece) ?? .whole)
            }
        } catch { throw accessDenied(error) ? PlainError(noScreenAccessText) : error }
    }
    /// Картинка для показа: не вышла — покажем следующую, ловлю она не держит.
    func grabSmall(_ width: Int) throws -> CapturedFrame {
        guard let w = win else { throw PlainError("окно закрыто") }
        return try take(w, .small(width))
    }
    private func take(_ w: WindowRef, _ shot: Shot) throws -> CapturedFrame {
        let own = ownPixels
        if content.map({ Date().timeIntervalSince($0.at) > 2 }) ?? true { // окно могли передвинуть
            content = (try runSync { try await awaitValue { try await SCShareableContent.current } }, Date())
        }
        let list = content!.list
        do {
            return try runSync { own ? try await snapshotWindow(w, shot, content: list) : try await snapshotScreenRegion(w, shot, content: list) }
        } catch { content = nil; throw error }
    }
}

final class TapAudio: EngineAudio {
    let tap: ProcessTapSource
    init(tap: ProcessTapSource) { self.tap = tap }
    var sampleRate: Double { tap.sampleRate }
    func read(_ n: Int) -> [Float] { tap.read(n) }
    func clear() { tap.clear() }
}

/// Ввод как input/_quartz.py QuartzInputDevice: клавиши Quartz, фокус с задержкой 0.05 с.
final class QuartzInput: EngineInput {
    private var focusChecked = -Double.infinity
    private var focusPID: Int32? = nil
    func pressKey(_ key: String, holdS: Double) throws {
        let name = normalizeKey(key)
        guard let code = macKeycodes[name] else {
            throw NSError(domain: "input", code: 1, userInfo: [NSLocalizedDescriptionKey: "неподдерживаемая клавиша \(key)"])
        }
        guard AXIsProcessTrusted() else {
            throw NSError(domain: "input", code: 2, userInfo: [NSLocalizedDescriptionKey: "Универсальный доступ выключен для Siliwave: включите его в системных настройках"])
        }
        pressKeyCode(code, holdS: holdS)
    }
    func isGameFocused(_ window: WindowRef) -> Bool? {
        guard let pid = window.pid else { return nil }
        let now = Date.timeIntervalSinceReferenceDate
        if now - focusChecked >= 0.05 { focusChecked = now; focusPID = frontmostPID() }
        guard let front = focusPID else { return nil }
        return front == pid
    }
    func currentFocus() -> Any? { frontmostPID() }
    func focusWindow(_ window: WindowRef) { if let pid = window.pid { _ = activateApp(pid) } }
    func restoreFocus(_ token: Any?) { if let pid = token as? Int32 { _ = activateApp(pid) } }
}

func missingNames() -> [String] {
    var names: [String] = []
    if !CGPreflightScreenCaptureAccess() { names.append("Запись экрана") }
    if !AXIsProcessTrusted() { names.append("Универсальный доступ") }
    return names
}

/// Как engine/engine.py build_engine: настоящее окно, звук, клавиши, детектор, сопоставление.
func buildRealEngine(_ cfg: Config, window: WindowRef, previewS: Double, zone: Region,
                     knownGear: (Int, Double)?, input: EngineInput = QuartzInput()) throws -> FishingEngine {
    var problems: [String] = []
    if !CGPreflightScreenCaptureAccess() {
        CGRequestScreenCaptureAccess()
        problems.append(noScreenAccessText)
    }
    if !AXIsProcessTrusted() {
        problems.append("Универсальный доступ выключен для Siliwave: включите его в системных настройках «Конфиденциальность и безопасность» → «Универсальный доступ»")
    }
    if !problems.isEmpty {
        throw NSError(domain: "engine", code: 1, userInfo: [NSLocalizedDescriptionKey: problems.joined(separator: "; ")])
    }
    guard let pid = window.pid else {
        throw NSError(domain: "engine", code: 2, userInfo: [NSLocalizedDescriptionKey: "сначала выберите окно игры"])
    }
    guard let win = refreshedWindow(window) else { throw PlainError("окно «\(window.title)» закрыто; выберите окно заново") }
    let templates = try loadIconTemplates(asset("interact_icon"))
    let fingerprints = try buildAllFingerprints(asset("clips"))
    let detector: EngineDetector = BiteDetector(fingerprints: fingerprints,
                                threshold: Float(cfg.audio.biteThreshold), refractoryS: cfg.audio.refractoryS)
    let tap = ProcessTapSource(pid: pid)
    let capturer = ScreenCapturer(ownPixels: cfg.run.background)
    let engine = FishingEngine(cfg, win,
                         capturer: capturer,
                         input: input, audio: TapAudio(tap: tap), detector: detector,
                         matcherFactory: { size in RealMatcher(template: templateForSize(templates, size),
                                                              matchWidth: cfg.vision.matchWidth) },
                         refreshWindow: refreshedWindow,
                         sessionS: cfg.game.sessionMinutes > 0 ? Double(cfg.game.sessionMinutes) * 60 : nil,
                         previewS: previewS, zone: zone, knownGear: knownGear)
    capturer.givenUp = { [weak engine] in engine?.interrupted ?? true }
    return engine
}

// MARK: - Презентер

final class Presenter {
    var cfg: Config
    var gears: [String: (Int, Double)]
    var zone = fullRegion
    var input: EngineInput = QuartzInput() // проверка подставляет свою
    var skipKeyPresses = false
    var paused = false
    var state = "idle"
    var did = "Не запущено"
    var next = "Нажмите «Старт», когда персонаж стоит у воды"
    var stats = EngineStats().asLine
    var preview: EnginePreview? = nil
    private var beforePause: (String, String, String)? = nil
    var trace = ScoreTrace()
    private var failures: [String] = [] // почему не запустился
    private let logger = Logger()
    private var engine: FishingEngine? = nil
    private let finishLock = NSLock()
    private var finished = true
    var gamePid: Int32? = nil
    private var windowSize = ""
    let audioFollowsWindow = true // macOS 14.2+ слышит окно само; BlackHole не переносим

    var running: Bool {
        finishLock.lock(); defer { finishLock.unlock() }
        return engine != nil && !finished
    }

    init() throws {
        let (cfg, warnings) = try loadConfig()
        self.cfg = cfg
        logger.info("\(siliwaveName) \(appVersion)")
        for warning in warnings { logger.info(warning) }
        let prefs = loadPrefs()
        gears = prefs.gears
        if !prefs.zone.isEmpty {
            zone = Region(left: prefs.zone[0], top: prefs.zone[1], right: prefs.zone[2], bottom: prefs.zone[3])
        }
    }

    func reload() throws { cfg = try loadConfig().0 }

    func start(_ window: WindowRef) throws {
        if running { return }
        try reload()
        gamePid = window.pid
        windowSize = "\(window.width)x\(window.height)"
        let eng: FishingEngine
        do {
            eng = try buildRealEngine(cfg, window: window, previewS: previewS, zone: zone, knownGear: gears[windowSize], input: input)
        } catch {
            failures.append("Не удалось запустить: \(saidError(error))")
            return
        }
        eng.setSkipKeyPresses(skipKeyPresses)
        engine = eng
        finishLock.lock(); finished = false; finishLock.unlock()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            // подключение к звуку может ждать ответа человека на вопрос macOS: не на главном потоке
            do { try (eng.audio as? TapAudio)?.tap.open(); eng.run() } catch { eng.failed(error) }
            (eng.audio as? TapAudio)?.tap.close()
            self?.finishLock.lock(); self?.finished = true; self?.finishLock.unlock()
        }
        paused = false
        stats = EngineStats().asLine
        state = "idle"
        did = "Запущено"
        next = "Забрасываю леску"
    }

    func stop() { engine?.stopEngine() }

    func pause() {
        if running { engine?.pause(); paused = true }
    }

    func resume() {
        if running { engine?.resume() }
        paused = false
    }

    func setZone(_ z: Region) {
        zone = z
        engine?.setZone(z)
    }

    func setSkipKeyPresses(_ skip: Bool) {
        skipKeyPresses = skip
        engine?.setSkipKeyPresses(skip)
    }

    func shutdown() {
        guard let eng = engine else { return }
        eng.stopEngine()
        let deadline = Date().addingTimeInterval(3.0)
        while Date() < deadline {
            finishLock.lock(); let done = finished; finishLock.unlock()
            if done { break }
            usleep(20_000)
        }
        engine = nil
    }

    func poll() -> FishView {
        var lines: [String] = []
        if let eng = engine {
            finishLock.lock(); let done = finished; finishLock.unlock() // до разбора: последние слова не потеряются
            for e in eng.drainEvents() {
                if case let .scores(t, peaks, thr) = e {
                    trace.points.append((t, Dictionary(uniqueKeysWithValues: peaks.map { ($0, Double($1)) })))
                    trace.threshold = Double(thr)
                    trace.version += 1
                    continue
                }
                let text = describeEngineEvent(e)
                logger.debug(text)
                lines.append(stamp(text))
                apply(e)
            }
            if let newest = eng.peekPreview() { preview = newest }
            if done { engine = nil; paused = false }
        }
        if let p = preview, p.scan != nil, !running { preview?.scan = nil }
        for failure in failures { logger.info(failure); lines.append(stamp(failure)) }
        failures = []
        return FishView(state: state, did: did, next: next, stats: stats, preview: preview,
                        running: running, paused: paused && running, newLines: lines, trace: trace)
    }

    private func apply(_ e: EngineEvent) {
        switch e {
        case let .stateChanged(_, state, did, next):
            self.state = state.rawValue; self.did = did; self.next = next
        case let .iconFound(t, _, _, _):
            trace = ScoreTrace(t0: t, threshold: trace.threshold, version: trace.version + 1)
        case let .calibrated(_, size, score):
            // игра могла сменить размер после старта; движок следит за окном
            let key = engine.map { "\($0.window.width)x\($0.window.height)" } ?? windowSize
            gears[key] = (size, score)
        case let .biteHeard(t, clip, score):
            trace.bite = (t, clip, score)
            trace.version += 1
        case let .timeout(_, what, _, _):
            if what == "bite" { trace.timedOut = true; trace.version += 1 }
        case let .stats(_, s):
            stats = s.asLine
        case let .paused(_, reason, _):
            beforePause = (state, did, next)
            state = "paused"; did = "Пауза: \(reason)"; next = "Ожидание"
        case let .resumed(_, st):
            if let bp = beforePause, bp.0 == st.rawValue {
                state = bp.0; did = bp.1; next = bp.2
            } else {
                state = st.rawValue; did = "Продолжено"; next = "Продолжаю"
            }
            beforePause = nil
        case let .stopped(_, reason):
            state = "stopped"
            did = "Остановлено (\(reasonRU[reason] ?? reason))"
            next = "Простой"
        case let .error(_, message):
            did = "Ошибка: \(message)"
        default:
            break
        }
    }
}

// MARK: - Живая картинка с зоной поиска

let lpHandle: CGFloat = 12
let lpGrab: CGFloat = 14
let lpScanBar: CGFloat = 6

func clampD(_ v: Double, _ lo: Double, _ hi: Double) -> Double { min(max(v, lo), hi) }
extension BiteDetector: EngineDetector {}
extension Region: Equatable {
    static func == (l: Region, r: Region) -> Bool {
        l.left == r.left && l.top == r.top && l.right == r.right && l.bottom == r.bottom
    }
}

final class LivePictureView: NSView {
    var onZone: (Region) -> Void = { _ in }
    var onDrop: (Region) -> Void = { _ in }
    var area = fullRegion
    var preview: EnginePreview? = nil
    private var shot: NSImage? = nil
    private var shotKey = ""
    private var held: (String, Double, Double, Region)? = nil
    private var named = false

    func setup(onZone: @escaping (Region) -> Void, onDrop: @escaping (Region) -> Void, start: Region) -> LivePictureView {
        self.onZone = onZone
        self.onDrop = onDrop
        area = start
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel(tr("Окно игры глазами бота"))
        let what: NSTrackingArea.Options = [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect]
        addTrackingArea(NSTrackingArea(rect: .zero, options: what, owner: self, userInfo: nil))
        return self
    }

    func show(_ preview: EnginePreview?) {
        guard let preview else {
            if self.preview == nil { return }
            self.preview = nil
            needsDisplay = true
            return
        }
        if let old = self.preview, old.t == preview.t, old.scan == preview.scan { return } // ничего нового
        let key = frameKey(preview.frame)
        if key != shotKey {
            shot = picture(preview.frame)
            shotKey = key
        }
        self.preview = preview
        needsDisplay = true
    }

    private func frameKey(_ f: CapturedFrame) -> String {
        var sum = 0
        var i = 0
        while i < f.bgr.count { sum = sum &* 31 &+ Int(f.bgr[i]); i += 997 }
        return "\(f.width)x\(f.height):\(f.bgr.count):\(sum)"
    }

    override var isFlipped: Bool { true }

    func fit() -> (Int, Int, Int, Int) {
        let fw = preview?.frame.width ?? 16, fh = preview?.frame.height ?? 9
        return fitBox(fw: fw, fh: fh, cw: max(Int(bounds.width), 1), ch: max(Int(bounds.height), 1))
    }

    func fitBox(fw: Int, fh: Int, cw: Int, ch: Int) -> (Int, Int, Int, Int) {
        let scale = min(Double(cw) / Double(fw), Double(ch) / Double(fh))
        let w = max(1, Int((Double(fw) * scale).rounded()))
        let h = max(1, Int((Double(fh) * scale).rounded()))
        return ((cw - w) / 2, (ch - h) / 2, w, h)
    }

    override func draw(_ dirtyRect: NSRect) {
        let bounds = self.bounds
        NSBezierPath(roundedRect: bounds, xRadius: 10, yRadius: 10).addClip()
        NSColor.quaternarySystemFill.setFill()
        NSBezierPath.fill(bounds)
        if preview == nil {
            let words = styled(tr("Здесь появится картинка из игры"), 13, .secondaryLabelColor)
            drawText(words, x: bounds.width / 2, y: bounds.height / 2, across: 0.5, down: 0.5)
            let (x, y, w, h) = fit()
            drawZone(px: x, py: y, w: w, h: h)
            return
        }
        let (x, y, w, h) = fit()
        shot?.draw(in: NSRect(x: x, y: y, width: w, height: h), from: .zero,
                   operation: .sourceOver, fraction: 1.0, respectFlipped: true, hints: [:])
        drawZone(px: x, py: y, w: w, h: h)
        drawGear(px: x, py: y, w: w)
    }

    private func drawZone(px: Int, py: Int, w: Int, h: Int) {
        let (x0, y0, x1, y1) = area.toBox(w, h)
        let outer = NSRect(x: px + x0, y: py + y0, width: x1 - x0, height: y1 - y0)
        let r = outer.intersection(NSRect(x: px + 1, y: py + 1, width: w - 2, height: h - 2))
        guard !r.isEmpty else { return }
        NSColor.systemYellow.setStroke()
        let path = NSBezierPath(rect: r)
        path.lineWidth = 2
        path.stroke()
        let left = r.origin.x, top = r.origin.y
        let right = left + r.size.width, bottom = top + r.size.height
        NSColor.systemYellow.setFill()
        for cx in [left, right - lpHandle] {
            for cy in [top, bottom - lpHandle] {
                NSBezierPath.fill(NSRect(x: cx, y: cy, width: lpHandle, height: lpHandle))
            }
        }
        if let preview, preview.scan != nil {
            let a = left + lpHandle + 4
            let long = r.size.width - 2 * (lpHandle + 4)
            let at = bottom - lpScanBar - 2
            NSColor.systemGray.setFill()
            NSBezierPath.fill(NSRect(x: a, y: at, width: long, height: lpScanBar))
            NSColor.systemYellow.setFill()
            NSBezierPath.fill(NSRect(x: a, y: at, width: long * preview.scan!, height: lpScanBar))
            let words = styled(tr("Ищу шестерёнку в зоне: \(Int(preview.scan! * 100))%"), 11, .systemYellow)
            drawText(words, x: a, y: at - 4, across: 0, down: 1)
        }
        if area == fullRegion {
            hint(tr("Потяните за углы: оставьте место, куда падает поплавок"), r)
        } else if named {
            hint(tr("Зона поиска"), r)
        }
    }

    private func hint(_ words: String, _ zoneRect: NSRect) {
        let line = styled(words, 12, NSColor.white, .semibold)
        let size = line.size()
        let x = zoneRect.origin.x + zoneRect.size.width / 2
        let y = zoneRect.origin.y + 10
        NSColor.black.withAlphaComponent(0.6).setFill()
        let strip = NSRect(x: x - size.width / 2 - 8, y: y - 3, width: size.width + 16, height: size.height + 6)
        NSBezierPath(roundedRect: strip, xRadius: 6, yRadius: 6).fill()
        drawText(line, x: x, y: y, across: 0.5)
    }

    private func drawGear(px: Int, py: Int, w: Int) {
        guard let preview, let box = preview.box else { return }
        let k = Double(w) / Double(preview.frame.width)
        let x = Double(box.0) * k, y = Double(box.1) * k
        let bw = Double(box.2) * k, bh = Double(box.3) * k
        let score = preview.score
        let color: NSColor = score == nil ? .systemGreen : .systemOrange
        color.setStroke()
        let path = NSBezierPath(rect: NSRect(x: CGFloat(px) + x - 2, y: CGFloat(py) + y - 2, width: bw + 4, height: bh + 4))
        path.lineWidth = 2
        path.stroke()
        if let score {
            let words = styled(String(format: "%.2f", score), 11, color)
            drawText(words, x: CGFloat(px) + x - 2, y: CGFloat(py) + y - 5, across: 0, down: 1)
        }
    }

    private func at(_ event: NSEvent) -> (Double, Double) {
        let p = convert(event.locationInWindow, from: nil)
        let (x, y, w, h) = fit()
        return ((Double(p.x) - Double(x)) / Double(w), (Double(p.y) - Double(y)) / Double(h))
    }

    private func gripAt(_ event: NSEvent) -> String? {
        let (_, _, w, h) = fit()
        let (fx, fy) = at(event)
        return zoneGrip(area, fx: fx, fy: fy, rx: Double(lpGrab) / Double(w), ry: Double(lpGrab) / Double(h))
    }

    private func name(_ show: Bool) {
        if show != named { named = show; needsDisplay = true }
    }

    override func mouseMoved(with event: NSEvent) {
        let grip = gripAt(event)
        name(grip != nil)
        let cursor: NSCursor
        if grip == "move" { cursor = .openHand }
        else if grip != nil { cursor = .crosshair }
        else { cursor = .arrow }
        cursor.set()
    }

    override func mouseExited(with event: NSEvent) {
        name(false)
        NSCursor.arrow.set()
    }

    override func mouseDown(with event: NSEvent) {
        let grip = gripAt(event)
        if let grip {
            let (fx, fy) = at(event)
            held = (grip, fx, fy, area)
        } else { held = nil }
    }

    override func mouseUp(with event: NSEvent) {
        if let held, area != held.3 { onDrop(area) }
        self.held = nil
    }

    override func mouseDragged(with event: NSEvent) {
        guard let held else { return }
        let (grip, fx0, fy0, start) = held
        let (fx, fy) = at(event)
        if grip == "move" { area = zonePan(start, dfx: fx - fx0, dfy: fy - fy0) }
        else { area = zoneResize(start, corner: grip, fx: fx, fy: fy) }
        needsDisplay = true
        onZone(area)
    }

    func reset() {
        area = fullRegion
        needsDisplay = true
        onZone(fullRegion)
        onDrop(fullRegion)
    }
}

// MARK: - График оценок

let sgGap: CGFloat = 6
let sgLine: CGFloat = 15
let sgSwatch: CGFloat = 14
let sgSilent = -1.0

func clipColors() -> [String: NSColor] {
    let colors: [NSColor] = [.systemBlue, .systemOrange, .systemGreen, .systemPurple]
    return Dictionary(uniqueKeysWithValues: zip(clipNames, colors))
}

func sgLinePath(_ points: [(CGFloat, CGFloat)], color: NSColor, width: CGFloat = 1, dash: [CGFloat]? = nil) {
    guard points.count > 1 else { return }
    let path = NSBezierPath()
    path.move(to: NSPoint(x: points[0].0, y: points[0].1))
    for p in points.dropFirst() { path.line(to: NSPoint(x: p.0, y: p.1)) }
    path.lineWidth = width
    if let dash { path.setLineDash(dash, count: dash.count, phase: 0) }
    color.setStroke()
    path.stroke()
}

final class ScoreGraphView: NSView {
    var trace: ScoreTrace? = nil
    var span = 30.0
    private var key = ""
    private var pointer: CGFloat? = nil

    func setup() -> ScoreGraphView {
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel(tr("Насколько звук похож на всплеск"))
        let what: NSTrackingArea.Options = [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect]
        addTrackingArea(NSTrackingArea(rect: .zero, options: what, owner: self, userInfo: nil))
        return self
    }

    func show(_ trace: ScoreTrace, _ spanS: Double) {
        let newKey = "\(trace.version):\(max(spanS, 1.0))"
        if newKey != key {
            self.trace = trace
            span = max(spanS, 1.0)
            key = newKey
            needsDisplay = true
        }
    }

    override var isFlipped: Bool { true }

    override func mouseMoved(with event: NSEvent) {
        pointer = convert(event.locationInWindow, from: nil).x
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        pointer = nil
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let size = bounds.size
        let colors = clipColors()
        let muted = NSColor.secondaryLabelColor
        var x: CGFloat = 0
        for name in clipNames {
            sgLinePath([(x, sgLine / 2), (x + sgSwatch, sgLine / 2)], color: colors[name]!, width: 3)
            let words = styled(name)
            drawText(words, x: x + sgSwatch + sgGap, y: 0)
            x += sgSwatch + 3 * sgGap + words.size().width
        }
        let x0: CGFloat = 26, x1 = size.width - 14, y0: CGFloat = sgLine + 12, y1 = size.height - sgLine - sgGap
        if x1 - x0 < 120 || y1 - y0 < 40 { return }

        func at(_ t: Double, _ score: Double) -> (CGFloat, CGFloat) {
            return (x0 + (x1 - x0) * CGFloat(clampD(t / span, 0, 1)),
                    y1 - (y1 - y0) * CGFloat(clampD(score, 0, 1)))
        }

        for s in [0.0, 0.5, 1.0] {
            sgLinePath([at(0, s), at(span, s)], color: .separatorColor)
            drawText(styled(String(format: "%.1f", s), 10, muted), x: x0 - sgGap, y: at(0, s).1, across: 1, down: 0.5)
        }
        let step = span > 10 ? 5 : 1
        var t = 0
        while t <= Int(span) {
            drawText(styled(tr("\(t) с"), 10, muted), x: at(Double(t), 0).0, y: y1 + 4, across: 0.5)
            t += step
        }
        guard let trace, !trace.points.isEmpty else {
            let words = styled(tr("График появится, когда бот найдёт поплавок"), 12, muted)
            drawText(words, x: (x0 + x1) / 2, y: at(0, 0.75).1, across: 0.5, down: 0.5)
            return
        }
        for name in clipNames {
            let pts = trace.points.map { (at($0.0 - trace.t0, $0.1[name] ?? sgSilent).0, at($0.0 - trace.t0, $0.1[name] ?? sgSilent).1) }
            sgLinePath(pts, color: colors[name]!, width: 2)
        }
        if let threshold = trace.threshold {
            sgLinePath([at(0, threshold), at(span, threshold)], color: muted, width: 1, dash: [6, 4])
            let words = styled(tr("порог \(String(format: "%.2f", threshold))"), 10, muted)
            drawText(words, x: x1, y: at(0, threshold).1 - 2, across: 1, down: 1)
        }
        if let bite = trace.bite {
            let (t, clip, score) = bite
            let x = at(t - trace.t0, 0).0
            sgLinePath([(x, y0), (x, y1)], color: .labelColor, width: 1, dash: [2, 3])
            let right = x > (x0 + x1) / 2
            let words = styled(tr("поклёвка \(String(format: "%.2f", score)) \(clip)"), 11, nil, .semibold)
            drawText(words, x: right ? x - sgGap : x + sgGap, y: y0, across: right ? 1 : 0)
        } else if trace.timedOut {
            let words = styled(tr("всплеска не было \(fmtG(span)) с"), 11, muted)
            drawText(words, x: x1, y: y0, across: 1)
        }
        if let pointer, pointer >= x0 && pointer <= x1 {
            readout(trace: trace, at: at, colors: colors, x0: x0, x1: x1, y0: y0, y1: y1, pointer: pointer)
        }
    }

    private func readout(trace: ScoreTrace, at: (Double, Double) -> (CGFloat, CGFloat),
                         colors: [String: NSColor], x0: CGFloat, x1: CGFloat,
                         y0: CGFloat, y1: CGFloat, pointer: CGFloat) {
        let t = Double(pointer - x0) / Double(x1 - x0) * span
        let best = trace.points.min { abs($0.0 - trace.t0 - t) < abs($1.0 - trace.t0 - t) }!
        let x = at(best.0 - trace.t0, 0).0
        sgLinePath([(x, y0), (x, y1)], color: .secondaryLabelColor, width: 1, dash: [2, 2])
        var rows: [(NSAttributedString, NSColor?)] = [(styled(tr(String(format: "%.1f с", best.0 - trace.t0))), nil)]
        for (name, s) in best.1.sorted(by: { $0.value > $1.value }) {
            rows.append((styled("\(name)  \(String(format: "%.2f", max(s, 0)))"), colors[name]))
        }
        let w = sgSwatch + 3 * sgGap + rows.map { $0.0.size().width }.max()!
        let left = x + sgGap + w <= x1 ? x + sgGap : x - sgGap - w
        let card = NSRect(x: left, y: y0, width: w, height: 2 * sgGap + sgLine * CGFloat(rows.count))
        NSColor.windowBackgroundColor.setFill()
        NSBezierPath(roundedRect: card, xRadius: 6, yRadius: 6).fill()
        for (i, row) in rows.enumerated() {
            let y = y0 + sgGap + sgLine * CGFloat(i)
            if let color = row.1 {
                sgLinePath([(left + sgGap, y + sgLine / 2), (left + sgGap + sgSwatch, y + sgLine / 2)], color: color, width: 3)
            }
            drawText(row.0, x: left + 2 * sgGap + sgSwatch, y: y)
        }
    }
}

// MARK: - Выбор окна

struct WindowChoice { var window: WindowRef; var app: String; var guess: Bool }

func appOfWindow(_ w: WindowRef) -> String {
    guard let pid = w.pid, let app = NSRunningApplication(processIdentifier: pid) else { return "" }
    return app.localizedName ?? ""
}

func bestTitleMatch(_ windows: [WindowRef], _ sub: String) -> WindowRef? {
    let wanted = sub.lowercased()
    let found = windows.filter { $0.title.lowercased().contains(wanted) }
    func key(_ w: WindowRef) -> (Bool, Int) {
        (w.title.trimmingCharacters(in: .whitespaces).lowercased() == wanted, w.width * w.height)
    }
    func less(_ a: (Bool, Int), _ b: (Bool, Int)) -> Bool { a.0 != b.0 ? a.0 : a.1 < b.1 }
    return found.max(by: { less(key($0), key($1)) })
}

func windowChoices() -> [WindowChoice] {
    let windows = listWindows()
    let guess = bestTitleMatch(windows, "World of Warcraft")
    var ordered: [WindowRef] = []
    if let g = guess { ordered.append(g) }
    ordered += windows.filter { w in w.handle != guess?.handle }
        .sorted { $0.width * $0.height > $1.width * $1.height }
    return ordered.map { WindowChoice(window: $0, app: appOfWindow($0),
                                      guess: guess != nil && $0.handle == guess!.handle) }
}

let thumbW: CGFloat = 160, thumbH: CGFloat = 90

final class PickRow: NSView {
    var choose: () -> Void = {}
    var take: () -> Void = {}
    override func mouseDown(with event: NSEvent) {
        choose()
        if event.clickCount == 2 { take() }
    }
}

final class WindowPicker {
    let panel: NSPanel
    private var found: [WindowChoice] = []
    private var selected = 0
    private var generation = 0
    private var radios: [ActionButton] = []
    private var thumbs: [NSImageView] = []
    private var onDone: ((WindowRef?) -> Void)?
    private var parent: NSWindow?

    init(parent: NSWindow, onDone: @escaping (WindowRef?) -> Void) {
        self.onDone = onDone
        self.parent = parent
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 620, height: 520),
                        styleMask: [.titled], backing: .buffered, defer: true)
        refresh()
        parent.beginSheet(panel)
    }

    func refresh() {
        generation += 1
        selected = 0
        radios = []
        thumbs = []
        found = windowChoices()
        let again = makeButton(tr("Обновить"), { [weak self] in self?.refresh() }, "arrow.clockwise")
        let cancel = makeButton(tr("Отмена"), { [weak self] in self?.finish(nil) })
        cancel.keyEquivalent = "\u{1b}"
        let use = primary(makeButton(tr("Выбрать"), { [weak self] in self?.use() }))
        use.isEnabled = !found.isEmpty
        var body: [NSView]
        if !found.isEmpty {
            body = [box(found.enumerated().map { row($0.offset, $0.element) })]
        } else {
            body = [warning(tr("Окон не видно. Запустите игру и нажмите «Обновить»."))]
        }
        let title = heading(tr("Где игра?"), tr("Выберите окно World of Warcraft."))
        let view = makePage([title] + body, [again], [cancel, use])
        view.frame = NSRect(x: 0, y: 0, width: 620, height: 520)
        panel.contentView = view
        if !found.isEmpty {
            choose(0)
            let gen = generation
            let list = found
            Task { @MainActor [weak self] in
                for (i, choice) in list.enumerated() {
                    guard self?.generation == gen else { return }
                    var small = choice.window // картинка в списке маленькая, полный размер не нужен
                    small.width = Int(thumbW) * 2
                    small.height = max(1, choice.window.height * small.width / max(1, choice.window.width))
                    let shot = try? await snapshotWindow(small)
                    self?.putSnapshot(gen, i, shot)
                }
            }
        }
    }

    private func row(_ i: Int, _ choice: WindowChoice) -> NSView {
        let w = choice.window
        let thumb = NSImageView()
        thumb.imageScaling = .scaleProportionallyUpOrDown
        thumb.widthAnchor.constraint(equalToConstant: thumbW).isActive = true
        thumb.heightAnchor.constraint(equalToConstant: thumbH).isActive = true
        var aboutParts: [String] = []
        if !choice.app.isEmpty { aboutParts.append(choice.app) }
        aboutParts.append("\(w.width)×\(w.height)")
        var lines: [NSView] = [label(w.title, 13, .medium), label(aboutParts.joined(separator: " · "), 12, .regular, .secondaryLabelColor)]
        if choice.guess { lines.append(label(tr("Похоже на игру"), 12, .medium, .systemGreen)) }
        let dot = radio(w.title) { [weak self] in self?.choose(i) }
        radios.append(dot)
        thumbs.append(thumb)
        let holder = PickRow()
        holder.choose = { [weak self] in self?.choose(i) }
        holder.take = { [weak self] in self?.use() }
        pin(makeRow([dot, thumb, makeColumn(lines, 2)], 12), holder)
        return holder
    }

    private func choose(_ i: Int) {
        selected = i
        for (n, dot) in radios.enumerated() { dot.state = n == i ? .on : .off }
    }

    private func putSnapshot(_ gen: Int, _ i: Int, _ shot: CapturedFrame?) {
        guard generation == gen, i < thumbs.count, let shot else { return }
        thumbs[i].image = picture(shot)
    }

    private func use() {
        if !found.isEmpty { finish(found[selected].window) }
    }

    private func finish(_ picked: WindowRef?) {
        generation += 1
        parent?.endSheet(panel)
        panel.orderOut(nil)
        let done = onDone
        onDone = nil
        done?(picked)
    }
}

// MARK: - Страница «Ловля»

let fishCatchWidth: CGFloat = 230
let fishStateNames: [String: (String, String)] = [
    "casting": ("Забрасывает", "Ищу поплавок на воде"),
    "waitBite": ("Ждёт поклёвку", "Поплавок найден, слушаю всплеск"),
    "interact": ("Вытаскивает", "Забираю добычу"),
    "paused": ("На паузе", ""),
    "stopped": ("Ловля закончена", ""),
]
let fishTroubles = ["Не удалось запустить: ", "Ошибка: "]

final class FishPageController {
    let p: Presenter
    private weak var window: NSWindow?
    private let prepare: () -> Void
    private(set) var picker: WindowPicker? = nil
    private var toggleKey = ""
    private var ready = true
    private(set) var mainRun: () -> Void = {} // что сейчас делает главная кнопка
    let dot = symbol("circle.fill", 12, .systemGray)
    let stateLabel = label("", 22, .bold)
    let aboutLabel = label("", 13, .regular, .secondaryLabelColor)
    let startButton: ActionButton
    let stopButton: ActionButton
    let trouble = text("", 13, .labelColor)
    let fixButton: ActionButton
    let troubleCard: NSBox
    let picture: LivePictureView
    let graph: ScoreGraphView
    let logBox: LogBox
    let wholeButton: ActionButton
    let skipCheck: ActionButton
    let which: NSSegmentedControl
    let view: NSView
    private var caughtLabel: NSTextField!
    private var castsLabel: NSTextField!
    private var facts: [NSTextField] = []

    init(p: Presenter, window: NSWindow, view: FishView, log: [String], prepare: @escaping () -> Void) {
        weak var holder: FishPageController?
        let startButton = makeButton("", { holder?.mainRun() })
        primary(startButton)
        let stopButton = makeButton(tr("Стоп"), { holder?.p.stop() }, "stop.fill")
        let fixButton = makeButton(tr("К подготовке"), prepare)
        let troubleCard = box([makeRow([symbol("exclamationmark.triangle.fill", 16, .systemOrange), trouble, fixButton])],
                              NSColor.systemOrange.withAlphaComponent(0.12))
        let picture = LivePictureView().setup(onZone: { holder?.p.setZone($0) },
                                              onDrop: { holder?.keepZone($0) }, start: p.zone)
        let graph = ScoreGraphView().setup()
        let logBox = LogBox(lines: log.map { tr($0) })
        logBox.view.isHidden = true
        let wholeButton = makeButton(tr("Искать везде"), { holder?.picture.reset() })
        wholeButton.isHidden = p.zone == fullRegion
        let skipCheck = checkbox(tr("Пока без приманок и еды"), p.skipKeyPresses,
                                 { holder?.p.setSkipKeyPresses($0) })
        let which = segments([tr("Звук"), tr("Журнал")], 0, { holder?.showDetails($0) }, tr("Подробности"))

        let details = sideBySide(graph, spacer(), 0)
        pin(logBox.view, details)
        details.heightAnchor.constraint(greaterThanOrEqualToConstant: 130).isActive = true
        let grey = NSColor.secondaryLabelColor
        let caughtLabel = label("0", 44, .bold)
        let castsLabel = label("", 13, .regular, grey)
        let facts: [NSTextField] = (0..<4).map { _ in label("", 13, .medium) }
        let names = [tr("В час"), tr("Поклёвок"), tr("Упущено"), tr("Время")]
        let total = makeColumn([section(tr("Поймано")), caughtLabel, castsLabel], 0)
        total.distribution = .fill // иначе после смены размера окна подписи уезжают вверх из карточки
        let card = box([total] +
                       zip(names, facts).map { name, fact in
                           makeRow([label(name, 13, .regular, grey), spacer(), keepSize(fact)])
                       })
        let middle = sideBySide(picture, makeColumn([card]), fishCatchWidth)
        let shape = picture.heightAnchor.constraint(equalTo: picture.widthAnchor, multiplier: 9.0 / 16.0)
        shape.priority = NSLayoutConstraint.Priority(400) // уступает размеру, данному окну
        shape.isActive = true
        let note = text(tr("Бот ищет поплавок только внутри жёлтой рамки: чем она меньше, тем быстрее. Рамка запоминается. Камеру в игре не двигайте. Прямо из игры: ⌥⌘P – пауза, ⌥⌘S – стоп."), 12)
        let top = makeRow([makeColumn([makeRow([dot, stateLabel], 8), aboutLabel], 3), stopButton, startButton])
        let page = fillPage([top, troubleCard, middle, makeRow([note, wholeButton], 16),
                             makeRow([which, spacer(), skipCheck]), details])

        self.p = p
        self.window = window
        self.prepare = prepare
        self.startButton = startButton
        self.stopButton = stopButton
        self.fixButton = fixButton
        self.troubleCard = troubleCard
        self.picture = picture
        self.graph = graph
        self.logBox = logBox
        self.wholeButton = wholeButton
        self.skipCheck = skipCheck
        self.which = which
        self.view = page
        self.caughtLabel = caughtLabel
        self.castsLabel = castsLabel
        self.facts = facts
        holder = self
        check()
        var initial = view
        initial.newLines = []
        render(initial)
    }

    private func keepZone(_ z: Region) {
        let whole = z == fullRegion
        try? changePrefs { $0.zone = whole ? [] : [z.left, z.top, z.right, z.bottom] }
        wholeButton.isHidden = whole
    }

    private func showDetails(_ i: Int) {
        graph.isHidden = i != 0
        logBox.view.isHidden = i != 1
    }

    @discardableResult
    func check() -> Bool {
        let names = missingNames()
        ready = names.isEmpty
        let words = names.isEmpty ? "" : tr("Не хватает: ") + names.map(tr).joined(separator: ", ")
        setTrouble(words, fixable: true)
        skipCheck.isHidden = p.cfg.game.keypress.isEmpty
        return ready
    }

    private func setTrouble(_ words: String, fixable: Bool = false) {
        trouble.stringValue = words
        fixButton.isHidden = !fixable
        troubleCard.isHidden = words.isEmpty
    }

    func startTapped() {
        if picker != nil { return }
        if !check() { prepare(); return }
        guard let window else { return }
        picker = WindowPicker(parent: window, onDone: { [weak self] win in
            guard let self else { return }
            self.picker = nil
            guard let win else { return }
            do { try self.p.start(win) } catch { self.setTrouble(tr(saidError(error))) }
        })
    }

    private func showToggle(_ view: FishView) {
        let key: String, words: String, sign: String, run: () -> Void
        if !view.running {
            key = "idle"; words = "Старт"; sign = "play.fill"; run = { [weak self] in self?.startTapped() }
        } else if view.paused {
            key = "paused"; words = "Продолжить"; sign = "play.fill"; run = { [weak self] in self?.p.resume() }
        } else {
            key = "running"; words = "Пауза"; sign = "pause.fill"; run = { [weak self] in self?.p.pause() }
        }
        if key != toggleKey {
            toggleKey = key
            mainRun = run
            startButton.title = tr(words)
            startButton.image = symbolImage(sign)
            startButton.imagePosition = stopButton.imagePosition
            stopButton.isHidden = !view.running
        }
    }

    private func words(_ view: FishView) -> (String, String) {
        if !view.running && view.state != "stopped" {
            if ready { return ("Можно ловить", "Встаньте у воды и нажмите «Старт»") }
            return ("Пока не готово", "Осталось закончить подготовку")
        }
        let (name, about) = fishStateNames[view.state] ?? ("Между забросами", "")
        var about2 = about
        if view.did.hasPrefix("Ошибка: ") {
            about2 = view.did
        } else if about2.isEmpty {
            about2 = (view.state == "paused" || view.state == "stopped") ? view.did : view.next
        }
        return (name, about2)
    }

    func render(_ view: FishView) {
        let color: NSColor
        if view.state == "paused" { color = .systemOrange }
        else { color = view.running ? .systemGreen : .systemGray }
        dot.contentTintColor = color
        let (name, about) = words(view)
        stateLabel.stringValue = tr(name)
        aboutLabel.stringValue = tr(about)
        counts(view.stats)
        showToggle(view)
        picture.show(view.preview)
        graph.show(view.trace, p.cfg.run.castTimeoutS)
        logBox.add(view.newLines.map { tr($0) })
        for line in view.newLines {
            guard let r = line.range(of: "  ") else { continue }
            let words = String(line[r.upperBound...])
            if fishTroubles.contains(where: { words.hasPrefix($0) }) {
                setTrouble(tr(words))
            }
        }
    }

    private func counts(_ stats: String) {
        let digits = allDigits(stats).compactMap { Int($0) }
        guard digits.count >= 6 else { return }
        let casts = digits[0], caught = digits[1], missed = digits[2], bites = digits[3]
        let minutes = digits[digits.count - 2], seconds = digits[digits.count - 1]
        caughtLabel.stringValue = String(caught)
        castsLabel.stringValue = tr("забросов: \(casts)")
        let time = minutes * 60 + seconds
        let perHour = time >= 300 ? String(Int((Double(caught) * 3600 / Double(time)).rounded())) : "—"
        let values = [perHour, String(bites), String(missed), String(format: "%02d:%02d", minutes, seconds)]
        for (l, v) in zip(facts, values) { l.stringValue = v }
    }
}
