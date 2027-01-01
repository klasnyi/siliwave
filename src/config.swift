// Настройки как config.py: один TOML-файл, значения по умолчанию, неизвестные ключи — предупреждение.
import Foundation

struct ConfigError: Error {
    var path: String
    var message: String
    var line: Int?
    var text: String {
        if let line { return "Ошибка в настройках (\(path) строка \(line)): \(message)" }
        return "Ошибка в настройках (\(path)): \(message)"
    }
}

/// said(e) из errors.py: наши ошибки по-русски, чужие — с именем.
func saidError(_ e: Error) -> String {
    if let c = e as? ConfigError { return c.text }
    let ours = e is LocalizedError || type(of: e) is NSError.Type
    let s = ours ? e.localizedDescription : String(describing: e)
    return s.allSatisfy { $0.isASCII } ? "\(type(of: e)): \(s)" : s
}

struct Keypress {
    var key: String
    var everyMinutes: Double = 10.0
    var castS: Double = 6.0
}

struct GameConfig {
    var castKey = "1"
    var interactKey = "f"
    var sessionMinutes = 0
    var quitKey = ""
    var keypress: [Keypress] = []
}

struct VisionConfig { var matchWidth = 1920 }

struct AudioConfig {
    var device = ""
    var biteThreshold = 0.6
    var refractoryS = 3.0
}

struct RunConfig {
    var iconTimeoutS = 4.0
    var castTimeoutS = 30.0
    var lootTimeoutS = 3.0
    var pauseMinS = 0.5
    var pauseMaxS = 2.0
    var keyHoldMs = 60
    var background = false
}

struct BehaviorConfig {
    var breakEveryMinMinutes = 0.0
    var breakEveryMaxMinutes = 0.0
    var breakMinMinutes = 0.0
    var breakMaxMinutes = 0.0
    var reactionMinMs = 0
    var reactionMaxMs = 0
    var skipBiteChance = 0.0
    var keyHoldJitterMs = 0
    var jumpChance = 0.0
    var jumpKey = "space"
}

struct Config {
    var game = GameConfig()
    var vision = VisionConfig()
    var audio = AudioConfig()
    var run = RunConfig()
    var behavior = BehaviorConfig()
}

let retiredKeys: Set<String> = [
    "audio.capture", "vision.icon_size_px", "vision.icon_native_size", "vision.icon_threshold",
    "game.lure_key", "game.lure_minutes", "run.lure_cast_s",
]

// ---------- мини-TOML ----------
enum TOMLValue: Equatable {
    case string(String)
    case int(Int)
    case double(Double)
    case bool(Bool)
    case array([TOMLValue])
    case table([String: TOMLValue])
}

