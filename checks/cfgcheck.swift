// Проверка шага 5: настройки и журнал. Каждая форма записи: записать → прочитать → сравнить.
// Записанный файл читается ещё и исходником на Python (load_config). Старый файл без раздела
// дополняется, остальное в нём прежнее. Журнал: ротация 5 МБ, три старых.
import AppKit
import Foundation

func runCfgCheck(log: @escaping (String) -> Void) -> Int32 {
    var failures = 0
    func fail(_ s: String) { log("НЕ СОВПАЛО: \(s)"); failures += 1 }

    let home = URL(fileURLWithPath: "build/tmp/cfghome")
    try? FileManager.default.removeItem(at: home)
    try? FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    setenv("WOWFISH_HOME", home.path, 1)

    // 1. Пустой дом: конфиг по умолчанию, журнал создаётся.
    let cfgPath = configFileURL()
    do {
        let (cfg, warnings) = try loadConfig()
        if cfg.audio.biteThreshold != 0.6 { fail("порог поклёвки по умолчанию не 0.6: \(cfg.audio.biteThreshold)") }
        if !warnings.isEmpty { fail("предупреждения на пустом конфиге: \(warnings)") }
        log("пустой дом: дефолты, порог поклёвки \(cfg.audio.biteThreshold)")
    } catch { fail("loadConfig на пустом доме: \(error)") }

    // 2. ensureConfigFile кладёт дефолтный файл с комментариями.
    do {
        let created = try ensureConfigFile()
        if !created { fail("ensureConfigFile не создал файл") }
        let text = try String(contentsOf: cfgPath, encoding: .utf8)
        if !text.contains("[game]") || !text.contains("# Keybind for the Fishing ability") { fail("дефолтный файл без секции или комментария") }
        log("ensureConfigFile: файл создан, \(text.count) символов, комментарии на месте")
    } catch { fail("ensureConfigFile: \(error)") }

    // 3. Изменить по одному значению в каждом разделе, записать, прочитать, сравнить все поля.
    do {
        var cfg = Config()
        cfg.game.castKey = "2"
        cfg.game.interactKey = "g"
        cfg.game.sessionMinutes = 30
        cfg.game.quitKey = "0"
        cfg.game.keypress = [Keypress(key: "3", everyMinutes: 10, castS: 6)]
        cfg.vision.matchWidth = 1600
        cfg.audio.device = "BlackHole 2ch"
        cfg.audio.biteThreshold = 0.7
        cfg.audio.refractoryS = 2.5
        cfg.run.iconTimeoutS = 5.0
        cfg.run.castTimeoutS = 25.0
        cfg.run.lootTimeoutS = 4.0
        cfg.run.pauseMinS = 1.0
        cfg.run.pauseMaxS = 3.0
        cfg.run.keyHoldMs = 80
        cfg.run.background = true
        cfg.behavior.breakEveryMinMinutes = 10.0
        cfg.behavior.breakEveryMaxMinutes = 20.0
        cfg.behavior.breakMinMinutes = 1.0
        cfg.behavior.breakMaxMinutes = 2.0
        cfg.behavior.reactionMinMs = 100
        cfg.behavior.reactionMaxMs = 300
        cfg.behavior.skipBiteChance = 0.1
        cfg.behavior.keyHoldJitterMs = 10
        cfg.behavior.jumpChance = 0.5
        cfg.behavior.jumpKey = "space"
        try saveConfig(cfg)
        let (back, warnings) = try loadConfig()
        if warnings.isEmpty == false { fail("предупреждения при чтении своего файла: \(warnings)") }
        if back.game.castKey != "2" || back.game.interactKey != "g" || back.game.sessionMinutes != 30 || back.game.quitKey != "0" { fail("секция game не совпала после записи") }
        if back.game.keypress.count != 1 || back.game.keypress[0].key != "3" || back.game.keypress[0].everyMinutes != 10 || back.game.keypress[0].castS != 6 { fail("keypress не совпал") }
        if back.vision.matchWidth != 1600 { fail("vision не совпал") }
        if back.audio.device != "BlackHole 2ch" || back.audio.biteThreshold != 0.7 || back.audio.refractoryS != 2.5 { fail("audio не совпал") }
        if back.run.iconTimeoutS != 5.0 || back.run.castTimeoutS != 25.0 || back.run.lootTimeoutS != 4.0 || back.run.pauseMinS != 1.0 || back.run.pauseMaxS != 3.0 || back.run.keyHoldMs != 80 || back.run.background != true { fail("run не совпал") }
        if back.behavior.breakEveryMinMinutes != 10.0 || back.behavior.reactionMinMs != 100 || back.behavior.jumpKey != "space" { fail("behavior не совпал") }
        log("запись/чтение всех разделов: совпало (включая keypress и background=true)")
    } catch { fail("запись/чтение: \(error)") }

    // 4. Тот же файл читает исходник на Python (load_config), если он лежит рядом.
    if !FileManager.default.fileExists(atPath: "../исходник/код-python") { log("версии на Python рядом нет, сверка с ней пропущена") } else {
    let py = Process()
    py.executableURL = URL(fileURLWithPath: ".venv/bin/python")
    py.currentDirectoryURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    py.arguments = ["-c", """
import sys, json
sys.path.insert(0, "../исходник/код-python/src")
from wowfish.config import load_config
cfg, warnings = load_config()
print(json.dumps({
    "cast_key": cfg.game.cast_key,
    "interact_key": cfg.game.interact_key,
    "session_minutes": cfg.game.session_minutes,
    "quit_key": cfg.game.quit_key,
    "keypress": [(k.key, k.every_minutes, k.cast_s) for k in cfg.game.keypress],
    "match_width": cfg.vision.match_width,
    "device": cfg.audio.device,
    "bite_threshold": cfg.audio.bite_threshold,
    "refractory_s": cfg.audio.refractory_s,
    "key_hold_ms": cfg.run.key_hold_ms,
    "background": cfg.run.background,
    "jump_key": cfg.behavior.jump_key,
    "warnings": warnings,
}, default=str))
"""]
    var env = ProcessInfo.processInfo.environment
    env["WOWFISH_HOME"] = home.path
    py.environment = env
    let pipe = Pipe()
    py.standardOutput = pipe
    py.standardError = pipe
    do { try py.run() } catch { fail("Python не запустился, проверка идёт из папки проекта: \(error)"); return 1 }
    py.waitUntilExit()
    let pyOut = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
    if py.terminationStatus != 0 {
        fail("Python load_config упал: \(pyOut)")
    } else if !pyOut.contains("\"cast_key\": \"2\"") || !pyOut.contains("\"bite_threshold\": 0.7") || !pyOut.contains("\"background\": true") {
        fail("Python прочитал другие значения: \(pyOut)")
    } else {
        log("Python load_config прочитал тот же файл: cast_key=2, bite_threshold=0.7, background=True — совпало")
    }
    }

    // 5. Старый файл без раздела [behavior] дополняется, остальное прежнее.
    do {
        let old = """
[game]
cast_key = "5"

[vision]
match_width = 1280
"""
        try old.write(to: cfgPath, atomically: false, encoding: .utf8)
        let added = try addMissingSettings()
        if added.isEmpty { fail("addMissingSettings ничего не добавил") }
        let text = try String(contentsOf: cfgPath, encoding: .utf8)
        if !text.contains("[behavior]") { fail("раздел [behavior] не добавлен") }
        if !text.contains("jump_key") { fail("ключи behavior не добавлены") }
        let (cfg, _) = try loadConfig()
        if cfg.game.castKey != "5" || cfg.vision.matchWidth != 1280 { fail("старые значения потерялись при дополнении") }
        if cfg.behavior.jumpKey != "space" { fail("дефолт behavior не подхватился") }
        log("старый файл без [behavior]: добавлено \(added.count) имён, cast_key=5 и match_width=1280 сохранились")
    } catch { fail("addMissingSettings: \(error)") }

    // 6. interface.json: запись, чтение, сравнение; битый файл = дефолты.
    do {
        var p = Prefs()
        p.language = "en"
        p.appearance = "dark"
        p.onTop = true
        p.done = ["step1", "step2"]
        p.gears = ["World of Warcraft": (42, 0.55)]
        p.zone = [0.1, 0.2, 0.9, 0.8]
        try savePrefs(p)
        let back = loadPrefs()
        if back.language != "en" || back.appearance != "dark" || !back.onTop || back.done != ["step1", "step2"] { fail("interface.json не совпал после записи") }
        if back.gears["World of Warcraft"]?.0 != 42 || back.gears["World of Warcraft"]?.1 != 0.55 { fail("gears не совпал") }
        if back.zone != [0.1, 0.2, 0.9, 0.8] { fail("zone не совпал") }
        log("interface.json: запись/чтение совпали (язык, вид, on_top, done, gears, zone)")
        try "{ битый".write(to: prefsFileURL(), atomically: false, encoding: .utf8)
        let dmg = loadPrefs()
        if dmg.language != "system" || dmg.appearance != "system" || dmg.onTop { fail("битый interface.json не дал дефолты") }
        log("битый interface.json: дефолты (system/system/false)")
    } catch { fail("interface.json: \(error)") }

    // 7. Журнал: строки пишутся в файл, ротация 5 МБ, хранится три старых.
    do {
        let logger = Logger(stderrLevel: .debug)
        for i in 0..<2000 { logger.info("строка \(i) журнала") }
        let text = try String(contentsOf: logFileURL(), encoding: .utf8)
        if !text.contains("строка 0 журнала") || !text.contains("строка 1999 журнала") { fail("журнал без строк") }
        if !text.contains(" | INFO    | wowfish:0 | ") { fail("формат журнала не совпал") }
        // нагоняем больше 5 МБ
        for i in 0..<4000 { logger.info(String(repeating: "x", count: 2000) + " \(i)") }
        let dir = logFileURL().deletingLastPathComponent()
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.path).sorted()
        let rotated = names.filter { $0.hasPrefix("wowfish.log.") }
        if rotated.count > 3 { fail("старых журналов больше трёх: \(rotated)") }
        log("журнал: строки на месте, формат «время | уровень | wowfish:0 | сообщение», ротация: \(rotated.joined(separator: ", "))")
    } catch { fail("журнал: \(error)") }

    // 8. Неизвестные ключи и секции — предупреждение, а не ошибка.
    do {
        try """
[game]
cast_key = "1"
mystery = 5

[unknown_section]
x = 1
""".write(to: cfgPath, atomically: false, encoding: .utf8)
        let (_, warnings) = try loadConfig()
        if !warnings.contains(where: { $0.contains("unknown key game.mystery") }) || !warnings.contains(where: { $0.contains("unknown section [unknown_section]") }) { fail("предупреждения о неизвестных: \(warnings)") }
        log("неизвестные ключи и секции: предупреждения «unknown key game.mystery» и «unknown section [unknown_section]»")
    } catch { fail("неизвестные ключи: \(error)") }

    if failures == 0 { log("ШАГ 5: ВСЕ ПРОВЕРКИ ПРОШЛИ") } else { log("ШАГ 5: НЕ СОВПАЛО, провалов \(failures)") }
    return failures == 0 ? 0 : 1
}
