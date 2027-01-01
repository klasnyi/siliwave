// Поиск шестерёнки: шаблоны, рамки, masked TM_CCOEFF_NORMED, первый поиск.
import Foundation
import Accelerate

struct IconTemplate {
    var nativeSize: Int
    var size: Int
    var bgr: [UInt8]  // size*size*3
    var mask: [UInt8] // size*size, 255 где полностью непрозрачно
}

let iconNativeSizes = [29, 42, 53, 79, 103]

func loadIconTemplates(_ dir: String) throws -> [IconTemplate] {
    try iconNativeSizes.map { n in
        let img = try loadPngRgba("\(dir)/interact_gold_\(n).png")
        var bgr = [UInt8](repeating: 0, count: n * n * 3)
        var mask = [UInt8](repeating: 0, count: n * n)
        for i in 0..<(n * n) {
            bgr[3 * i] = img.rgba[4 * i + 2]
            bgr[3 * i + 1] = img.rgba[4 * i + 1]
            bgr[3 * i + 2] = img.rgba[4 * i]
            mask[i] = img.rgba[4 * i + 3] == 255 ? 255 : 0
        }
        return IconTemplate(nativeSize: n, size: n, bgr: bgr, mask: mask)
    }
}

func resizeTemplate(_ t: IconTemplate, _ size: Int) -> IconTemplate {
    if size == t.size { return t }
    let bgr: [UInt8]
    if size < t.size {
        bgr = resizeAreaBgr(t.bgr, srcW: t.size, srcH: t.size, dstW: size, dstH: size)
    } else {
        bgr = resizeCubicBgr(t.bgr, srcW: t.size, srcH: t.size, dstW: size, dstH: size)
    }
    let mask = resizeNearestMask(t.mask, srcW: t.size, srcH: t.size, dstW: size, dstH: size)
    return IconTemplate(nativeSize: t.nativeSize, size: size, bgr: bgr, mask: mask)
}

// Маленький нативный шаблон не уже `size`; если все меньше — самый большой.
func templateForSize(_ templates: [IconTemplate], _ size: Int) -> IconTemplate {
    let sorted = templates.sorted { $0.nativeSize < $1.nativeSize }
    let chosen = sorted.first { $0.nativeSize >= size } ?? sorted.last!
    return resizeTemplate(chosen, size)
}

struct Region {
    var left, top, right, bottom: Double
    func toBox(_ w: Int, _ h: Int) -> (Int, Int, Int, Int) {
        let x0 = Int(left * Double(w))
        let y0 = Int(top * Double(h))
        let x1 = min(w, max(x0 + 1, Int((right * Double(w)).rounded(.toNearestOrEven))))
        let y1 = min(h, max(y0 + 1, Int((bottom * Double(h)).rounded(.toNearestOrEven))))
        return (x0, y0, x1, y1)
    }
    static func around(_ x: Int, _ y: Int, _ w: Int, _ h: Int, margin: Double = 0.10) -> Region {
        let fx = min(max(Double(x) / Double(w), 0), 1)
        let fy = min(max(Double(y) / Double(h), 0), 1)
        return Region(left: max(0, fx - margin), top: max(0, fy - margin),
                      right: min(1, fx + margin), bottom: min(1, fy + margin))
    }
}

let fullRegion = Region(left: 0, top: 0, right: 1, bottom: 1)

struct IconMatch {
    var score: Float
    var gold: Float
    var x: Int
    var y: Int
    var size: Int
    func accepted(_ threshold: Float) -> Bool { score >= threshold && gold >= goldMin }
}

let noMatch: Float = -1.0
// Кэш resizeTemplate по (native size, tsize): шаблон для данного tsize не пересчитывать.
var templateResizeCache: [Int: IconTemplate] = [:]
let templateResizeLock = NSLock() // размеры считаются на нескольких ядрах сразу
func cachedResizeTemplate(_ t: IconTemplate, _ size: Int) -> IconTemplate {
    if size == t.size { return t }
    let key = t.nativeSize * 100000 + size
    templateResizeLock.lock(); defer { templateResizeLock.unlock() }
    if let c = templateResizeCache[key] { return c }
    let r = resizeTemplate(t, size)
    templateResizeCache[key] = r
    return r
}
let goldMin: Float = 0.12
let minTemplatePx = 12

