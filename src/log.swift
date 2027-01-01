// Журнал как cli.py _setup_logging: stderr (INFO или DEBUG) + файл wowfish.log (DEBUG,
// ротация 5 МБ, хранится три старых). Формат файла: "{time} | {level: <7} | wowfish:0 | {message}".
import Foundation

final class Logger {
    enum Level: Int { case info = 0, debug = 1 }
    private let fileURL: URL
    private let stderrLevel: Level
    private let rotationBytes = 5_000_000
    private let retention = 3
    private let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return f
    }()
    private let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    init(stderrLevel: Level = .info) {
        self.fileURL = logFileURL()
        self.stderrLevel = stderrLevel
    }

    func log(_ level: Level, _ message: String) {
        if level.rawValue <= stderrLevel.rawValue {
            let line = "\(timeFormatter.string(from: Date()))  \(pad(level)) \(message)"
            FileHandle.standardError.write(Data((line + "\n").utf8))
        }
        writeToFile(level, message)
    }

    func info(_ message: String) { log(.info, message) }
    func debug(_ message: String) { log(.debug, message) }

    private func pad(_ level: Level) -> String {
        let name = level == .debug ? "DEBUG" : "INFO"
        return name.padding(toLength: 7, withPad: " ", startingAt: 0)
    }

    private func writeToFile(_ level: Level, _ message: String) {
        let fm = FileManager.default
        if let attrs = try? fm.attributesOfItem(atPath: fileURL.path),
           let size = attrs[.size] as? Int, size > rotationBytes {
            rotate()
        }
        let line = "\(formatter.string(from: Date())) | \(pad(level)) | wowfish:0 | \(message)\n"
        if let handle = try? FileHandle(forWritingTo: fileURL) {
            _ = try? handle.seekToEnd() // полный диск: бот идёт, и окно идёт
            try? handle.write(contentsOf: Data(line.utf8))
            try? handle.close()
        } else {
            try? Data(line.utf8).write(to: fileURL)
        }
    }

    private func rotate() {
        let fm = FileManager.default
        let dir = fileURL.deletingLastPathComponent()
        let name = fileURL.lastPathComponent
        // .3 удаляем, .2 → .3, .1 → .2, текущий → .1
        try? fm.removeItem(at: dir.appendingPathComponent("\(name).\(retention)"))
        for i in stride(from: retention - 1, through: 1, by: -1) {
            let from = dir.appendingPathComponent("\(name).\(i)")
            let to = dir.appendingPathComponent("\(name).\(i + 1)")
            try? fm.moveItem(at: from, to: to)
        }
        try? fm.moveItem(at: fileURL, to: dir.appendingPathComponent("\(name).1"))
    }
}
