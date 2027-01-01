// Как gui/prefs.py: interface.json рядом с config.toml — язык, вид, отмечанные шаги,
// размеры шестерёнки и зона поиска. Битый файл или неизвестное значение = значение по умолчанию.
import Foundation

let languages = ["system", "ru", "en"]
let appearances = ["system", "light", "dark"]
let minSide = 0.1

struct Prefs {
    var language = "system"
    var appearance = "system"
    var onTop = false
    var done: [String] = []
    var gears: [String: (Int, Double)] = [:]
    var zone: [Double] = []
}

func prefsFileURL() -> URL { configDir().appendingPathComponent("interface.json") }

func loadPrefs() -> Prefs {
    let url = prefsFileURL()
    guard let data = try? Data(contentsOf: url),
          let raw = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
        return Prefs()
    }
    var p = Prefs()
    if let lang = raw["language"] as? String, languages.contains(lang) { p.language = lang }
    if let app = raw["appearance"] as? String, appearances.contains(app) { p.appearance = app }
    p.onTop = (raw["on_top"] as? Bool) == true
    if let done = raw["done"] as? [Any] { p.done = done.compactMap { $0 as? String } }
    if let gears = raw["gears"] as? [String: Any] {
        for (window, gear) in gears {
            guard let pair = gear as? [Any], pair.count == 2,
                  let size = pair[0] as? Int, let score = pair[1] as? Double,
                  8 <= size, size <= 200, score > 0, score <= 1 else { continue }
            p.gears[window] = (size, score)
        }
    }
    if let zone = raw["zone"] as? [Any], zone.count == 4 {
        let vals: [Double]? = zone.compactMap { v in
            if let i = v as? Int { return Double(i) }
            return v as? Double
        }
        if let vals, vals.count == 4, vals.allSatisfy({ $0 >= 0 && $0 <= 1 }) {
            let least = minSide - 1e-6
            if vals[2] - vals[0] >= least && vals[3] - vals[1] >= least { p.zone = vals }
        }
    }
    return p
}

/// Меняет только названное: остальное берётся из файла, а не из того, что страница прочитала при открытии.
func changePrefs(_ mutate: (inout Prefs) -> Void) throws {
    var prefs = loadPrefs()
    mutate(&prefs)
    try savePrefs(prefs)
}

func savePrefs(_ p: Prefs) throws {
    var gearsDict: [String: [Double]] = [:]
    for (w, g) in p.gears { gearsDict[w] = [Double(g.0), g.1] }
    let dict: [String: Any] = [
        "language": p.language,
        "appearance": p.appearance,
        "on_top": p.onTop,
        "done": p.done,
        "gears": gearsDict,
        "zone": p.zone,
    ]
    let data = try JSONSerialization.data(withJSONObject: dict, options: [.prettyPrinted, .sortedKeys])
    let url = prefsFileURL()
    let tmp = url.deletingPathExtension().appendingPathExtension("tmp")
    try data.write(to: tmp)
    _ = try FileManager.default.replaceItemAt(url, withItemAt: tmp)
}