// Кадр как три float-плоскости B,G,R плюс их квадраты.
struct CropFloats {
    var w, h: Int
    var i0, i1, i2: [Float]
    var s0, s1, s2: [Float]
    let spectrum: CropSpectrum
}

func makeCropFloats(_ bgr: [UInt8], w: Int, h: Int) -> CropFloats {
    let n = w * h
    var i0 = [Float](repeating: 0, count: n)
    var i1 = [Float](repeating: 0, count: n)
    var i2 = [Float](repeating: 0, count: n)
    for p in 0..<n {
        i0[p] = Float(bgr[3 * p])
        i1[p] = Float(bgr[3 * p + 1])
        i2[p] = Float(bgr[3 * p + 2])
    }
    return CropFloats(w: w, h: h, i0: i0, i1: i1, i2: i2,
                      s0: i0.map { $0 * $0 }, s1: i1.map { $0 * $0 }, s2: i2.map { $0 * $0 }, spectrum: CropSpectrum(w: w, h: h))
}

/// Только для проверки: считать всё прямой формулой.
var directMatchOnly = false

/// Считает по номеру на всех ядрах, ответы — по порядку.
func onAllCores<T>(_ count: Int, _ body: (Int) -> T) -> [T] {
    var out = [T?](repeating: nil, count: count)
    out.withUnsafeMutableBufferPointer { slots in
        let to = UncheckedBox(slots)
        withoutActuallyEscaping(body) { body in
            let work = UncheckedBox(body)
            DispatchQueue.concurrentPerform(iterations: count) { to.value[$0] = work.value($0) }
        }
    }
    return out.map { $0! }
}

// Ядро masked TM_CCOEFF_NORMED по уменьшенному кропу.

