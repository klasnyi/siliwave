// Проверка оболочки: перевод, файлы настроек и вида, картинка, слова ошибок, страницы на двух
// языках. ./checks shell; ./checks region — снимок экрана под окном.
import AppKit

func cyrillicLeft(_ v: NSView) -> [String] {
    var words: [String] = []
    if let f = v as? NSTextField { words.append(f.stringValue) }
    if let p = v as? NSPopUpButton { words += p.itemTitles } else if let b = v as? NSButton { words.append(b.title) }
    if let s = v as? NSSegmentedControl { words += (0..<s.segmentCount).compactMap { s.label(forSegment: $0) } }
    words.append(v.accessibilityLabel() ?? "")
    return words.filter { hasCyrillic($0) && $0 != "Русский" } + v.subviews.flatMap(cyrillicLeft)
}

func allViews<T: NSView>(_ v: NSView, _ kind: T.Type) -> [T] {
    (v as? T).map { [$0] } ?? [] + v.subviews.flatMap { allViews($0, kind) }
}

func runShellCheck() -> Int32 {
    var failures = 0
    func check(_ ok: Bool, _ what: String) {
        print(ok ? "ок: \(what)" : "НЕ СОВПАЛО: \(what)")
        if !ok { failures += 1 }
    }
    let home = URL(fileURLWithPath: "build/tmp/shell-\(getpid())").path
    setenv("WOWFISH_HOME", home, 1)
    defer { try? FileManager.default.removeItem(atPath: home) }

    // 1. Перевод: каждый шаблон со своими значениями даёт английскую строку целиком.
    setLanguage("en")
    var bad: [String] = []
    for (ru, en) in english {
        var said = ru, wanted = en
        for m in fieldRE.matches(in: ru, range: NSRange(location: 0, length: (ru as NSString).length)) {
            let name = (ru as NSString).substring(with: m.range)
            said = said.replacingOccurrences(of: name, with: "7"); wanted = wanted.replacingOccurrences(of: name, with: "7")
        }
        if tr(said) != wanted { bad.append("\(said) → \(tr(said))") }
    }
    check(bad.isEmpty, "все \(english.count) строк переводятся \(bad.prefix(5))")
    check(tr("Не сохранено: пусто — не число") == "Not saved: empty — not a number" || !hasCyrillic(tr("Не сохранено: пусто — не число")), "ошибка внутри ошибки: \(tr("Не сохранено: пусто — не число"))")

    // Сбой снимка: короткий переживаем, долгий называем, закрытое окно не ждём.
    var tries = 0
    func flaky(_ failures: Int) throws -> Int { tries += 1; if tries <= failures { throw NSError(domain: "x", code: 1) }; return tries }
    check((try? retried(forS: 1, pauseS: 0.01, while: { _ in true }) { try flaky(3) }) == 4, "короткий сбой снимка не останавливает ловлю")
    tries = 0
    do { _ = try retried(forS: 0.05, pauseS: 0.01, while: { _ in true }) { tries += 1; throw PlainError("why") }; check(false, "долгий сбой снимка должен быть ошибкой") }
    catch { check(tries > 1 && saidError(error).contains("(why); верните окно") && !hasCyrillic(tr(saidError(error))), "долгий сбой снимка назван словами: \(tr(saidError(error)))") }
    tries = 0
    check((try? retried(while: { _ in false }) { try flaky(.max) }) == nil && tries == 1, "закрытое окно не ждём")
    check(accessDenied(NSError(domain: "com.apple.ScreenCaptureKit.SCStreamErrorDomain", code: -3801)) && !accessDenied(NSError(domain: "com.apple.ScreenCaptureKit.SCStreamErrorDomain", code: -3811)), "отозванный доступ узнаётся")

    // Кусок снимка: от целых точек, с отрезанными краями, внутри кадра.
    let odd = shotPlan(.piece((1201, 701, 719, 441)), width: 3600, height: 2338, scale: 2)
    check(odd.area == CGRect(x: 592, y: 336, width: 368, height: 235) && odd.w == 736 && odd.h == 470 && odd.trim! == (17, 29, 719, 441), "кусок с нечётного места \(odd)")
    let edge = shotPlan(.piece((3500, 2300, 720, 468)), width: 3600, height: 2338, scale: 2)
    check(edge.area == CGRect(x: 1744, y: 1136, width: 56, height: 33) && edge.trim! == (12, 28, 100, 38), "кусок у края кадра \(edge)")
    let off = shotPlan(.piece((0, 0, 1400, 940)), width: 1400, height: 940, scale: 2, corner: CGPoint(x: 51, y: 83))
    check(off.area == CGRect(x: -3, y: -3, width: 703, height: 473) && off.trim! == (6, 6, 1400, 940), "окно не с ровного места \(off)")
    check(shotPlan(.small(1280), width: 3600, height: 2338, scale: 2).h == 831 && shotPlan(.small(1280), width: 900, height: 600, scale: 1).w == 900, "уменьшенный снимок")
    let lost = describeEngineEvent(EIconLost(0, "оценки 0.78, 0.70, 0.65 при пороге 0.81, золотистость 0.20, 0.10, 0.05 при пороге 0.12"))
    check(!hasCyrillic(tr(lost)), "потеря шестерёнки по-английски: \(tr(lost))")

    // 2. Настройки: формы записи TOML, которые пишут 0.2 и человек.
    func read(_ text: String) -> Result<Config, Error> {
        try? text.write(to: configFileURL(), atomically: true, encoding: .utf8)
        return Result { try loadConfig().0 }
    }
    let forms = [
        "[[game.keypress]]\nkey = \"3\"\nevery_minutes = 10\ncast_s = 6\n\n[[game.keypress]]\nkey = \"4\"\nevery_minutes = 5.5\ncast_s = 11\n\n[run]\nbackground = true\n",
        "[game]\ncast_key = \"2\" # комментарий\nkeypress = [\n    { key = \"3\", every_minutes = 10.0, cast_s = 6.0 }, # приманка\n    { key = \"4\", every_minutes = 5.5, cast_s = 11.0 },\n]\n\n[run]\nbackground = true\n",
    ]
    for (i, form) in forms.enumerated() {
        let cfg = try? read(form).get()
        check(cfg?.game.keypress.map(\.key) == ["3", "4"] && cfg?.run.background == true, "приманки читаются, форма \(i + 1)")
    }
    check((try? read(forms[1].replacingOccurrences(of: "\n", with: "\r\n")).get())?.game.keypress.count == 2, "файл с переводами строк Windows")
    if case .failure(let e) = read("[game]\ncast_key = \"1\"\ninteract_key = \"f\n") {
        check(saidError(e).contains("строка 3") && !saidError(e).contains("ConfigError"), "место ошибки названо: \(saidError(e))")
    } else { check(false, "незакрытая строка должна быть ошибкой") }
    var slash = Config(); slash.game.castKey = "\\"; slash.game.quitKey = "'"
    for _ in 0..<3 { try? saveConfig(slash); slash = (try? loadConfig().0) ?? Config() }
    check(slash.game.castKey == "\\" && slash.game.quitKey == "'", "клавиши \\ и ' не портятся при записи")
    try? Data([0xFF, 0xFE, 0x00]).write(to: configFileURL())
    check({ do { _ = try loadConfig(); return false } catch { return error is ConfigError } }(), "нечитаемый файл — вопрос, а не падение")
    try? FileManager.default.removeItem(at: configFileURL())

    // 3. Вид: смена одного не стирает остального.
    try? savePrefs(Prefs())
    try? changePrefs { $0.gears = ["3024x1890": (42, 0.9)] }
    try? changePrefs { $0.language = "en" }
    try? changePrefs { $0.appearance = "light" }
    let kept = loadPrefs()
    check(kept.language == "en" && kept.appearance == "light" && kept.gears["3024x1890"]?.0 == 42, "настройки вида не затирают друг друга")

    // 4. Слова ошибок.
    check(saidError(AudioTapError(message: "игра ещё не играла звук")) == "игра ещё не играла звук", "ошибка звука словами")
    check(saidError(NSError(domain: "x", code: 1, userInfo: [NSLocalizedDescriptionKey: "окно закрыто"])) == "окно закрыто", "ошибка снимка словами")

    // 5. Живая картинка: красное остаётся красным.
    let red = CapturedFrame(bgr: Array(repeating: [10, 20, 250], count: 64).flatMap { $0 }, width: 8, height: 8)
    let pixel = picture(red)?.tiffRepresentation.flatMap(NSBitmapImageRep.init)?.colorAt(x: 4, y: 4)
    check((pixel?.redComponent ?? 0) > 0.9 && (pixel?.blueComponent ?? 1) < 0.2, "цвета живой картинки")

    // Снимок: вырезка, пустой кадр, та же шестерёнка в вырезке и во всём кадре.
    let wide = try! loadPngRgba("checks/samples/поплавок_большой_кадр.png")
    let frame = CapturedFrame(bgr: toBgr(wide), width: wide.width, height: wide.height)
    let sized = RealMatcher(template: templateForSize(try! loadIconTemplates(asset("interact_icon")), 58), matchWidth: 1920)
    let all = sized.match(frame, region: nil, fullWidth: nil)
    let part = sized.match(cropped(frame, (1300, 700, 500, 400)), region: nil, fullWidth: frame.width)
    check(abs(1300 + part.x - all.x) <= 2 && abs(700 + part.y - all.y) <= 2 && abs(part.score - all.score) < 0.001,
          "вырезка находит то же: \(all.x),\(all.y) \(all.score) и \(1300 + part.x),\(700 + part.y) \(part.score)")
    let none = calibrateIconScale([], fw: 0, fh: 0, templates: [], zone: fullRegion)
    check(!none.valid && sized.match(CapturedFrame(bgr: [], width: 0, height: 0), region: nil, fullWidth: nil).score == noMatch, "пустой снимок не роняет программу")
    check(refreshedWindow(WindowRef(title: "", pid: nil, left: 0, top: 0, width: 1, height: 1, handle: 0x7FFFFFF0, scale: 1)) == nil, "закрытое окно узнаётся")
    if let w = listWindowsQuartz().first { check(refreshedWindow(w)?.width == w.width, "окно находится по номеру") }
    let old = try? read("[game]\nlure_key = \"3\"\nlure_minutes = 5\n\n[run]\nlure_cast_s = 7\n").get()
    check(old?.game.keypress.first.map { $0.key == "3" && $0.everyMinutes == 5 && $0.castS == 7 } == true, "приманка из старого файла переносится")
    if case .failure = read("[[game.keypress]]\nkey = \"3\"\nevery_minutes = \"15\"\n") {} else { check(false, "число в кавычках должно быть ошибкой") }
    try? FileManager.default.removeItem(at: configFileURL())

    func info(_ pid: Int, _ alpha: Double, _ side: Double) -> [String: Any] {
        [kCGWindowLayer as String: 0, kCGWindowAlpha as String: alpha, kCGWindowOwnerPID as String: pid,
         kCGWindowBounds as String: ["X": 0.0, "Y": 0.0, "Width": side, "Height": side]]
    }
    check(frontmostPID([info(1, 0, 500), info(2, 1, 0), info(3, 1, 500)]) == 3, "невидимые окна не считаются передними")
    // Игра на весь экран: при переходе на другой стол её окно уезжает за край, масштаб остаётся прежним.
    var away = info(1, 1, 500); away[kCGWindowBounds as String] = ["X": -90000.0, "Y": 0.0, "Width": 500.0, "Height": 500.0]
    check(windowRef(away, scale: 2)?.width == 1000, "окно за краем экрана: размер \(windowRef(away, scale: 2)?.width ?? 0)")

    // 6. Каждая страница собирается на обоих языках, на английском не остаётся русского.
    _ = NSApplication.shared
    for (lang, look) in [("ru", "light"), ("en", "dark")] {
        try? changePrefs { $0.language = lang; $0.appearance = look; $0.done = ["loot"] }
        var cfg = Config(); cfg.game.keypress = [Keypress(key: "3", everyMinutes: 10, castS: 6)]
        try? saveConfig(cfg)
        setLanguage(lang)
        let app = SiliwaveApp(p: try! Presenter())
        // Место улова в карточке задано однозначно: иначе после смены размера окна он уезжает из неё вверх.
        app.shell.select(pageFish)
        app.window.contentView!.layoutSubtreeIfNeeded()
        let total = allViews(app.fish.view, NSTextField.self).first { $0.stringValue == tr("Поймано") }
        check(total?.hasAmbiguousLayout == false, "улов стоит в карточке однозначно")
        for page in [pageFish, pageReady, pageKeys, pageRules, pageView] {
            app.shell.select(page)
            app.window.contentView!.layoutSubtreeIfNeeded()
            if lang == "en" {
                let left = cyrillicLeft(app.window.contentView!)
                check(left.isEmpty, "страница \(page) по-английски \(left)")
            }
        }
        // «Пауза» ставит на паузу, а не открывает выбор окна
        var busy = app.p.poll()
        busy.running = true; busy.state = "casting"
        app.fish.render(busy)
        app.fish.startButton.performClick(nil)
        check(app.fish.startButton.title == tr("Пауза") && app.fish.picker == nil, "главная кнопка во время ловли")
        // галочка шага меняет счётчик сразу
        app.shell.select(pageReady)
        let words = { allViews(app.window.contentView!, NSTextField.self).map(\.stringValue) }
        let before = tr("Готово 1 из 5"), after = tr("Готово 2 из 5")
        check(words().contains(before), "счётчик шагов: \(before)")
        allViews(app.shell.content.view, NSButton.self).first { $0.accessibilityLabel() == tr(readySteps[0].1) }?.performClick(nil)
        check(words().contains(after), "счётчик после галочки: \(after)")
        app.window.close()
    }
    print(failures == 0 ? "ОБОЛОЧКА: ВСЕ ПРОВЕРКИ ПРОШЛИ" : "ОБОЛОЧКА: НЕ СОВПАЛО, провалов \(failures)")
    return failures == 0 ? 0 : 1
}

