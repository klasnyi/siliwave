import AppKit
// Проверки шагов 1–3: печатает каждое несовпадение, код 1 при любом.
// ./checks [папка-клипы] [путь-к-эталонам.json] — шаги 1–2.
// ./checks tap [папка-клипы] — шаг 3 (захват звука, afplay).
// Самопроверка: ./checks <клипы> эталоны_испорченный.json → «НЕ СОВПАЛО: fishingbobber_1: оценка …».
import Foundation

// Запускать из папки проекта (это делает ./build.sh test)
let samples = "checks/samples"
assetsFolder = "assets"
let args = CommandLine.arguments
let defaultClips = asset("clips")

if args.count > 1 && args[1] == "tap" {
    let dir = args.count > 2 ? args[2] : defaultClips
    exit(runTapCheck(clipsDir: dir))
}

if args.count > 1 && args[1] == "match" { exit(runMatchCheck(samples)) }
if args.count > 1 && args[1] == "shell" { exit(runShellCheck()) }

if args.count > 1 && args[1] == "pond" { exit(runPondCheck(background: args.contains("bg"), quiet: args.contains("quiet"))) }

if args.count > 1 && args[1] == "region" {
    _ = NSApplication.shared
    Task { exit(await runRegionCheck()) }
    RunLoop.main.run()
}

if args.count > 1 && args[1] == "engine" {
    exit(runEngineCheck(log: { s in print(s); fflush(stdout) }))
}

if args.count > 1 && args[1] == "cfg" {
    _ = NSApplication.shared
    let sem = DispatchSemaphore(value: 0)
    var code: Int32 = 0
    Task {
        code = runCfgCheck(log: { s in print(s); fflush(stdout) })
        sem.signal()
    }
    while sem.wait(timeout: .now() + 0.05) == .timedOut {
        RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.05))
    }
    exit(code)
}

if args.count > 1 && args[1] == "win" {
    _ = NSApplication.shared
    let sem = DispatchSemaphore(value: 0)
    var code: Int32 = 0
    Task {
        code = await runWinCheck(log: { s in print(s); fflush(stdout) })
        sem.signal()
    }
    // Снимки ScreenCaptureKit требуют живой main run loop: крутим его, пока проверка не закончится
    while sem.wait(timeout: .now() + 0.05) == .timedOut {
        RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.05))
    }
    exit(code)
}

let clipsDir = args.count > 1 ? args[1] : defaultClips
let jsonPath = args.count > 2 ? args[2] : samples + "/эталоны.json"
let json = try! JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: jsonPath))) as! [String: Any]
var failures = 0

// --- Шаг 1: звук ---
let fps = try! buildAllFingerprints(clipsDir)
let clips = try! loadClips(clipsDir)
let p = defaultMel
let sound = json["звук"] as! [String: Any]
for name in clipNames {
    let y = clips[name]!
    let e = sound[name] as! [String: Any]
    let noSil = e["по_звуку_без_тишины"] as! [String: Any]
    let withSil = e["с_тишиной_впереди"] as! [String: Any]
    let framesGold = noSil["кадров_log_mel"] as! Int
    let gold100 = noSil["log_mel_кадр_100"] as! [Double]
    let silenceN = withSil["тишина_перед_звуком_отсчётов"] as! Int
    let scoreGold = withSil["оценка"] as! Double
    let onsetGold = withSil["начало_всплеска_с"] as! Double
    let eventsGold = withSil["событий_при_пороге_0.60"] as! Int
    let bestGold = withSil["лучший_образец"] as! String

    let nFrames = p.framesFor(y.count)
    let lm = logMel(y, p)
    var diff = 0.0
    for c in 0..<p.nMels { diff = max(diff, abs(Double(lm[100 * p.nMels + c]) - gold100[c])) }

    var stream = [Float](repeating: 0, count: silenceN)
    stream.append(contentsOf: y)
    let det = BiteDetector(fingerprints: fps, threshold: 0.60, refractoryS: 3.0)
    var events: [BiteEvent] = []
    var i = 0
    while i < stream.count {
        let end = min(i + 1024, stream.count)
        events += det.feed(Array(stream[i..<end]))
        i = end
    }
    let best = events.max(by: { $0.score < $1.score })
    var ok = true
    if nFrames != framesGold { print("НЕ СОВПАЛО: \(name): кадров \(nFrames), в эталоне \(framesGold)"); ok = false }
    if diff > 0.005 { print(String(format: "НЕ СОВПАЛО: %@: log_mel diff %.4f", name, diff)); ok = false }
    if events.count != eventsGold { print("НЕ СОВПАЛО: \(name): событий \(events.count), в эталоне \(eventsGold)"); ok = false }
    if let b = best {
        if b.clip != bestGold { print("НЕ СОВПАЛО: \(name): образец \(b.clip), в эталоне \(bestGold)"); ok = false }
        if abs(Double(b.score) - scoreGold) > 0.001 {
            print(String(format: "НЕ СОВПАЛО: %@: оценка %.4f, в эталоне %.4f", name, b.score, scoreGold)); ok = false
        }
        if abs(b.onset - onsetGold) > 0.01 { print(String(format: "НЕ СОВПАЛО: %@: начало %.4f, в эталоне %.4f", name, b.onset, onsetGold)); ok = false }
    } else { print("НЕ СОВПАЛО: \(name): событий нет"); ok = false }
    print(String(format: "%@: кадров %d (эталон %d), log_mel diff %.4f, оценка %.4f (эталон %.4f), начало %.4f с, событий %d",
                 name, nFrames, framesGold, diff, best?.score ?? -1, scoreGold, best?.onset ?? -1, events.count))
    if !ok { failures += 1 }
}
let detSil = BiteDetector(fingerprints: fps, threshold: 0.60, refractoryS: 3.0)
var silEvents = 0
var si = 0
let total = 66150
while si < total {
    let end = min(si + 1024, total)
    silEvents += detSil.feed([Float](repeating: 0, count: end - si)).count
    si = end
}
print("тишина 3 с: событий \(silEvents)")
if silEvents != 0 { failures += 1 }