func iconMatchCore(_ cf: CropFloats, cw: Int, ch: Int, scale: Double, x0: Int, y0: Int,
                   template: IconTemplate) -> IconMatch {
    let tsize = Int((Double(template.size) * scale).rounded(.toNearestOrEven))
    if tsize < minTemplatePx || ch < tsize || cw < tsize {
        return IconMatch(score: noMatch, gold: 0, x: -1, y: -1, size: template.size)
    }
    let t = cachedResizeTemplate(template, tsize)
    let n = tsize * tsize
    var M: Float = 0
    var sumT = [Float](repeating: 0, count: 3)
    for i in 0..<n where t.mask[i] != 0 {
        M += 1
        for c in 0..<3 { sumT[c] += Float(t.bgr[3 * i + c]) }
    }
    let muT = [sumT[0] / M, sumT[1] / M, sumT[2] / M]
    var qt: Float = 0
    var ptDX = [Int](repeating: 0, count: n)
    var ptT = [Float](repeating: 0, count: n * 3)
    var ptCount = [Int](repeating: 0, count: tsize)
    for dy in 0..<tsize {
        var c = 0
        for dx in 0..<tsize {
            let i = dy * tsize + dx
            if t.mask[i] == 0 { continue }
            let t0 = Float(t.bgr[3 * i]) - muT[0]
            let t1 = Float(t.bgr[3 * i + 1]) - muT[1]
            let t2 = Float(t.bgr[3 * i + 2]) - muT[2]
            qt += t0 * t0 + t1 * t1 + t2 * t2
            ptDX[dy * tsize + c] = dx
            ptT[(dy * tsize + c) * 3] = t0
            ptT[(dy * tsize + c) * 3 + 1] = t1
            ptT[(dy * tsize + c) * 3 + 2] = t2
            c += 1
        }
        ptCount[dy] = c
    }
    let wp = cw - tsize + 1, hp = ch - tsize + 1
    let npos = hp * wp
    var scores = [Float](repeating: noMatch, count: npos)
    var golds = [Float](repeating: 0, count: npos)
    /// Одно место прямой формулой, в том же порядке сложения, что и ниже.
    func exact(_ x: Int, _ y: Int) -> (score: Float, gold: Float) {
        var i = (Float(0), Float(0), Float(0)), q = i, c = i
        for dy in 0..<tsize {
            for pi in 0..<ptCount[dy] {
                let at = (y + dy) * cw + x + ptDX[dy * tsize + pi], tp = (dy * tsize + pi) * 3
                i.0 += cf.i0[at]; i.1 += cf.i1[at]; i.2 += cf.i2[at]
                q.0 += cf.s0[at]; q.1 += cf.s1[at]; q.2 += cf.s2[at]
                c.0 += ptT[tp] * cf.i0[at]; c.1 += ptT[tp + 1] * cf.i1[at]; c.2 += ptT[tp + 2] * cf.i2[at]
            }
        }
        let denom = ((q.0 - i.0 * i.0 / M) + (q.1 - i.1 * i.1 / M) + (q.2 - i.2 * i.2 / M)) * qt
        return (denom > 0 ? (c.0 + c.1 + c.2) / sqrt(denom) : noMatch, (i.2 - i.0) / (255 * M))
    }
    func found(_ x: Int, _ y: Int, _ score: Float, _ gold: Float) -> IconMatch {
        IconMatch(score: min(1.0, score), gold: gold,
                  x: x0 + Int(((Double(x) + Double(tsize) / 2.0) / scale).rounded(.toNearestOrEven)),
                  y: y0 + Int(((Double(y) + Double(tsize) / 2.0) / scale).rounded(.toNearestOrEven)), size: template.size)
    }
    if !directMatchOnly && spectrumPays(cf.spectrum, positions: npos, points: Int(M), side: tsize) {
        scores.withUnsafeMutableBufferPointer { s in
            golds.withUnsafeMutableBufferPointer { g in
                spectrumScores(cf, t, mu: muT, qt: qt, points: M, scores: s.baseAddress!, golds: g.baseAddress!)
            }
        }
        let anyValid = golds.contains { $0 >= goldMin }
        // лучшие места по быстрому счёту, точная оценка решает между ними
        var top: [(at: Int, ranked: Float)] = []
        for idx in 0..<npos {
            let ranked = anyValid && golds[idx] < goldMin ? noMatch : scores[idx]
            if top.count == 32 && ranked <= top[31].ranked { continue }
            let place = top.firstIndex { $0.ranked < ranked } ?? top.count
            top.insert((idx, ranked), at: place)
            if top.count > 32 { top.removeLast() }
        }
        var best = (ranked: -Float.infinity, match: found(0, 0, noMatch, 0))
        for idx in top.map(\.at).sorted() {
            let e = exact(idx % wp, idx / wp)
            let ranked = anyValid && e.gold < goldMin ? noMatch : e.score
            if ranked > best.ranked { best = (ranked, found(idx % wp, idx / wp, e.score, e.gold)) }
        }
        return best.match
    }
    // Девять накопителей в одной непрерывной памяти.
    let acc = UnsafeMutablePointer<Float>.allocate(capacity: 9 * npos)
    acc.initialize(repeating: Float(0), count: 9 * npos)
    cf.i0.withUnsafeBufferPointer { b0 in
    cf.i1.withUnsafeBufferPointer { b1 in
    cf.i2.withUnsafeBufferPointer { b2 in
    cf.s0.withUnsafeBufferPointer { q0 in
    cf.s1.withUnsafeBufferPointer { q1 in
    cf.s2.withUnsafeBufferPointer { q2 in
    ptDX.withUnsafeBufferPointer { pdb in
    ptT.withUnsafeBufferPointer { ptb in
        let p0 = b0.baseAddress!, p1 = b1.baseAddress!, p2 = b2.baseAddress!
        let s0 = q0.baseAddress!, s1 = q1.baseAddress!, s2 = q2.baseAddress!
        let pdbb = pdb.baseAddress!, ptbb = ptb.baseAddress!
        for y in 0..<hp {
            let r0 = acc + y * wp, r1 = r0 + npos, r2 = r1 + npos
            let r3 = r2 + npos, r4 = r3 + npos, r5 = r4 + npos
            let r6 = r5 + npos, r7 = r6 + npos, r8 = r7 + npos
            for dy in 0..<tsize {
                let rbase = (y + dy) * cw
                let cnt = ptCount[dy]
                let dxp = pdbb + dy * tsize
                let tp = ptbb + dy * tsize * 3
                for pi in 0..<cnt {
                    let base = rbase + dxp[pi]
                    let t0 = tp[pi * 3], t1 = tp[pi * 3 + 1], t2 = tp[pi * 3 + 2]
                    let i0 = p0 + base, i1 = p1 + base, i2 = p2 + base
                    let q0 = s0 + base, q1 = s1 + base, q2 = s2 + base
                    for x in 0..<wp {
                        let a0 = i0[x], a1 = i1[x], a2 = i2[x]
                        r0[x] += a0; r1[x] += a1; r2[x] += a2
                        let b0 = q0[x], b1 = q1[x], b2 = q2[x]
                        r3[x] += b0; r4[x] += b1; r5[x] += b2
                        r6[x] += t0 * a0; r7[x] += t1 * a1; r8[x] += t2 * a2
                    }
                }
            }
        }
    }}}}}}}}
    for idx in 0..<npos {
        let sI0 = acc[idx], sI1 = acc[npos + idx], sI2 = acc[2 * npos + idx]
        let sQ0 = acc[3 * npos + idx], sQ1 = acc[4 * npos + idx], sQ2 = acc[5 * npos + idx]
        let dc = (sQ0 - sI0 * sI0 / M) + (sQ1 - sI1 * sI1 / M) + (sQ2 - sI2 * sI2 / M)
        let denom = dc * qt
        scores[idx] = denom > 0 ? (acc[6 * npos + idx] + acc[7 * npos + idx] + acc[8 * npos + idx]) / sqrt(denom) : noMatch
        golds[idx] = (sI2 - sI0) / (255 * M)
    }
    acc.deallocate()
    let anyValid = golds.contains { $0 >= goldMin }
    var bestRanked = -Float.infinity
    var blx = 0, bly = 0
    for y in 0..<hp {
        for x in 0..<wp {
            let idx = y * wp + x
            let ranked = anyValid ? (golds[idx] >= goldMin ? scores[idx] : noMatch) : scores[idx]
            if ranked > bestRanked { bestRanked = ranked; blx = x; bly = y }
        }
    }
    let bidx = bly * wp + blx
    return found(blx, bly, scores[bidx], golds[bidx])
}