func tomlParseValue(_ raw: String) throws -> TOMLValue {
    let s = raw.trimmingCharacters(in: .whitespaces)
    if s.hasPrefix("\"") {
        guard s.count >= 2, s.hasSuffix("\"") else { throw ConfigError(path: "", message: "незакрытая строка") }
        let body = String(s.dropFirst().dropLast())
        var out = ""
        var prev: Character? = nil
        for c in body {
            if let p = prev, p == "\\" {
                switch c {
                case "n": out.append("\n")
                case "t": out.append("\t")
                case "\\": out.append("\\")
                case "\"": out.append("\"")
                default: out.append(c)
                }
                prev = nil
                continue
            }
            if c != "\\" { out.append(c) }
            prev = c
        }
        return .string(out)
    }
    if s.count >= 2, s.hasPrefix("'"), s.hasSuffix("'") { return .string(String(s.dropFirst().dropLast())) }
    if s == "true" { return .bool(true) }
    if s == "false" { return .bool(false) }
    if s.hasPrefix("[") {
        guard s.hasSuffix("]") else { throw ConfigError(path: "", message: "незакрытый массив") }
        let inner = String(s.dropFirst().dropLast())
        var items: [TOMLValue] = []
        var depth = 0
        var inStr = false
        var cur = ""
        for c in inner {
            if c == "\"" { inStr.toggle(); cur.append(c); continue }
            if !inStr {
                if c == "[" || c == "{" { depth += 1 }
                if c == "]" || c == "}" { depth -= 1 }
                if c == "," && depth == 0 {
                    if !cur.trimmingCharacters(in: .whitespaces).isEmpty { items.append(try tomlParseValue(cur)) }
                    cur = ""
                    continue
                }
            }
            cur.append(c)
        }
        if !cur.trimmingCharacters(in: .whitespaces).isEmpty { items.append(try tomlParseValue(cur)) }
        return .array(items)
    }
    if s.hasPrefix("{") {
        guard s.hasSuffix("}") else { throw ConfigError(path: "", message: "незакрытая таблица") }
        let inner = String(s.dropFirst().dropLast())
        var dict: [String: TOMLValue] = [:]
        var depth = 0
        var inStr = false
        var cur = ""
        var parts: [String] = []
        for c in inner {
            if c == "\"" { inStr.toggle(); cur.append(c); continue }
            if !inStr {
                if c == "{" { depth += 1 }
                if c == "}" { depth -= 1 }
                if c == "," && depth == 0 { parts.append(cur); cur = ""; continue }
            }
            cur.append(c)
        }
        parts.append(cur)
        for p in parts {
            let t = p.trimmingCharacters(in: .whitespaces)
            if t.isEmpty { continue }
            guard let eq = t.firstIndex(of: "=") else { throw ConfigError(path: "", message: "ожидался key = value") }
            dict[String(t[t.startIndex..<eq]).trimmingCharacters(in: .whitespaces)] = try tomlParseValue(String(t[t.index(after: eq)...]))
        }
        return .table(dict)
    }
    if let i = Int(s) { return .int(i) }
    if let d = Double(s), s.contains(".") || s.contains("e") || s.contains("E") { return .double(d) }
    throw ConfigError(path: "", message: "не разобрал значение «\(s)»")
}

func parseKeyLine(_ line: String) throws -> (String, TOMLValue) {
    guard let eq = line.firstIndex(of: "=") else { throw ConfigError(path: "", message: "ожидался key = value") }
    let key = String(line[line.startIndex..<eq]).trimmingCharacters(in: .whitespaces)
    return (key, try tomlParseValue(String(line[line.index(after: eq)...])))
}

/// Строки файла без комментариев; список на нескольких строках (так его пишет Siliwave 0.2) — одной.
func tomlLines(_ text: String) -> [(number: Int, text: String)] {
    var out: [(number: Int, text: String)] = []
    var line = "", start = 1, number = 1, depth = 0
    var quote: Character? = nil
    var escaped = false, comment = false
    for c in text + "\n" {
        if c.isNewline {
            number += 1
            comment = false; quote = nil; escaped = false
            if depth > 0 { line += " "; continue }
            out.append((start, line.trimmingCharacters(in: .whitespaces)))
            line = ""; start = number
            continue
        }
        if comment { continue }
        if let q = quote {
            if escaped { escaped = false } else if c == "\\" && q == "\"" { escaped = true } else if c == q { quote = nil }
        } else if c == "#" { comment = true; continue }
        else if c == "\"" || c == "'" { quote = c }
        else if c == "[" || c == "{" { depth += 1 }
        else if c == "]" || c == "}" { depth -= 1 }
        line.append(c)
    }
    if !line.isEmpty { out.append((start, line)) } // скобка не закрыта: разбор скажет, где
    return out.filter { !$0.text.isEmpty }
}

func parseTOML(_ text: String) throws -> [String: TOMLValue] {
    var root: [String: TOMLValue] = [:]
    var keypress: [TOMLValue] = [] // блоки [[game.keypress]]
    var name = ""
    var table: [String: TOMLValue] = [:]

    func flush() {
        if name == "[game.keypress]" { keypress.append(.table(table)) } else if !name.isEmpty { root[name] = .table(table) }
        table = [:]
    }

    for (number, line) in tomlLines(text) {
        if line.hasPrefix("[") && line.hasSuffix("]") {
            flush()
            name = String(line.dropFirst().dropLast())
            continue
        }
        do {
            let (k, v) = try parseKeyLine(line)
            table[k] = v
        } catch let e as ConfigError {
            throw ConfigError(path: e.path, message: e.message, line: number)
        }
    }
    flush()
    if !keypress.isEmpty {
        var game = asTable(root["game"]) ?? [:]
        game["keypress"] = .array((asArray(game["keypress"]) ?? []) + keypress)
        root["game"] = .table(game)
    }
    return root
}

func tomlQuote(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\"" }

