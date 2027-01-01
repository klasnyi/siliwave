// Страницы «Подготовка», «Клавиши», «Параметры» и «Вид» как gui/setup_page.py и gui/view_page.py.
// Кнопки «Сохранить» нет: что можно сохранить, сохраняется сразу, что нельзя — красной строкой.
import AppKit
import ApplicationServices

struct PlainError: LocalizedError {
    var errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

// MARK: - Приманки (gui/lures.py)

struct Lure {
    var name: String
    var bonus: Int
    var minutes: Int
}

let poleSlot = 16
let lures: [Lure] = [
    Lure(name: "Shiny Bauble", bonus: 25, minutes: 10),
    Lure(name: "Nightcrawlers", bonus: 50, minutes: 10),
    Lure(name: "Aquadynamic Fish Lens", bonus: 50, minutes: 10),
    Lure(name: "Bright Baubles", bonus: 75, minutes: 10),
    Lure(name: "Flesh Eating Worm", bonus: 75, minutes: 10),
    Lure(name: "Aquadynamic Fish Attractor", bonus: 100, minutes: 5),
]

func lureMacro(_ lure: Lure) -> String { "#showtooltip\n/use \(lure.name)\n/use \(poleSlot)" }

func copyToPasteboard(_ s: String) {
    let board = NSPasteboard.general
    board.clearContents()
    board.setString(s, forType: .string)
}

func copyButton(_ s: String) -> NSButton {
    let b = makeButton(tr("Копировать")) {}
    b.run = {
        copyToPasteboard(s)
        b.title = tr("Скопировано")
    }
    return b
}

// MARK: - Красная строка под карточкой (setup_page.py Problem)

final class ProblemBox {
    let view: NSTextField
    init() {
        view = text("", 12, .systemRed)
        view.isHidden = true
    }
    func watch(_ save: () throws -> Void) {
        var words = ""
        do { try save() } catch { words = tr("Не сохранено: \(saidError(error))") }
        view.stringValue = words
        view.isHidden = words.isEmpty
    }
}

// MARK: - Сохранение настроек (presenter.py)

extension Presenter {
    func saveKeys(_ cast: String, _ interact: String, _ quit: String) throws {
        let c = normalizeKey(cast), i = normalizeKey(interact), q = normalizeKey(quit)
        for name in [c, i] + (q.isEmpty ? [] : [q]) {
            guard macKeycodes[name] != nil else {
                throw PlainError("неподдерживаемая клавиша '\(name)': подойдёт буква, цифра, F1–F12 или пробел")
            }
        }
        try reload()
        cfg.game.castKey = c
        cfg.game.interactKey = i
        cfg.game.quitKey = q
        try saveConfig(cfg)
        try reload()
    }

    func parseKeypresses(_ rows: [(String, String, String)]) throws -> [Keypress] {
        var entries: [Keypress] = []
        for (n, row) in rows.enumerated() {
            let key = row.0.trimmingCharacters(in: .whitespaces)
            let minutes = row.1.trimmingCharacters(in: .whitespaces)
            let castS = row.2.trimmingCharacters(in: .whitespaces)
            if key.isEmpty && minutes.isEmpty && castS.isEmpty { continue }
            guard let m = Double(minutes), let w = Double(castS), m.isFinite, w.isFinite else {
                throw PlainError("строка \(n + 1): «каждые» и «ждать после» должны быть числами")
            }
            entries.append(Keypress(key: normalizeKey(key), everyMinutes: m, castS: w))
        }
        return entries
    }

    func saveKeypresses(_ rows: [(String, String, String)]) throws -> [Keypress] {
        let entries = try parseKeypresses(rows)
        if let (n, problem) = keypressProblems(entries).first {
            throw PlainError("строка \(n): \(problem)")
        }
        try reload()
        cfg.game.keypress = entries
        try saveConfig(cfg)
        try reload()
        return entries
    }

    func saveSessionMinutes(_ minutes: Int) throws {
        guard minutes >= 0 else { throw PlainError("лимит времени: 0 (без ограничения) или целое число минут") }
        try reload()
        if minutes != cfg.game.sessionMinutes {
            cfg.game.sessionMinutes = minutes
            try saveConfig(cfg)
            try reload()
        }
    }

    func saveBackground(_ on: Bool) throws {
        try reload()
        if on != cfg.run.background {
            cfg.run.background = on
            try saveConfig(cfg)
            try reload()
        }
    }