// Публичный путь: кадр -> вырезка -> уменьшение -> ядро.
func iconMatch(_ frameBgr: [UInt8], fw: Int, fh: Int, template: IconTemplate,
               matchWidth: Int, region: Region? = nil, fullWidth: Int? = nil) -> IconMatch {
    // вырезка уменьшается так же, как уменьшилось бы всё окно
    let scale = min(1.0, Double(matchWidth) / Double(max(1, fullWidth ?? fw)))
    let tsize = Int((Double(template.size) * scale).rounded(.toNearestOrEven))
    if tsize < minTemplatePx || fw < 1 || fh < 1 {
        return IconMatch(score: noMatch, gold: 0, x: -1, y: -1, size: template.size)
    }
    let (x0, y0, x1, y1) = (region ?? fullRegion).toBox(fw, fh)
    let cw0 = x1 - x0, ch0 = y1 - y0
    var crop = [UInt8](repeating: 0, count: cw0 * ch0 * 3)
    for r in 0..<ch0 {
        for c in 0..<cw0 {
            let s = ((y0 + r) * fw + x0 + c) * 3
            let d = (r * cw0 + c) * 3
            crop[d] = frameBgr[s]
            crop[d + 1] = frameBgr[s + 1]
            crop[d + 2] = frameBgr[s + 2]
        }
    }
    var cw = cw0, ch = ch0
    if scale < 1.0 {
        let dw = max(1, Int((Double(cw) * scale).rounded(.toNearestOrEven)))
        let dh = max(1, Int((Double(ch) * scale).rounded(.toNearestOrEven)))
        crop = resizeAreaBgr(crop, srcW: cw, srcH: ch, dstW: dw, dstH: dh)
        cw = dw
        ch = dh
    }
    let cf = makeCropFloats(crop, w: cw, h: ch)
    return iconMatchCore(cf, cw: cw, ch: ch, scale: scale, x0: x0, y0: y0, template: template)
}

