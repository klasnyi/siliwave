// Быстрый поиск поплавка (correlate.swift) обязан давать ровно то же, что прямая формула. ./checks match
import Foundation

func runMatchCheck(_ pictures: String) -> Int32 {
    let templates = try! loadIconTemplates(asset("interact_icon"))
    let names = ["поплавок", "без_поплавка", "поплавок_большой_кадр", "серая_шестерёнка"]
    let frames = names.map { name in
        let i = try! loadPngRgba("\(pictures)/\(name).png")
        return (toBgr(i), i.width, i.height)
    }
    let cases = frames.indices.flatMap { i in [30, 42, 90].map { (i, $0) } }
    let part = Region(left: 0.38, top: 0.4, right: 0.62, bottom: 0.7)
    func all() -> [IconMatch] {
        onAllCores(cases.count) { n in
            let (i, size) = cases[n], f = frames[i]
            return iconMatch(f.0, fw: f.1, fh: f.2, template: templateForSize(templates, size), matchWidth: 1400, region: part)
        }
    }
    // Большой кадр считается плитками: шестерёнка на каждом стыке, у краёв и в углах.
    let gear = templateForSize(templates, 42), w = 1100, h = 620
    let places = [0, 340, 363, 384, 385, 386, 400, 490, 508, 769, 770, 900, 1058].flatMap { x in [0, 364, 385, 490, 578].map { (x, $0) } }
    var seed: UInt64 = 7
    let noise = (0..<w * h * 3).map { _ -> UInt8 in
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        return UInt8(60 + (seed >> 33) % 60)
    }
    func tiled() -> [IconMatch] {
        onAllCores(places.count) { n in
            var f = noise
            for y in 0..<42 { for x in 0..<42 where gear.mask[y * 42 + x] != 0 { for c in 0..<3 {
                f[((places[n].1 + y) * w + places[n].0 + x) * 3 + c] = gear.bgr[(y * 42 + x) * 3 + c]
            } } }
            return iconMatch(f, fw: w, fh: h, template: gear, matchWidth: w)
        }
    }
    let found = tiled()
    let missed = zip(places, found).filter { $0.0.0 + 21 != $0.1.x || $0.0.1 + 21 != $0.1.y || $0.1.score < 0.999 }
    for (p, m) in missed { print("НЕ СОВПАЛО: шестерёнка в \(p), найдена \(m)") }
    let fast = all()
    directMatchOnly = true
    let direct = all()
    directMatchOnly = false
    var bad = 0
    for (n, (a, b)) in zip(direct, fast).enumerated() where (a.x, a.y, a.score, a.gold) != (b.x, b.y, b.score, b.gold) {
        bad += 1
        print("НЕ СОВПАЛО: \(names[cases[n].0]), размер \(cases[n].1): прямой \(a), быстрый \(b)")
    }
    print("ПОИСК: с прямым счётом сверено \(cases.count), разошлось \(bad); на плитках \(places.count) мест, не найдено \(missed.count)")
    return bad + missed.count == 0 ? 0 : 1
}