func tomlValueString(_ v: TOMLValue) -> String {
    switch v {
    case .string(let s): return tomlQuote(s)
    case .int(let i): return String(i)
    case .double(let d): return String(d)
    case .bool(let b): return b ? "true" : "false"
    case .array(let items): return "[" + items.map { tomlValueString($0) }.joined(separator: ", ") + "]"
    case .table(let t):
        let body = t.keys.sorted().map { k in "\(tomlQuote(k)) = \(tomlValueString(t[k]!))" }.joined(separator: ", ")
        return "{\(body)}"
    }
}

func toTOML(_ cfg: Config) -> String {
    var out = ""
    out += "[game]\n"
    out += "cast_key = \(tomlQuote(cfg.game.castKey))\n"
    out += "interact_key = \(tomlQuote(cfg.game.interactKey))\n"
    out += "session_minutes = \(cfg.game.sessionMinutes)\n"
    out += "quit_key = \(tomlQuote(cfg.game.quitKey))\n"
    if !cfg.game.keypress.isEmpty {
        let items = cfg.game.keypress.map { kp -> String in
            "{ key = \(tomlQuote(kp.key)), every_minutes = \(kp.everyMinutes), cast_s = \(kp.castS) }"
        }
        out += "keypress = [\(items.joined(separator: ", "))]\n"
    }
    out += "\n[vision]\nmatch_width = \(cfg.vision.matchWidth)\n"
    out += "\n[audio]\n"
    out += "device = \(tomlQuote(cfg.audio.device))\n"
    out += "bite_threshold = \(cfg.audio.biteThreshold)\n"
    out += "refractory_s = \(cfg.audio.refractoryS)\n"
    out += "\n[run]\n"
    out += "icon_timeout_s = \(cfg.run.iconTimeoutS)\n"
    out += "cast_timeout_s = \(cfg.run.castTimeoutS)\n"
    out += "loot_timeout_s = \(cfg.run.lootTimeoutS)\n"
    out += "pause_min_s = \(cfg.run.pauseMinS)\n"
    out += "pause_max_s = \(cfg.run.pauseMaxS)\n"
    out += "key_hold_ms = \(cfg.run.keyHoldMs)\n"
    out += "background = \(cfg.run.background)\n"
    out += "\n[behavior]\n"
    out += "break_every_min_minutes = \(cfg.behavior.breakEveryMinMinutes)\n"
    out += "break_every_max_minutes = \(cfg.behavior.breakEveryMaxMinutes)\n"
    out += "break_min_minutes = \(cfg.behavior.breakMinMinutes)\n"
    out += "break_max_minutes = \(cfg.behavior.breakMaxMinutes)\n"
    out += "reaction_min_ms = \(cfg.behavior.reactionMinMs)\n"
    out += "reaction_max_ms = \(cfg.behavior.reactionMaxMs)\n"
    out += "skip_bite_chance = \(cfg.behavior.skipBiteChance)\n"
    out += "key_hold_jitter_ms = \(cfg.behavior.keyHoldJitterMs)\n"
    out += "jump_chance = \(cfg.behavior.jumpChance)\n"
    out += "jump_key = \(tomlQuote(cfg.behavior.jumpKey))\n"
    return out
}

func saveConfig(_ cfg: Config, path: URL? = nil) throws {
    let p = path ?? configFileURL()
    let tmp = p.deletingPathExtension().appendingPathExtension("tmp")
    try toTOML(cfg).write(to: tmp, atomically: false, encoding: .utf8)
    _ = try FileManager.default.replaceItemAt(p, withItemAt: tmp)
}

// ---------- чтение ----------
func str(_ v: TOMLValue?) -> String? { if let v, case .string(let s) = v { return s }; return nil }
func asInt(_ v: TOMLValue?) -> Int? {
    guard let v else { return nil }
    if case .int(let i) = v { return i }
    if case .double(let d) = v, d == d.rounded(), abs(d) < 9e15 { return Int(d) }
    return nil
}
func asDouble(_ v: TOMLValue?) -> Double? {
    guard let v else { return nil }
    if case .double(let d) = v { return d }
    if case .int(let i) = v { return Double(i) }
    return nil
}
func asBool(_ v: TOMLValue?) -> Bool? { if let v, case .bool(let b) = v { return b }; return nil }
func asTable(_ v: TOMLValue?) -> [String: TOMLValue]? { if let v, case .table(let t) = v { return t }; return nil }
func asArray(_ v: TOMLValue?) -> [TOMLValue]? { if let v, case .array(let a) = v { return a }; return nil }