func rankedOf(_ m: IconMatch) -> Float { m.gold >= goldMin ? m.score : noMatch }

struct Calibration {
    var iconSizePx: Int
    var score: Float
    var x: Int
    var y: Int
    var gold: Float
    var prominence: Float
    var valid: Bool { gold >= goldMin && score >= 0.75 && prominence >= 0.25 }
}

let probeSizes = [23, 26, 30, 35, 42, 50, 60, 72, 88, 104]
let calibMinSize = 18
let sizePenalty: Double = 1.0
let calibAnchors = 3
let offScale = [0.8, 1.25]
let prominenceMin: Float = 0.25

func calibrateIconScale(_ frameBgr: [UInt8], fw: Int, fh: Int, templates: [IconTemplate],
                        zone: Region, matchWidth: Int = 1600, probeWidth: Int = 1400,
                        progress: ((Double, IconMatch?) -> Void)? = nil) -> Calibration {
    if fw < 1 || fh < 1 { return Calibration(iconSizePx: calibMinSize, score: noMatch, x: -1, y: -1, gold: 0, prominence: 0) }
    let sizes = Array(calibMinSize...127)
    let pad = 127 + 48
    var tCache: [Int: IconTemplate] = [:]
    func tmpl(_ side: Int) -> IconTemplate {
        if let t = tCache[side] { return t }
        let t = templateForSize(templates, side)
        tCache[side] = t
        return t
    }
    // Кэш вырезки на область: кадр уменьшают один раз на region.
    let scale = min(1.0, Double(matchWidth) / Double(fw))
    struct CachedCrop { var cf: CropFloats; var cw, ch, x0, y0: Int }
    var cropCache: [String: CachedCrop] = [:]
    func cachedCrop(_ region: Region) -> CachedCrop {
        let (x0, y0, x1, y1) = region.toBox(fw, fh)
        let key = "\(x0),\(y0),\(x1),\(y1)"
        if let c = cropCache[key] { return c }
        let cw0 = x1 - x0, ch0 = y1 - y0
        var crop = [UInt8](repeating: 0, count: cw0 * ch0 * 3)
        for r in 0..<ch0 {
            for c in 0..<cw0 {
                let s = ((y0 + r) * fw + x0 + c) * 3
                let d = (r * cw0 + c) * 3
                crop[d] = frameBgr[s]
                crop[d + 1] = frameBgr[s + 1]
                crop[d + 2] = frameBgr[s + 2]
            }
        }
        var cw = cw0, ch = ch0
        if scale < 1.0 {
            let dw = max(1, Int((Double(cw) * scale).rounded(.toNearestOrEven)))
            let dh = max(1, Int((Double(ch) * scale).rounded(.toNearestOrEven)))
            crop = resizeAreaBgr(crop, srcW: cw, srcH: ch, dstW: dw, dstH: dh)
            cw = dw
            ch = dh
        }
        let c = CachedCrop(cf: makeCropFloats(crop, w: cw, h: ch), cw: cw, ch: ch, x0: x0, y0: y0)
        cropCache[key] = c
        return c
    }
    func run(_ side: Int, _ region: Region) -> IconMatch {
        let t = tmpl(side)
        let cc = cachedCrop(region)
        return iconMatchCore(cc.cf, cw: cc.cw, ch: cc.ch, scale: scale, x0: cc.x0, y0: cc.y0, template: t)
    }
    // Пробы ищут только примерное место — считаем их на уменьшенном кадре.
    let probeScale = min(1.0, Double(probeWidth) / Double(fw))
    var probeCache: [String: CachedCrop] = [:]
    func runProbe(_ side: Int) -> IconMatch {
        let t = tmpl(side)
        let (x0, y0, x1, y1) = zone.toBox(fw, fh)
        let key = "p\(x0),\(y0),\(x1),\(y1)"
        let cc: CachedCrop
        if let c = probeCache[key] { cc = c }
        else {
            let cw0 = x1 - x0, ch0 = y1 - y0
            var crop = [UInt8](repeating: 0, count: cw0 * ch0 * 3)
            for r in 0..<ch0 { for c in 0..<cw0 {
                let s = ((y0 + r) * fw + x0 + c) * 3; let d = (r * cw0 + c) * 3
                crop[d] = frameBgr[s]; crop[d+1] = frameBgr[s+1]; crop[d+2] = frameBgr[s+2]
            }}
            let dw = max(1, Int((Double(cw0) * probeScale).rounded(.toNearestOrEven)))
            let dh = max(1, Int((Double(ch0) * probeScale).rounded(.toNearestOrEven)))
            crop = resizeAreaBgr(crop, srcW: cw0, srcH: ch0, dstW: dw, dstH: dh)
            let c = CachedCrop(cf: makeCropFloats(crop, w: dw, h: dh), cw: dw, ch: dh, x0: x0, y0: y0)
            probeCache[key] = c; cc = c
        }
        return iconMatchCore(cc.cf, cw: cc.cw, ch: cc.ch, scale: probeScale, x0: cc.x0, y0: cc.y0, template: t)
    }
    for side in probeSizes + sizes { _ = tmpl(side) } // дальше кэши только читаются
    let probes = [runProbe(probeSizes[0])] + onAllCores(probeSizes.count - 1) { runProbe(probeSizes[$0 + 1]) }
    func bestGold(_ all: [IconMatch]) -> IconMatch? { all.filter { rankedOf($0) > noMatch }.max { $0.score < $1.score } }
    progress?(0.5, bestGold(probes))
    // Сортировка по ranked убыв., устойчивая (как Python sort).
    let order = Array(0..<probes.count).sorted { a, b in
        let ra = rankedOf(probes[a]), rb = rankedOf(probes[b])
        if ra != rb { return ra > rb }
        return a < b
    }
    var spots: [(Int, Int)] = []
    for oi in order {
        let m = probes[oi]
        if rankedOf(m) <= noMatch { continue }
        if spots.allSatisfy({ abs(m.x - $0.0) > pad || abs(m.y - $0.1) > pad }) {
            spots.append((m.x, m.y))
        }
        if spots.count == calibAnchors { break }
    }
    if spots.isEmpty {
        spots = [(Int(((zone.left + zone.right) / 2 * Double(fw)).rounded(.toNearestOrEven)),
                  Int(((zone.top + zone.bottom) / 2 * Double(fh)).rounded(.toNearestOrEven)))]
    }
    var bestSide = sizes[0]
    var best: IconMatch? = nil
    var bestKey = -Double.infinity
    var bestRegion = zone
    for (n, (ax, ay)) in spots.enumerated() {
        let region = Region(
            left: max(zone.left, Double(ax - pad) / Double(fw)),
            top: max(zone.top, Double(ay - pad) / Double(fh)),
            right: min(zone.right, Double(ax + pad) / Double(fw)),
            bottom: min(zone.bottom, Double(ay + pad) / Double(fh)))
        _ = cachedCrop(region)
        let matches = onAllCores(sizes.count) { run(sizes[$0], region) }
        progress?(0.5 + 0.5 * Double(n + 1) / Double(spots.count), bestGold(probes + matches))
        for (side, m) in zip(sizes, matches) {
            let key = Double(rankedOf(m)) - sizePenalty / Double(side)
            if key > bestKey {
                bestSide = side
                best = m
                bestKey = key
                bestRegion = region
            }
        }
    }
    let bm = best!
    var off: [Float] = []
    for k in offScale {
        let s = run(max(1, Int((Double(bestSide) * k).rounded(.toNearestOrEven))), bestRegion).score
        if s > noMatch { off.append(s) }
    }
    let prominence = (!off.isEmpty && bm.score > noMatch) ? bm.score - off.max()! : 0.0
    return Calibration(iconSizePx: bestSide, score: bm.score, x: bm.x, y: bm.y,
                       gold: bm.gold, prominence: prominence)
}

