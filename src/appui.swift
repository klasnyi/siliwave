// Окно программы как gui/app.py: список страниц слева, открытая справа, всё через один
// Presenter; меню, горячие клавиши из игры, уведомления, испорченные настройки.
import AppKit
import UserNotifications

let siliwaveName = "Siliwave"
let appVersion = "2.1.1"
let pollS = 0.05
let logKept = 1000
let pageFish = 1, pageReady = 3, pageKeys = 4, pageRules = 5, pageView = 7

func gearsEqual(_ a: [String: (Int, Double)], _ b: [String: (Int, Double)]) -> Bool {
    a.count == b.count && a.allSatisfy { k, v in b[k].map { $0 == v } ?? false }
}

func applyLook(_ prefs: Prefs) {
    setLanguage(prefs.language)
    switch prefs.appearance {
    case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
    case "light": NSApp.appearance = NSAppearance(named: .aqua)
    default: NSApp.appearance = nil
    }
}

final class SiliwaveApp {
    let p: Presenter
    var running = false
    var error = ""
    var monitors: [Any] = []
    var log: [String] = []
    let window: NSWindow
    let shell: ShellController
    var fish: FishPageController!
    // страницы держит программа: кнопки ссылаются на них слабо
    private var ready: ReadyPageController?
    private var keys: KeysPageController?
    private var rules: RulesPageController?
    private var keptGears: [String: (Int, Double)]

    init(p: Presenter) {
        self.p = p
        keptGears = p.gears
        (window, shell) = makeWindow(siliwaveName, (1040, 760))
        applyPrefs()
        build(missingNames().isEmpty ? pageFish : pageReady)
    }

    func applyPrefs() {
        let prefs = loadPrefs()
        applyLook(prefs)
        window.level = prefs.onTop ? .floating : .normal
    }

    func build(_ selected: Int) {
        makeTheMenu()
        let view = poll()
        fish = FishPageController(p: p, window: window, view: view, log: log) { [weak self] in
            self?.shell.select(pageReady)
        }
        shell.showItems([
            SidebarItem(title: tr("Рыбалка")),
            SidebarItem(title: tr("Ловля"), symbol: "play.circle", build: { [weak self] in self!.fish.view }),
            SidebarItem(title: tr("Настройка")),
            SidebarItem(title: tr("Подготовка"), symbol: "checklist",
                        build: { [weak self] in
                            let page = ReadyPageController(p: self!.p, changed: { [weak self] in self?.cameBack() })
                            self?.ready = page
                            return page.view
                        }),
            SidebarItem(title: tr("Клавиши"), symbol: "keyboard",
                        build: { [weak self] in
                            let page = KeysPageController(p: self!.p)
                            self?.keys = page
                            return page.view
                        }),
            SidebarItem(title: tr("Параметры"), symbol: "slider.horizontal.3",
                        build: { [weak self] in
                            let page = RulesPageController(p: self!.p)
                            self?.rules = page
                            return page.view
                        }),
            SidebarItem(title: tr("Программа")),
            SidebarItem(title: tr("Вид"), symbol: "paintbrush",
                        build: { [weak self] in
                            ViewPageController(window: self!.window,
                                               apply: { [weak self] in self?.applyPrefs() },
                                               rebuild: { [weak self] in self?.build(pageView) }).view
                        }),
        ], selected)
    }

    private func makeTheMenu() {
        func page(_ i: Int) -> () -> Void { return { [weak self] in _ = self?.shell.select(i) } }
        func main() {
            shell.select(pageFish)
            fish.mainRun()
        }
        makeMenu([
            (siliwaveName, [
                (tr("О программе \(siliwaveName)"), "", about),
                nil,
                (tr("Скрыть \(siliwaveName)"), "h", "hide:"),
                (tr("Показать все"), "", "unhideAllApplications:"),
                nil,
                (tr("Завершить \(siliwaveName)"), "q", "terminate:"),
            ]),
            (tr("Рыбалка"), [
                (tr("Старт или пауза"), "r", main),
                (tr("Стоп"), ".", { [weak self] in _ = self?.p.stop() }),
            ]),
            (tr("Правка"), [
                (tr("Вырезать"), "x", "cut:"),
                (tr("Скопировать"), "c", "copy:"),
                (tr("Вставить"), "v", "paste:"),
                (tr("Выбрать все"), "a", "selectAll:"),
            ]),
            (tr("Страницы"), [
                (tr("Ловля"), "1", page(pageFish)),
                (tr("Подготовка"), "2", page(pageReady)),
                (tr("Клавиши"), "3", page(pageKeys)),
                (tr("Параметры"), "4", page(pageRules)),
                (tr("Вид"), "5", page(pageView)),
            ]),
            (tr("Окно"), [
                (tr("Свернуть"), "m", "performMiniaturize:"),
                (tr("Закрыть окно"), "w", "performClose:"),
            ]),
        ])
    }