func keypressProblems(_ entries: [Keypress]) -> [(Int, String)] {
    var problems: [(Int, String)] = []
    var seen = Set<String>()
    for (n, kp) in entries.enumerated() {
        let name = normalizeKey(kp.key)
        if !isSupportedKey(kp.key) {
            problems.append((n + 1, "клавиша не подходит: нужна буква, цифра, F1–F12 или пробел"))
        } else if seen.contains(name) {
            problems.append((n + 1, "клавиша уже встречается выше"))
        }
        seen.insert(name)
        if !(kp.everyMinutes > 0) { problems.append((n + 1, "интервал «каждые» должен быть положительным числом")) }
        if !(kp.castS >= 0) { problems.append((n + 1, "«ждать после» должно быть 0 или положительным числом")) }
    }
    return problems
}

func loadConfig(path: URL? = nil) throws -> (Config, [String]) {
    let p = path ?? configFileURL()
    guard FileManager.default.fileExists(atPath: p.path) else { return (Config(), []) }
    guard let text = try? String(contentsOf: p, encoding: .utf8) else {
        throw ConfigError(path: p.path, message: "файл не читается")
    }
    var raw: [String: TOMLValue]
    do { raw = try parseTOML(text) } catch let e as ConfigError {
        throw ConfigError(path: p.path, message: e.message, line: e.line)
    }
    var warnings: [String] = []
    var cfg = Config()

    // устаревшие ключи молча пропускаем; lure_key переносим в keypress
    var gameRaw = asTable(raw["game"]) ?? [:]
    if let lure = str(gameRaw["lure_key"]), !lure.isEmpty {
        var entry: [String: TOMLValue] = ["key": .string(lure)]
        if let m = asDouble(gameRaw["lure_minutes"]) { entry["every_minutes"] = .double(m) }
        if let c = asDouble((asTable(raw["run"]) ?? [:])["lure_cast_s"]) { entry["cast_s"] = .double(c) }
        var others = asArray(gameRaw["keypress"]) ?? []
        others.insert(.table(entry), at: 0)
        gameRaw["keypress"] = .array(others)
        raw["game"] = .table(gameRaw)
        warnings.append("game.lure_key is now a [[game.keypress]] entry; saving on the Setup tab writes the new form")
    }

    func section(_ name: String, _ table: [String: TOMLValue]?, _ known: Set<String>) -> [String: TOMLValue] {
        guard let t = table else { return [:] }
        if let t2 = asTable(raw[name]) { return t2 }
        return t
    }

    // game
    if let g = raw["game"] {
        guard asTable(g) != nil || asArray(g) == nil else { throw ConfigError(path: p.path, message: "[game] должно быть таблицей") }
        let g = asTable(g)!
        for (k, v) in g {
            if retiredKeys.contains("game.\(k)") { continue }
            switch k {
            case "cast_key": guard let s = str(v) else { throw ConfigError(path: p.path, message: "game.cast_key должно быть строкой") }; cfg.game.castKey = s
            case "interact_key": guard let s = str(v) else { throw ConfigError(path: p.path, message: "game.interact_key должно быть строкой") }; cfg.game.interactKey = s
            case "session_minutes": guard let i = asInt(v) else { throw ConfigError(path: p.path, message: "game.session_minutes должно быть целым") }; cfg.game.sessionMinutes = i
            case "quit_key": guard let s = str(v) else { throw ConfigError(path: p.path, message: "game.quit_key должно быть строкой") }; cfg.game.quitKey = s
            case "keypress":
                guard let items = asArray(v) else { throw ConfigError(path: p.path, message: "game.keypress должно быть списком таблиц") }
                for (n, item) in items.enumerated() {
                    guard let t = asTable(item) else { throw ConfigError(path: p.path, message: "game.keypress[\(n + 1)] должно быть таблицей") }
                    guard let key = str(t["key"]) else { throw ConfigError(path: p.path, message: "game.keypress[\(n + 1)].key: обязательное поле") }
                    var kp = Keypress(key: key)
                    if let raw = t["every_minutes"] {
                        guard let d = asDouble(raw) else { throw ConfigError(path: p.path, message: "game.keypress[\(n + 1)].every_minutes должно быть числом") }
                        kp.everyMinutes = d
                    }
                    if let raw = t["cast_s"] {
                        guard let d = asDouble(raw) else { throw ConfigError(path: p.path, message: "game.keypress[\(n + 1)].cast_s должно быть числом") }
                        kp.castS = d
                    }
                    cfg.game.keypress.append(kp)
                }
            default: warnings.append("unknown key game.\(k) ignored")
            }
        }
    }
    // vision
    if let v = raw["vision"] {
        let t = asTable(v)!
        for (k, val) in t {
            if retiredKeys.contains("vision.\(k)") { continue }
            if k == "match_width" {
                guard let i = asInt(val) else { throw ConfigError(path: p.path, message: "vision.match_width должно быть целым") }
                cfg.vision.matchWidth = i
            } else { warnings.append("unknown key vision.\(k) ignored") }
        }
    }
    // audio
    if let a = raw["audio"] {
        let t = asTable(a)!
        for (k, val) in t {
            if retiredKeys.contains("audio.\(k)") { continue }
            switch k {
            case "device": guard let s = str(val) else { throw ConfigError(path: p.path, message: "audio.device должно быть строкой") }; cfg.audio.device = s
            case "bite_threshold": guard let d = asDouble(val) else { throw ConfigError(path: p.path, message: "audio.bite_threshold должно быть числом") }; cfg.audio.biteThreshold = d
            case "refractory_s": guard let d = asDouble(val) else { throw ConfigError(path: p.path, message: "audio.refractory_s должно быть числом") }; cfg.audio.refractoryS = d
            default: warnings.append("unknown key audio.\(k) ignored")
            }
        }
    }
    // run
    if let r = raw["run"] {
        let t = asTable(r)!
        for (k, val) in t {
            if retiredKeys.contains("run.\(k)") { continue }
            switch k {
            case "icon_timeout_s": guard let d = asDouble(val) else { throw ConfigError(path: p.path, message: "run.icon_timeout_s должно быть числом") }; cfg.run.iconTimeoutS = d
            case "cast_timeout_s": guard let d = asDouble(val) else { throw ConfigError(path: p.path, message: "run.cast_timeout_s должно быть числом") }; cfg.run.castTimeoutS = d
            case "loot_timeout_s": guard let d = asDouble(val) else { throw ConfigError(path: p.path, message: "run.loot_timeout_s должно быть числом") }; cfg.run.lootTimeoutS = d
            case "pause_min_s": guard let d = asDouble(val) else { throw ConfigError(path: p.path, message: "run.pause_min_s должно быть числом") }; cfg.run.pauseMinS = d
            case "pause_max_s": guard let d = asDouble(val) else { throw ConfigError(path: p.path, message: "run.pause_max_s должно быть числом") }; cfg.run.pauseMaxS = d
            case "key_hold_ms": guard let i = asInt(val) else { throw ConfigError(path: p.path, message: "run.key_hold_ms должно быть целым") }; cfg.run.keyHoldMs = i
            case "background": guard let b = asBool(val) else { throw ConfigError(path: p.path, message: "run.background должно быть true/false") }; cfg.run.background = b
            default: warnings.append("unknown key run.\(k) ignored")
            }
        }
    }
    // behavior
    if let b = raw["behavior"] {
        let t = asTable(b)!
        for (k, val) in t {
            switch k {
            case "break_every_min_minutes": guard let d = asDouble(val) else { throw ConfigError(path: p.path, message: "behavior.break_every_min_minutes должно быть числом") }; cfg.behavior.breakEveryMinMinutes = d
            case "break_every_max_minutes": guard let d = asDouble(val) else { throw ConfigError(path: p.path, message: "behavior.break_every_max_minutes должно быть числом") }; cfg.behavior.breakEveryMaxMinutes = d
            case "break_min_minutes": guard let d = asDouble(val) else { throw ConfigError(path: p.path, message: "behavior.break_min_minutes должно быть числом") }; cfg.behavior.breakMinMinutes = d
            case "break_max_minutes": guard let d = asDouble(val) else { throw ConfigError(path: p.path, message: "behavior.break_max_minutes должно быть числом") }; cfg.behavior.breakMaxMinutes = d
            case "reaction_min_ms": guard let i = asInt(val) else { throw ConfigError(path: p.path, message: "behavior.reaction_min_ms должно быть целым") }; cfg.behavior.reactionMinMs = i
            case "reaction_max_ms": guard let i = asInt(val) else { throw ConfigError(path: p.path, message: "behavior.reaction_max_ms должно быть целым") }; cfg.behavior.reactionMaxMs = i
            case "skip_bite_chance": guard let d = asDouble(val) else { throw ConfigError(path: p.path, message: "behavior.skip_bite_chance должно быть числом") }; cfg.behavior.skipBiteChance = d
            case "key_hold_jitter_ms": guard let i = asInt(val) else { throw ConfigError(path: p.path, message: "behavior.key_hold_jitter_ms должно быть целым") }; cfg.behavior.keyHoldJitterMs = i
            case "jump_chance": guard let d = asDouble(val) else { throw ConfigError(path: p.path, message: "behavior.jump_chance должно быть числом") }; cfg.behavior.jumpChance = d
            case "jump_key": guard let s = str(val) else { throw ConfigError(path: p.path, message: "behavior.jump_key должно быть строкой") }; cfg.behavior.jumpKey = s
            default: warnings.append("unknown key behavior.\(k) ignored")
            }
        }
    }
    for leftover in raw.keys where !["game", "vision", "audio", "run", "behavior"].contains(leftover) {
        warnings.append("unknown section [\(leftover)] ignored")
    }
    try validateConfig(cfg, path: p.path)
    return (cfg, warnings)
}