    func saveBiteThreshold(_ value: String) throws -> Double {
        let s = value.trimmingCharacters(in: .whitespaces)
        guard let threshold = Double(s) else { throw PlainError("\(s.isEmpty ? "пусто" : s) — не число") }
        guard threshold > 0, threshold <= 1 else { throw PlainError("порог должен быть больше 0 и не больше 1") }
        try reload()
        cfg.audio.biteThreshold = threshold
        try saveConfig(cfg)
        try reload()
        return threshold
    }
}

// MARK: - Подготовка (setup_page.py ReadyPage, permissions.py)

let gearCommand = "/console SoftTargetIconGameObject 1"

func openPrivacyPane(_ pane: String) {
    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(pane)") {
        NSWorkspace.shared.open(url)
    }
}

struct Need {
    var name: String
    var why: String
    var ok: () -> Bool
    var fix: () -> Void
    var buttonText = tr("Разрешить")
}

func needs() -> [Need] {
    // Бот слышит игру из окна, микрофон и BlackHole не нужны.
    [
        Need(name: tr("Запись экрана"),
             why: tr("Чтобы видеть поплавок и слышать игру. После разрешения откройте программу заново."),
             ok: { CGPreflightScreenCaptureAccess() },
             fix: { if !CGRequestScreenCaptureAccess() { openPrivacyPane("ScreenCapture") } }),
        Need(name: tr("Универсальный доступ"),
             why: tr("Чтобы нажимать клавиши в игре."),
             ok: { AXIsProcessTrusted() },
             fix: {
                 // вопрос macOS заодно вносит программу в список настроек
                 let ask = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
                 if !AXIsProcessTrustedWithOptions(ask) { openPrivacyPane("Accessibility") }
             }),
    ]
}

// (имя в настройках, заголовок, примечание); звук идёт из окна, поэтому «общий выход» не нужен.
let readySteps: [(String, String, String)] = [
    ("music", "Убавьте музыку в игре",
     "В игре: Options → Audio. Music и Ambience убавьте до нуля, Output Device оставьте по умолчанию."),
    ("fishing", "Поставьте Fishing на панель действий", "Её клавишу укажите на странице «Клавиши»."),
    ("interact", "Назначьте клавишу Interact With Target",
     "В игре: Options → Keybindings → Targeting. Её тоже укажите в «Клавишах»."),
    ("loot", "Включите Auto Loot", "В игре: Options → Controls."),
    ("gear", "Включите значок над поплавком", "Один раз введите в чат игры: \(gearCommand)"),
]

final class ReadyPageController {
    private(set) var view: NSView!
    private var rows: [(Need, NSImageView, NSButton)] = []
    private var count: NSTextField!

    init(p: Presenter, changed: @escaping () -> Void) {
        var cards: [NSView] = []
        for need in needs() {
            let sign = symbol("checkmark.circle.fill", 20, nil, 26)
            let fix = makeButton("") { need.fix(); changed() }
            let words = makeColumn([label(tr(need.name), 13, .medium), text(tr(need.why), 12)], 2)
            cards.append(makeRow([sign, words, fix], 12))
            rows.append((need, sign, fix))
        }
        let done = loadPrefs().done
        var steps: [NSView] = []
        for (name, title, note) in readySteps {
            let tick = checkbox("", done.contains(name)) { [weak self] on in self?.tick(name, on) }
            tick.setAccessibilityLabel(tr(title))
            var parts: [NSView] = [tick, makeColumn([label(tr(title), 13, .medium), text(tr(note), 12)], 2)]
            if name == "gear" { parts.append(copyButton(gearCommand)) }
            steps.append(makeRow(parts, 12))
        }
        count = label("", 12, .regular, .secondaryLabelColor)
        view = makePage([
            heading(tr("Подготовка"), tr("Это нужно сделать один раз.")),
            section(tr("Разрешения")),
            box(cards),
            makeRow([section(tr("Звук и игра")), spacer(), count]),
            box(steps),
        ])
        check()
        showCount()
    }

    private func tick(_ name: String, _ on: Bool) {
        try? changePrefs { $0.done = $0.done.filter { $0 != name } + (on ? [name] : []) }
        showCount()
    }

    func check() {
        for (need, sign, fix) in rows {
            let ok = need.ok()
            sign.image = symbolImage(ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
            sign.contentTintColor = ok ? .systemGreen : .systemOrange
            fix.title = tr(need.buttonText)
            fix.isHidden = ok
        }
    }

    private func showCount() {
        let done = loadPrefs().done
        let n = readySteps.filter { done.contains($0.0) }.count
        count.stringValue = tr("Готово \(n) из \(readySteps.count)")
    }
}

// MARK: - Клавиши (setup_page.py KeysPage)

final class KeysPageController {
    var view: NSView!
    private var p: Presenter!
    private var timed: [(FireField, FireField, FireField)] = []
    private let keysProblem = ProblemBox()
    private let timedProblem = ProblemBox()
    private var cast: FireField!
    private var interact: FireField!
    private var quit: FireField!
    private var timedPlace: NSStackView!