/// Снимок экрана под самым верхним окном: размер в пикселях и та же картинка, что у самого окна.
func runRegionCheck() async -> Int32 {
    guard let win = listWindows().first(where: { $0.pid == frontmostPID() && $0.width > 400 }) else { print("НЕ СОВПАЛО: нет окна впереди"); return 1 }
    do {
        var t = Date()
        let own = try await snapshotWindow(win)
        let tOwn = Date().timeIntervalSince(t); t = Date()
        let screen = try await snapshotScreenRegion(win)
        let tScreen = Date().timeIntervalSince(t)
        var far = 0, seen = 0
        let w = min(own.width, screen.width), h = min(own.height, screen.height)
        for y in stride(from: h / 4, to: h * 3 / 4, by: 7) {
            for x in stride(from: w / 4, to: w * 3 / 4, by: 7) {
                seen += 1
                let a = Int(own.bgr[(y * own.width + x) * 3 + 1]), b = Int(screen.bgr[(y * screen.width + x) * 3 + 1])
                if abs(a - b) > 24 { far += 1 }
            }
        }
        let share = Double(far) / Double(max(seen, 1))
        let ok = (screen.width, screen.height) == (win.width, win.height) && share < 0.1
        print("\(ok ? "ок" : "НЕ СОВПАЛО"): окно \(win.width)x\(win.height), масштаб \(win.scale), снимок экрана \(screen.width)x\(screen.height), отличается точек \(String(format: "%.1f", share * 100))%; время: окно \(String(format: "%.3f", tOwn)) с, экран \(String(format: "%.3f", tScreen)) с")
        return ok ? 0 : 1
    } catch { print("НЕ СОВПАЛО: \(saidError(error))"); return 1 }
}
