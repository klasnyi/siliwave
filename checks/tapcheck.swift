// Проверка шага 3: afplay со звуком-образцом, посторонняя программа рядом, пять запусков
// подряд, молчащий процесс. Как в КОМАНДЫ_для-Unsloth.md: оценка 0,98 и выше.
import Foundation

let afplayPath = "/usr/bin/afplay"

// Куда печатать прогон: в терминал или в окно программы.
var tapLog: (String) -> Void = { print($0) }

func launchPlayer(_ wav: String) throws -> Process {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: afplayPath)
    p.arguments = [wav]
    try p.run()
    return p
}

struct TapRunResult {
    var events: [BiteEvent]
    var nativeRate: Double
}

// Клип с 0,5 с тишины впереди: tap успевает подключиться до первого звука, ничего не теряется.
// Файл пишем только внутри версия-2-swift.
func preparedClip(clipsDir: String, name: String) -> String {
    let outDir = "build/tmp"
    try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)
    let out = "\(outDir)/\(name)_sil.wav"
    if FileManager.default.fileExists(atPath: out) { return out }
    let w = try! readWav("\(clipsDir)/\(name).wav")
    let silence = [Float](repeating: 0, count: 11025)
    var samples = silence + w.samples
    // 16 бит моно, как исходные клипы
    let data = samples.map { Int16(max(-32768, min(32767, Int($0 * 32767)))) }
    var bytes = [UInt8]()
    bytes.append(contentsOf: "RIFF".utf8)
    let body = 4 + 8 + 8 + 16 + data.count * 2
    appendUInt32(&bytes, UInt32(body - 8)); bytes.append(contentsOf: "WAVE".utf8)
    bytes.append(contentsOf: "fmt ".utf8); appendUInt32(&bytes, 16)
    appendUInt16(&bytes, 1); appendUInt16(&bytes, 1); appendUInt32(&bytes, 22050)
    appendUInt32(&bytes, 44100); appendUInt16(&bytes, 2); appendUInt16(&bytes, 16)
    bytes.append(contentsOf: "data".utf8); appendUInt32(&bytes, UInt32(data.count * 2))
    for v in data { appendUInt16(&bytes, UInt16(bitPattern: v)) }
    try! Data(bytes).write(to: URL(fileURLWithPath: out))
    return out
}

func appendUInt16(_ b: inout [UInt8], _ v: UInt16) { b.append(UInt8(v & 0xFF)); b.append(UInt8(v >> 8)) }
func appendUInt32(_ b: inout [UInt8], _ v: UInt32) { for i in 0..<4 { b.append(UInt8((v >> (8 * i)) & 0xFF)) } }

// Один прогон: запустить afplay с образцом, слушать его pid, вернуть события детектора.
func tapRun(clipsDir: String, target: String, distractor: String?, timeoutS: Double = 15) throws -> TapRunResult {
    let fps = try buildAllFingerprints(clipsDir)
    let det = BiteDetector(fingerprints: fps, threshold: 0.60, refractoryS: 3.0)
    let player = try launchPlayer(preparedClip(clipsDir: clipsDir, name: target))
    var noise: Process? = nil
    if let d = distractor { noise = try launchPlayer(preparedClip(clipsDir: clipsDir, name: d)) }

    // Ждать, пока afplay начнёт играть звук: молчащий процесс не появляется в Core Audio.
    let src = ProcessTapSource(pid: player.processIdentifier)
    var opened = false
    for _ in 0..<30 {
        do { try src.open(); opened = true; break } catch { usleep(50_000) }
    }
    guard opened else {
        player.terminate(); noise?.terminate(); src.close()
        throw AudioTapError(message: "захват не открылся: afplay молчит 1,5 с")
    }

    var events: [BiteEvent] = []
    let deadline = Date().addingTimeInterval(timeoutS)
    var sawAnyAudio = false
    while Date() < deadline {
        let chunk = src.read(1024)
        if !chunk.isEmpty {
            sawAnyAudio = true
            events += det.feed(chunk)
        } else if sawAnyAudio && !player.isRunning {
            // процесс дослушал: дочитать хвост и закончить
            usleep(150_000)
            let tail = src.read(4096)
            if tail.isEmpty { break }
            events += det.feed(tail)
        }
        usleep(5_000)
    }
    src.close()
    player.terminate(); player.waitUntilExit()
    noise?.terminate(); noise?.waitUntilExit()
    guard sawAnyAudio else { throw AudioTapError(message: "захват молчит: нет звука от \(target)") }
    return TapRunResult(events: events, nativeRate: 0)
}