    init(p: Presenter) {
        self.p = p
        let game = p.cfg.game
        func keyField(_ value: String, _ name: String) -> FireField {
            field(value, name, 70) { [weak self] _ in self?.saveKeys() }
        }
        cast = keyField(game.castKey, tr("Заброс"))
        interact = keyField(game.interactKey, tr("Взаимодействие"))
        quit = keyField(game.quitKey, tr("Выход из игры"))
        timed = game.keypress.map { (field($0.key, tr("Клавиша"), 56) { [weak self] _ in self?.saveTimed() },
                                      field(fmtG($0.everyMinutes), tr("Каждые, мин"), 56) { [weak self] _ in self?.saveTimed() },
                                      field(fmtG($0.castS), tr("Ждать, с"), 56) { [weak self] _ in self?.saveTimed() }) }
        timedPlace = makeColumn([], 10)
        layOut()
        let macros = lures.map { lure in
            setting(lure.name, note: tr("+\(lure.bonus) к рыбалке на \(lure.minutes) мин"), control: copyButton(lureMacro(lure)))
        }
        view = makePage([
            heading(tr("Клавиши"), tr("Изменения сохраняются сразу и действуют со следующего старта.")),
            box([
                setting(tr("Заброс"), note: tr("Клавиша с Fishing."), control: cast),
                setting(tr("Взаимодействие"), note: tr("Клавиша Interact With Target."), control: interact),
                setting(tr("Выход из игры"),
                        note: tr("Необязательно. Клавиша с макросом /quit: бот нажмёт её, когда выйдет время ловли."),
                        control: quit),
            ]),
            keysProblem.view,
            section(tr("Приманки и еда")),
            text(tr("Бот нажимает эти клавиши между забросами и ждёт, пока действие закончится."), 12),
            timedPlace,
            timedProblem.view,
            makeRow([
                makeButton(tr("Добавить приманку"), { [weak self] in self?.add("10", "6") }, "plus"),
                makeButton(tr("Добавить еду"), { [weak self] in self?.add("10", "11") }, "plus"),
                spacer(),
            ]),
            section(tr("Готовые макросы для приманок")),
            text(tr("Вставьте макрос в игре через /macro и поставьте на панель действий."), 12),
            box(macros),
        ])
    }

    func saveKeys() {
        let now = [cast.stringValue, interact.stringValue, quit.stringValue]
        keysProblem.watch { try self.p.saveKeys(now[0], now[1], now[2]) }
    }

    private func layOut() {
        for old in timedPlace.arrangedSubviews { old.removeFromSuperview() }
        timedPlace.isHidden = timed.isEmpty
        guard !timed.isEmpty else { return }
        let rows: [NSView] = timed.map { key, minutes, wait in
            makeRow([
                label(tr("Клавиша")), key, label(tr("каждые")), minutes,
                label(tr("мин, ждать")), wait, label(tr("с")), spacer(),
                makeButton(tr("Убрать")) { [weak self] in self?.remove((key, minutes, wait)) },
            ], 8)
        }
        let card = box(rows)
        timedPlace.addArrangedSubview(card)
        card.widthAnchor.constraint(equalTo: timedPlace.widthAnchor).isActive = true
    }

    private func add(_ minutes: String, _ wait: String) {
        timed.append((field("", tr("Клавиша"), 56) { [weak self] _ in self?.saveTimed() },
                      field(minutes, tr("Каждые, мин"), 56) { [weak self] _ in self?.saveTimed() },
                      field(wait, tr("Ждать, с"), 56) { [weak self] _ in self?.saveTimed() }))
        layOut()
        timedPlace.window?.makeFirstResponder(timed[timed.count - 1].0)
    }

    private func remove(_ fields: (FireField, FireField, FireField)) {
        timed.removeAll { $0.0 === fields.0 }
        layOut()
        saveTimed()
    }

    private func saveTimed() {
        let rows = timed.map { ($0.0.stringValue, $0.1.stringValue, $0.2.stringValue) }
        timedProblem.watch {
            do { _ = try self.p.saveKeypresses(rows) }
            catch {
                // Сохранить те строки, что верны, и сказать, что не так с остальными.
                var good: [(String, String, String)] = []
                for row in rows {
                    if let entries = try? self.p.parseKeypresses(good + [row]),
                       keypressProblems(entries).isEmpty { good.append(row) }
                }
                _ = try? self.p.saveKeypresses(good)
                throw error
            }
        }
    }
}

// MARK: - Параметры (setup_page.py RulesPage)

final class RulesPageController {
    var view: NSView!
    private var p: Presenter!
    private let limitProblem = ProblemBox()
    private let soundProblem = ProblemBox()
    private var minutes: FireField!
    private var biteValue: NSTextField!