func validateConfig(_ cfg: Config, path: String) throws {
    func check(_ ok: Bool, _ key: String, _ rule: String) throws {
        if !ok { throw ConfigError(path: path, message: "\(key) \(rule)") }
    }
    try check(cfg.game.sessionMinutes >= 0, "game.session_minutes", "должно быть 0 (бесконечно) или положительным")
    let q = cfg.game.quitKey
    try check(q.isEmpty || isSupportedKey(q), "game.quit_key", "должно быть пустым или поддерживаемым именем клавиши")
    for (n, problem) in keypressProblems(cfg.game.keypress) {
        throw ConfigError(path: path, message: "game.keypress[\(n)]: \(problem)")
    }
    try check(cfg.vision.matchWidth >= 320, "vision.match_width", "должно быть не меньше 320")
    try check(cfg.audio.biteThreshold > 0 && cfg.audio.biteThreshold <= 1.0, "audio.bite_threshold", "должно быть больше 0 и не больше 1")
    try check(cfg.audio.refractoryS >= 0, "audio.refractory_s", "должно быть 0 или положительным")
    try check(cfg.run.iconTimeoutS > 0, "run.icon_timeout_s", "должно быть положительным")
    try check(cfg.run.castTimeoutS > 0, "run.cast_timeout_s", "должно быть положительным")
    try check(cfg.run.lootTimeoutS > 0, "run.loot_timeout_s", "должно быть положительным")
    try check(cfg.run.pauseMinS >= 0, "run.pause_min_s", "должно быть 0 или положительным")
    try check(cfg.run.pauseMinS <= cfg.run.pauseMaxS, "run.pause_min_s", "не должно превышать run.pause_max_s")
    try check(cfg.run.keyHoldMs >= 10 && cfg.run.keyHoldMs <= 500, "run.key_hold_ms", "должно быть от 10 до 500")
    let b = cfg.behavior
    for (lo, hi) in [("break_every_min_minutes", cfg.behavior.breakEveryMaxMinutes), ("break_min_minutes", cfg.behavior.breakMaxMinutes), ("reaction_min_ms", Double(cfg.behavior.reactionMaxMs))] {
        let loV: Double = lo == "reaction_min_ms" ? Double(cfg.behavior.reactionMinMs) : (lo == "break_every_min_minutes" ? cfg.behavior.breakEveryMinMinutes : cfg.behavior.breakMinMinutes)
        try check(loV >= 0, "behavior.\(lo)", "должно быть 0 или положительным")
        try check(loV <= hi, "behavior.\(lo)", "не должно превышать behavior.\(hi)")
    }
    try check(b.skipBiteChance >= 0 && b.skipBiteChance < 1.0, "behavior.skip_bite_chance", "должно быть от 0 (включая) до 1 (не включая)")
    try check(b.jumpChance >= 0 && b.jumpChance <= 1.0, "behavior.jump_chance", "должно быть от 0 до 1")
    try check(b.keyHoldJitterMs >= 0 && cfg.run.keyHoldMs - b.keyHoldJitterMs >= 10, "behavior.key_hold_jitter_ms", "должно быть 0 или положительным, а run.key_hold_ms минус разброс — не меньше 10")
    try check(isSupportedKey(b.jumpKey), "behavior.jump_key", "должно быть поддерживаемым именем клавиши")
}