    private func about() {
        let words = styled(tr("Бот для рыбалки в World of Warcraft. Основан на WoW Fishing Forever, MIT."), 11)
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: siliwaveName,
            .applicationVersion: appVersion,
            .version: "",
            .credits: words,
        ])
    }

    func poll() -> FishView {
        let view = p.poll()
        log = Array((log + view.newLines).suffix(logKept))
        if !gearsEqual(p.gears, keptGears) {
            keptGears = p.gears
            try? changePrefs { $0.gears = p.gears } // полный диск: бот идёт, и окно идёт
        }
        if view.running && view.state != "stopped" && !running {
            running = true
            began()
        }
        for line in view.newLines {
            guard let r = line.range(of: "  ") else { continue }
            let words = String(line[r.upperBound...])
            if words.hasPrefix("Ошибка: ") {
                error = words
            } else if view.state == "stopped" && words == view.did {
                ended(view)
                running = false
                error = ""
            }
        }
        return view
    }

    private func began() {
        notifyAsk()
        if monitors.isEmpty { monitors = startHotkeys() }
    }

    private func pauseOrResume() {
        if p.paused { p.resume() } else { p.pause() }
    }

    private func startHotkeys() -> [Any] {
        let handle: (NSEvent) -> Bool = { [weak self] event in
            guard let self else { return false }
            let code = Int(event.keyCode)
            guard code == 35 || code == 1 else { return false } // kVK_ANSI_P, kVK_ANSI_S
            let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
            guard flags == [.command, .option] else { return false }
            guard let front = NSWorkspace.shared.frontmostApplication else { return false }
            let pid = front.processIdentifier
            guard pid == getpid() || pid == self.p.gamePid else { return false }
            if !event.isARepeat {
                if code == 35 { self.pauseOrResume() } else { self.p.stop() }
            }
            return true
        }
        var ms: [Any] = []
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: { e in _ = handle(e) }) { ms.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { e in handle(e) ? nil : e }) { ms.append(m) }
        return ms
    }

    private func ended(_ view: FishView) {
        if view.did == "Остановлено (вами)" { return }
        let digits = allDigits(view.stats).compactMap { Int($0) }
        guard digits.count >= 6 else { return }
        let caught = digits[1]
        let minutes = digits[digits.count - 2], seconds = digits[digits.count - 1]
        let result = tr("Поймано \(caught) за \(String(format: "%02d:%02d", minutes, seconds))")
        if !error.isEmpty {
            notifyShow(tr("Ловля остановилась"), tr(error) + "\n" + result)
        } else {
            notifyShow(tr("Ловля закончена"), result)
        }
    }

    func tick() { fish.render(poll()) }

    func cameBack() {
        if !p.running {
            fish.check()
            ready?.check()
        }
    }
}

func notifyAsk() {
    UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
}

func notifyShow(_ title: String, _ body: String) {
    let content = UNMutableNotificationContent()
    content.title = title
    content.body = body
    content.sound = .default
    let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
    UNUserNotificationCenter.current().add(request)
}

final class SiliwaveDelegate: NSObject, NSApplicationDelegate {
    var app: SiliwaveApp!
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationDidBecomeActive(_ note: Notification) { app.cameBack() }
    func applicationWillTerminate(_ note: Notification) { app.p.shutdown() }
}

/// Как app.py _presenter: при битых настройках вопрос «Начать заново / Закрыть».
func makePresenter() throws -> Presenter {
    do {
        return try Presenter()
    } catch let e as ConfigError {
        let kept = configFileURL().deletingLastPathComponent().appendingPathComponent("config-damaged.toml")
        let alert = NSAlert()
        alert.messageText = tr("Файл настроек повреждён")
        alert.informativeText = tr(e.text) + "\n\n" + tr("Можно начать с обычных настроек. Прежние останутся в \(kept.lastPathComponent).")
        alert.addButton(withTitle: tr("Начать заново"))
        alert.addButton(withTitle: tr("Закрыть"))
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() != .alertFirstButtonReturn { exit(1) }
        try? FileManager.default.removeItem(at: kept)
        try FileManager.default.moveItem(at: configFileURL(), to: kept)
        return try Presenter()
    }
}

func runGUI() {
    let ns = NSApplication.shared
    ns.setActivationPolicy(.regular)
    applyLook(loadPrefs())
    let app = SiliwaveApp(p: try! makePresenter())
    let delegate = SiliwaveDelegate()
    delegate.app = app
    ns.delegate = delegate
    let timer = Timer(timeInterval: pollS, repeats: true) { _ in app.tick() }
    RunLoop.main.add(timer, forMode: .common) // картинка идёт и при открытом меню
    app.window.makeKeyAndOrderFront(nil)
    ns.activate(ignoringOtherApps: true)
    ns.run()
}