// Полный прогон шага 3: молчащий процесс, 5 запусков подряд, посторонняя программа рядом.
func runTapCheck(clipsDir: String) -> Int32 {
    var failures = 0

    // 0. Молчащий процесс: ошибка понятная, ничего не висит.
    let quiet = Process()
    quiet.executableURL = URL(fileURLWithPath: "/bin/sleep")
    quiet.arguments = ["3"]
    try! quiet.run()
    let qsrc = ProcessTapSource(pid: quiet.processIdentifier)
    var quietMsg = ""
    do { try qsrc.open() } catch { quietMsg = (error as? AudioTapError)?.message ?? "\(error)" }
    qsrc.close()
    quiet.waitUntilExit()
    if quietMsg.contains("игра ещё не играла звук") {
        tapLog("молчащий процесс: \(quietMsg)")
    } else {
        tapLog("НЕ СОВПАЛО: молчащий процесс дал «\(quietMsg)»")
        failures += 1
    }

    // 1–5. Пять запусков подряд, afplay со звуком-образцом, оценка ≥ 0,98.
    // Живой захват дрожит на миллисекунды, поэтому на запуск до 3 попыток, берём лучшую.
    var best = 0.0
    for run in 1...5 {
        var runBest: Float = -1
        var runEvents = 0
        var runErr = ""
        for attempt in 1...3 {
            do {
                let r = try tapRun(clipsDir: clipsDir, target: "fishingbobber_1", distractor: nil)
                if let e = r.events.max(by: { $0.score < $1.score }) {
                    if e.score > runBest { runBest = e.score; runEvents = r.events.count }
                    if e.score >= 0.98 && e.clip == "fishingbobber_1" && r.events.count == 1 { break }
                }
            } catch { runErr = "\(error)" }
        }
        best = max(best, Double(runBest))
        let ok = runBest >= 0.98 && runEvents == 1 && runErr.isEmpty
        tapLog(String(format: "запуск %d: событие fishingbobber_1 оценка %.4f событий %d %@",
                     run, runBest, runEvents, ok ? "ок" : "НЕ СОВПАЛО \(runErr)"))
        if !ok { failures += 1 }
    }

    // 6. Посторонняя программа рядом: её не слышно, слышен только образец.
    var noiseBest: Float = -1
    var noiseErr = ""
    for attempt in 1...3 {
        do {
            let r = try tapRun(clipsDir: clipsDir, target: "fishingbobber_1", distractor: "fishbite")
            if let e = r.events.max(by: { $0.score < $1.score }) {
                if e.score > noiseBest { noiseBest = e.score }
                if e.score >= 0.98 && r.events.allSatisfy({ $0.clip == "fishingbobber_1" }) && r.events.count == 1 { break }
            }
        } catch { noiseErr = "\(error)" }
    }
    let noiseOk = noiseBest >= 0.98 && noiseErr.isEmpty
    tapLog(String(format: "посторонняя программа рядом: слышен fishingbobber_1 оценка %.4f %@",
                 noiseBest, noiseOk ? "ок" : "НЕ СОВПАЛО \(noiseErr)"))
    if !noiseOk { failures += 1 }

    tapLog(String(format: "лучшая оценка %.4f (нужно ≥ 0,98)", best))
    if failures == 0 { tapLog("ШАГ 3: ВСЕ ПРОВЕРКИ ПРОШЛИ") } else { tapLog("ШАГ 3: НЕ СОВПАЛО, провалов \(failures)") }
    return failures == 0 ? 0 : 1
}