// ---------- дефолтный файл и дополнение ----------
let defaultConfigLines: [String] = ["# wowfish configuration. Delete any line to go back to its default.", "", "[game]", "# Keybind for the Fishing ability on your action bar.", "cast_key = \"1\"", "# Keybind for Interact With Target (Options > Keybindings > Targeting).", "interact_key = \"f\"", "# Stop fishing after this many minutes. Set to 0 to run Forever!", "session_minutes = 0", "# Keybind of an action bar macro containing /quit. When session_minutes runs out, the bot", "# finishes the cast in hand, then presses it until the game window closes (3 tries at most).", "# Empty = leave the game running.", "quit_key = \"\"", "# Keys pressed between casts on a timer, to keep a lure or a +Fishing food buff up. For a lure,", "# make this macro in the game and put it on an action bar key:", "#   #showtooltip", "#   /use Shiny Bauble", "#   /use 16", "# Each entry has the key, every_minutes (how long the buff lasts) and cast_s (seconds to wait", "# after the press before casting: 6 for a lure, 11 for food). Saving in the window writes", "# the same list inline, as keypress = [{ key = \"3\", every_minutes = 10, cast_s = 6 }].", "#", "# [[game.keypress]]", "# key = \"3\"", "# every_minutes = 10", "# cast_s = 6", "", "[vision]", "# Frames wider than this are downscaled before matching.", "match_width = 1920", "", "[audio]", "# The bot hears only the app of the game window you pick (macOS 14.2+, Linux PipeWire, Windows 10", "# 2004+), so", "# music or videos in other applications cannot drown the splash.", "# macOS before 14.2 only: name of the input device the game's sound is routed into. Empty = BlackHole (or", "# another virtual device). Everything else ignores this.", "device = \"\"", "# Any audio matching score above this threshold will be classified as a bite ", "bite_threshold = 0.6", "# Ignore further bites for this many seconds after one fires.", "refractory_s = 3.0", "", "[run]", "# Recast if the gear icon is not seen this many seconds after casting.", "icon_timeout_s = 4.0", "# Recast if no splash is heard this many seconds after casting.", "cast_timeout_s = 30.0", "# Count a miss if the bobber is still there this many seconds after pressing Interact.", "loot_timeout_s = 3.0", "# Random pause between actions, in seconds.", "pause_min_s = 0.5", "pause_max_s = 2.0", "# How long each key is held down, in milliseconds.", "key_hold_ms = 60", "# true = keep fishing while you use another window: on a splash the bot brings the game to the", "# front, presses Interact, loots, casts again and gives focus back. Needs \"Sound in Background\"", "# on in the game. false = the bot pauses whenever the game is not the focused window.", "background = false", "", "[behavior]", "# Variations so the bot does not keep the exact same rhythm. All of them are off by default.", "# Take a break after fishing for a random number of minutes between these two.", "# 0 = never take a break.", "break_every_min_minutes = 0.0", "break_every_max_minutes = 0.0", "# How long each break lasts, in minutes, picked at random between these two.", "break_min_minutes = 0.0", "break_max_minutes = 0.0", "# Wait a random number of milliseconds between these two after hearing the splash, before", "# pressing Interact. Keep it under a second or so, or the fish gets away.", "reaction_min_ms = 0", "reaction_max_ms = 0", "# Chance (0..1) of letting a bite go on purpose, as if it was missed.", "skip_bite_chance = 0.0", "# Hold each key for run.key_hold_ms, give or take up to this many milliseconds.", "key_hold_jitter_ms = 0", "# Chance (0..1) of jumping in place before a cast, and the Jump keybind.", "jump_chance = 0.0", "jump_key = \"space\"", ""]
let defaultConfigText: String = defaultConfigLines.joined(separator: "\n")