extension Calibration {
    func suggestedThreshold() -> Float {
        let r = ((score - 0.10) * 100).rounded(.toNearestOrEven) / 100
        return min(0.9, max(0.6, r))
    }
    func shortfall() -> String {
        var short: [String] = []
        if gold < goldMin { short.append(String(format: "золотистость %.2f ниже %.2f", Double(gold), Double(goldMin))) }
        if score < 0.75 { short.append(String(format: "оценка %.2f ниже 0.75", Double(score))) }
        if prominence < prominenceMin { short.append(String(format: "выраженность %.2f ниже %.2f", Double(prominence), Double(prominenceMin))) }
        return short.joined(separator: ", ")
    }
}

// IconSearch как vision/search.py: захват на всём кадре, потом слежение в рамке.
final class IconSearch {
    let matcher: EngineMatcher
    let threshold: Float
    var margin = 0.10
    var lostAfter = 3
    var region: Region? = nil
    private var misses = 0
    init(matcher: EngineMatcher, threshold: Float) {
        self.matcher = matcher
        self.threshold = threshold
    }
    func reset() { region = nil; misses = 0 }
    func step(_ frame: CapturedFrame, _ zone: Region?) -> (String, IconMatch) {
        let phase = region != nil ? "track" : "acquire"
        let match = matcher.match(frame, region: region ?? zone, fullWidth: frame.width)
        if match.accepted(threshold) {
            region = Region.around(match.x, match.y, frame.width, frame.height, margin: margin)
            misses = 0
        } else if region != nil {
            misses += 1
            if misses >= lostAfter { reset() }
        }
        return (phase, match)
    }
}

