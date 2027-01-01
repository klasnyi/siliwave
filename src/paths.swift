// Где wowfish держит файлы как paths.py: WOWFISH_HOME или conventional каталоги.
import Foundation

let appName = "wowfish"

func wowfishHome() -> String? {
    if let raw = ProcessInfo.processInfo.environment["WOWFISH_HOME"], !raw.isEmpty {
        return (raw as NSString).expandingTildeInPath
    }
    return nil
}

func ensureDir(_ url: URL) -> URL {
    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

func configDir() -> URL {
    if let home = wowfishHome() { return ensureDir(URL(fileURLWithPath: home).appendingPathComponent("config")) }
    return ensureDir(URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support/wowfish"))
}

func cacheDir() -> URL {
    if let home = wowfishHome() { return ensureDir(URL(fileURLWithPath: home).appendingPathComponent("cache")) }
    return ensureDir(URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Caches/wowfish"))
}

func logDir() -> URL {
    if let home = wowfishHome() { return ensureDir(URL(fileURLWithPath: home).appendingPathComponent("log")) }
    return ensureDir(URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Logs/wowfish"))
}

/// Клипы и значки: внутри Siliwave.app; проверки указывают на папку assets.
var assetsFolder = Bundle.main.resourceURL?.path ?? "."
func asset(_ name: String) -> String { assetsFolder + "/" + name }

func configFileURL() -> URL { configDir().appendingPathComponent("config.toml") }
func logFileURL() -> URL { logDir().appendingPathComponent("wowfish.log") }