func ensureConfigFile(path: URL? = nil) throws -> Bool {
    let p = path ?? configFileURL()
    if FileManager.default.fileExists(atPath: p.path) { return false }
    try defaultConfigText.write(to: p, atomically: false, encoding: .utf8)
    return true
}

/// add_missing_settings: недостающие настройки дописываются в старый файл с комментариями
/// из default_config; остальное в файле не меняется. Возвращает что добавлено.
func addMissingSettings(path: URL? = nil) throws -> [String] {
    let p = path ?? configFileURL()
    guard FileManager.default.fileExists(atPath: p.path) else { return [] }
    var text = try String(contentsOf: p, encoding: .utf8)
    if !text.isEmpty && !text.hasSuffix("\n") { text += "\n" }
    let before: [String: TOMLValue]
    do { before = try parseTOML(text) } catch { return [] }

    // шаблон: секции и ключи с комментариями сверху
    var templateSections: [(name: String, block: [String])] = []
    var currentName = ""
    var currentBlock: [String] = []
    var pendingComments: [String] = []
    for line in defaultConfigText.split(separator: "\n", omittingEmptySubsequences: false).map(String.init) {
        let t = line.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("[[") || (t.hasPrefix("[") && t.hasSuffix("]")) {
            if !currentBlock.isEmpty { templateSections.append((currentName, currentBlock)) }
            currentName = t.hasPrefix("[[") ? String(t.dropFirst(2).dropLast(2)) : String(t.dropFirst(1).dropLast(1))
            currentBlock = [line]
            pendingComments = []
            continue
        }
        if t.hasPrefix("#") { pendingComments.append(line); continue }
        if t.isEmpty { currentBlock.append(line); continue }
        for c in pendingComments { currentBlock.append(c) }
        pendingComments = []
        currentBlock.append(line)
    }
    if !currentBlock.isEmpty { templateSections.append((currentName, currentBlock)) }

    var added: [String] = []
    var newText = text
    let existing = try parseTOML(text)

    for (name, block) in templateSections {
        let sectionName = name.split(separator: ".").first.map(String.init) ?? name
        let existingTable = existing[sectionName]
        if existingTable == nil {
            newText += "\n" + block.joined(separator: "\n") + "\n"
            added.append("[\(sectionName)]")
            continue
        }
        // недостающие ключи секции: дописываем в конец секции (перед следующей [секцией])
        let tableKeys = Set((asTable(existingTable) ?? [:]).keys)
        var missingLines: [String] = []
        var pending: [String] = []
        for line in block {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("#") { pending.append(line); continue }
            if t.isEmpty { continue }
            guard let eq = t.firstIndex(of: "=") else { continue }
            let key = String(t[t.startIndex..<eq]).trimmingCharacters(in: .whitespaces)
            if !tableKeys.contains(key) {
                for c in pending { missingLines.append(c) }
                missingLines.append(line)
                added.append("\(sectionName).\(key)")
            }
            pending = []
        }
        if !missingLines.isEmpty {
            // вставляем перед следующей секцией после sectionName
            let lines = newText.components(separatedBy: "\n")
            var insertAt = lines.count
            var seenSection = false
            for (i, l) in lines.enumerated() {
                let t = l.trimmingCharacters(in: .whitespaces)
                if t == "[\(sectionName)]" || t == "[[\(name)]]" { seenSection = true; continue }
                if seenSection && (t.hasPrefix("[") ) { insertAt = i; break }
            }
            var result = lines
            result.insert(contentsOf: missingLines, at: insertAt)
            newText = result.joined(separator: "\n")
        }
    }
    if added.isEmpty { return [] }

    // никогда не меняем то, что было
    let after = try parseTOML(newText)
    for (section, values) in before {
        guard let kept = after[section] else { return [] }
        if case .table(let vt) = values, case .table(let kt) = kept {
            for (k, v) in vt where kt[k] != v { return [] }
        } else if values != kept { return [] }
    }
    let tmp = p.deletingPathExtension().appendingPathExtension("tmp")
    try newText.write(to: tmp, atomically: false, encoding: .utf8)
    _ = try FileManager.default.replaceItemAt(p, withItemAt: tmp)
    return added
}