// --- Шаг 2: картинки ---
let templates = try! loadIconTemplates(asset("interact_icon"))
let pic = json["картинка"] as! [String: Any]
for name in ["поплавок.png", "без_поплавка.png", "поплавок_большой_кадр.png", "серая_шестерёнка.png"] {
    let e = pic[name] as! [String: Any]
    let size = e["размер"] as! Int
    let matchWidth = (e["кадр_уменьшен_до_ширины"] as? Int) ?? 1920
    let tmpl = templateForSize(templates, size)
    let img = try! loadPngRgba(samples + "/" + name)
    let bgr = toBgr(img)
    let m = iconMatch(bgr, fw: img.width, fh: img.height, template: tmpl, matchWidth: matchWidth)
    let acceptedGold = e["принято_при_пороге_0.75"] as! Bool
    let cx = e["центр_x"] as! Int, cy = e["центр_y"] as! Int
    let sc = e["оценка"] as! Double, go = e["золотистость"] as! Double
    var ok = true
    if abs(m.x - cx) > 1 || abs(m.y - cy) > 1 { print("НЕ СОВПАЛО: \(name): центр (\(m.x),\(m.y)), в эталоне (\(cx),\(cy))"); ok = false }
    if abs(Double(m.score) - sc) > 0.02 { print(String(format: "НЕ СОВПАЛО: %@: оценка %.4f, в эталоне %.4f", name, m.score, sc)); ok = false }
    if abs(Double(m.gold) - go) > 0.01 { print(String(format: "НЕ СОВПАЛО: %@: золотистость %.4f, в эталоне %.4f", name, m.gold, go)); ok = false }
    if m.accepted(0.75) != acceptedGold { print("НЕ СОВПАЛО: \(name): принято \(m.accepted(0.75)), в эталоне \(acceptedGold)"); ok = false }
    print(String(format: "%@: центр (%d,%d) оценка %.4f золотистость %.4f принято %@ (эталон: %@)",
                 name, m.x, m.y, m.score, m.gold, m.accepted(0.75) ? "да" : "нет", acceptedGold ? "да" : "нет"))
    if !ok { failures += 1 }
}

// --- Шаг 2: первый поиск ---
let search = json["первый_поиск"] as! [String: Any]
for name in ["поплавок.png", "поплавок_большой_кадр.png", "без_поплавка.png", "серая_шестерёнка.png"] {
    let e = search[name] as! [String: Any]
    let z = e["рамка_лево_верх_право_низ"] as! [Double]
    let zone = Region(left: z[0], top: z[1], right: z[2], bottom: z[3])
    let img = try! loadPngRgba(samples + "/" + name)
    let bgr = toBgr(img)
    let t0 = Date()
    let cal = calibrateIconScale(bgr, fw: img.width, fh: img.height, templates: templates, zone: zone, matchWidth: 1600, probeWidth: 1400)
    let dt = Date().timeIntervalSince(t0)
    let foundGold = e["найдено"] as! Bool
    let sizeGold = e["размер"] as! Int
    let cx = e["центр_x"] as! Int, cy = e["центр_y"] as! Int
    let sc = e["оценка"] as! Double, pr = e["выраженность"] as! Double
    var ok = true
    if cal.valid != foundGold { print("НЕ СОВПАЛО: \(name): найдено \(cal.valid), в эталоне \(foundGold)"); ok = false }
    if abs(cal.iconSizePx - sizeGold) > 1 { print("НЕ СОВПАЛО: \(name): размер \(cal.iconSizePx), в эталоне \(sizeGold)"); ok = false }
    if abs(cal.x - cx) > 2 || abs(cal.y - cy) > 2 { print("НЕ СОВПАЛО: \(name): центр (\(cal.x),\(cal.y)), в эталоне (\(cx),\(cy))"); ok = false }
    if abs(Double(cal.score) - sc) > 0.03 { print(String(format: "НЕ СОВПАЛО: %@: оценка %.4f, в эталоне %.4f", name, cal.score, sc)); ok = false }
    if abs(Double(cal.prominence) - pr) > 0.03 { print(String(format: "НЕ СОВПАЛО: %@: выраженность %.4f, в эталоне %.4f", name, cal.prominence, pr)); ok = false }
    if name == "поплавок_большой_кадр.png" {
        print(String(format: "время первого поиска на большом кадре: %.2f с (у исходника 2.2)", dt))
        if dt > 3.0 { print("НЕ СОВПАЛО: время первого поиска больше 3 с"); ok = false }
    }
    print(String(format: "%@: размер %d центр (%d,%d) оценка %.4f выраженность %.4f найдено %@ (эталон: %d (%d,%d) %.4f %.4f %@)",
                 name, cal.iconSizePx, cal.x, cal.y, cal.score, cal.prominence, cal.valid ? "да" : "нет",
                 sizeGold, cx, cy, sc, pr, foundGold ? "да" : "нет"))
    if !ok { failures += 1 }
}

if failures == 0 { print("ВСЕ ПРОВЕРКИ ПРОШЛИ") } else { print("НЕ СОВПАЛО: провалов \(failures)"); exit(1) }