    init(p: Presenter) {
        self.p = p
        let cfg = p.cfg
        minutes = field(String(cfg.game.sessionMinutes), tr("Время ловли, мин"), 70) { [weak self] _ in self?.saveLimit() }
        biteValue = label(String(format: "%.2f", cfg.audio.biteThreshold), 13)
        let bite = makeSlider(cfg.audio.biteThreshold, 0.05, 1.0, { [weak self] v in self?.saveBite(v) }, tr("Порог поклёвки"))
        let deviceRow = setting(tr("Откуда бот слышит игру"), note: tr("Из того окна, которое вы выберете."))
        view = makePage([
            heading(tr("Параметры"), tr("Изменения сохраняются сразу и действуют со следующего старта.")),
            section(tr("Ловля")),
            box([
                setting(tr("Время ловли, мин"), note: tr("Потом бот остановится сам. 0 — без ограничения."), control: minutes),
                setting(tr("Ловить, пока я в других окнах"),
                        note: tr("На каждую рыбу бот на несколько секунд выводит игру вперёд; всё, что вы наберёте в это время, уйдёт в неё. Включите в игре Sound in Background и не сворачивайте её окно. Если выключено, бот ждёт, пока вы вернётесь в игру."),
                        control: makeSwitch(cfg.run.background, { [limitProblem] on in limitProblem.watch { try p.saveBackground(on) } },
                                   tr("Ловить, пока я в других окнах"))),
            ]),
            limitProblem.view,
            section(tr("Звук")),
            box([deviceRow,
                 setting(tr("Порог поклёвки"),
                         note: tr("Насколько звук должен быть похож на всплеск. Бот пропускает поклёвки — уменьшите, дёргает зря — увеличьте."),
                         control: makeRow([bite, biteValue]))]),
            soundProblem.view,
        ])
    }

    private func saveLimit() {
        let typed = minutes.stringValue.trimmingCharacters(in: .whitespaces)
        limitProblem.watch {
            guard !typed.isEmpty, typed.allSatisfy(\.isNumber), let n = Int(typed) else {
                throw PlainError("время ловли — целое число минут, 0 — без ограничения")
            }
            try self.p.saveSessionMinutes(n)
        }
    }

    private func saveBite(_ value: Double) {
        biteValue.stringValue = String(format: "%.2f", value)
        soundProblem.watch { _ = try self.p.saveBiteThreshold(String(format: "%.2f", value)) }
    }
}

// MARK: - Вид (view_page.py)

final class ViewPageController {
    let view: NSView

    init(window: NSWindow, apply: @escaping () -> Void, rebuild: @escaping () -> Void) {
        let now = loadPrefs()
        let languages = ["system", "ru", "en"]
        let appearances = ["system", "light", "dark"]
        func change(_ mutate: (inout Prefs) -> Void) {
            try? changePrefs(mutate)
            apply()
        }
        let language = popup([tr("Как в системе"), "Русский", "English"],
                             languages.firstIndex(of: now.language) ?? 0, { i in
            change { $0.language = languages[i] }
            rebuild()
        }, tr("Язык"))
        let appearance = popup([tr("Как в системе"), tr("Светлое"), tr("Тёмное")],
                               appearances.firstIndex(of: now.appearance) ?? 0, { i in
            change { $0.appearance = appearances[i] }
        }, tr("Оформление"))
        let onTop = makeSwitch(now.onTop, { on in change { $0.onTop = on } }, tr("Поверх других окон"))
        view = makePage([
            heading(tr("Вид"), tr("Меняется сразу и на саму ловлю не влияет.")),
            box([
                setting(tr("Язык"), note: "", control: language),
                setting(tr("Оформление"), note: "", control: appearance),
                setting(tr("Поверх других окон"), note: tr("Удобно следить за ловлей, пока открыта игра."), control: onTop),
            ]),
            section(tr("О программе")),
            box([
                setting("\(siliwaveName) \(appVersion)",
                        note: tr("Бот для рыбалки в World of Warcraft. Основан на WoW Fishing Forever, MIT.")),
                setting(tr("Файл журнала"), note: tr("Пригодится, если что-то пошло не так."),
                        control: makeButton(tr("Показать")) {
                            NSWorkspace.shared.activateFileViewerSelecting([logFileURL()])
                        }),
            ]),
        ])
    }
}