// Зона поиска как gui/zone.py: углы тянут, середина двигает.
let zoneMinSide = 0.1
let zoneCorners = ["nw", "ne", "sw", "se"]
func zoneResize(_ zone: Region, corner: String, fx: Double, fy: Double) -> Region {
    var left = zone.left, top = zone.top, right = zone.right, bottom = zone.bottom
    if corner.contains("w") { left = min(max(fx, 0.0), right - zoneMinSide) }
    else { right = min(max(fx, left + zoneMinSide), 1.0) }
    if corner.contains("n") { top = min(max(fy, 0.0), bottom - zoneMinSide) }
    else { bottom = min(max(fy, top + zoneMinSide), 1.0) }
    return Region(left: left, top: top, right: right, bottom: bottom)
}
func zonePan(_ zone: Region, dfx: Double, dfy: Double) -> Region {
    let w = zone.right - zone.left, h = zone.bottom - zone.top
    let left = min(max(zone.left + dfx, 0.0), 1.0 - w)
    let top = min(max(zone.top + dfy, 0.0), 1.0 - h)
    return Region(left: left, top: top, right: min(1.0, left + w), bottom: min(1.0, top + h))
}
func zoneGrip(_ zone: Region, fx: Double, fy: Double, rx: Double, ry: Double) -> String? {
    for corner in zoneCorners {
        let cx = corner.contains("w") ? zone.left : zone.right
        let cy = corner.contains("n") ? zone.top : zone.bottom
        if abs(fx - cx) <= rx && abs(fy - cy) <= ry { return corner }
    }
    if zone.left <= fx && fx <= zone.right && zone.top <= fy && fy <= zone.bottom { return "move" }
    return nil
}
