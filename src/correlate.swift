// Быстрый счёт тех же девяти сумм, что в iconMatchCore: через преобразование Фурье по плиткам, на всех
// ядрах. Нужен, потому что macOS отдаёт быстрые ядра игре, а остальным программам — медленные.
// Отсюда берётся только место; оценку в нём iconMatchCore считает прежней прямой формулой.
import Accelerate

private let plan = vDSP_create_fftsetup(9, FFTRadix(kFFTRadix2))!
private let largestTemplate = 128

final class Plane {
    let split: DSPSplitComplex
    let count: Int
    init(_ count: Int) {
        self.count = count
        let p = UnsafeMutablePointer<Float>.allocate(capacity: count * 2)
        p.initialize(repeating: 0, count: count * 2)
        split = DSPSplitComplex(realp: p, imagp: p + count)
    }
    deinit { split.realp.deallocate() }
    func transform(_ log2n: vDSP_Length, _ direction: Int32) {
        var s = split
        vDSP_fft2d_zip(plan, &s, 1, 0, log2n, log2n, FFTDirection(direction))
    }
    /// self += conj(k) * a
    func add(_ a: Plane, conj k: Plane) {
        var x = k.split, y = a.split, z = split, out = split
        vDSP_zvcma(&x, 1, &y, 1, &z, 1, &out, 1, vDSP_Length(count))
    }
}

/// Кадр, разложенный по частотам: один раз на вырезку, для всех размеров шестерёнки.
final class CropSpectrum {
    struct Tile { let x, y: Int; let bg, rq: Plane } // B + iG и R + i(B²+G²+R²)
    let log2n: vDSP_Length
    let n, step, across, down: Int
    private let lock = NSLock()
    private var made: [Tile]?

    init(w: Int, h: Int) {
        log2n = max(w, h) <= 256 ? 8 : 9
        let n = 1 << Int(log2n), step = n - largestTemplate + 1
        func tiles(_ side: Int) -> Int { side <= n ? 1 : (side - n + step - 1) / step + 1 }
        self.n = n; self.step = step
        across = tiles(w); down = tiles(h)
    }

    func tiles(_ cf: CropFloats) -> [Tile] {
        lock.lock(); defer { lock.unlock() }
        if let made { return made }
        var out = [Tile?](repeating: nil, count: across * down)
        out.withUnsafeMutableBufferPointer { slots in
            let slots = UncheckedBox(slots)
            DispatchQueue.concurrentPerform(iterations: across * down) { i in
                slots.value[i] = makeTile(cf, (i % across) * step, (i / across) * step)
            }
        }
        made = out.map { $0! }
        return made!
    }

    private func makeTile(_ cf: CropFloats, _ x0: Int, _ y0: Int) -> Tile {
        let bg = Plane(n * n), rq = Plane(n * n)
        for y in 0..<min(n, cf.h - y0) {
            for x in 0..<min(n, cf.w - x0) {
                let s = (y0 + y) * cf.w + x0 + x, d = y * n + x
                let b = cf.i0[s] - 128, g = cf.i1[s] - 128, r = cf.i2[s] - 128 // сдвиг бережёт точность
                bg.split.realp[d] = b; bg.split.imagp[d] = g
                rq.split.realp[d] = r; rq.split.imagp[d] = b * b + g * g + r * r
            }
        }
        bg.transform(log2n, Int32(FFT_FORWARD)); rq.transform(log2n, Int32(FFT_FORWARD))
        return Tile(x: x0, y: y0, bg: bg, rq: rq)
    }
}

struct UncheckedBox<T>: @unchecked Sendable { let value: T; init(_ v: T) { value = v } }

private struct TemplateSpectrum { let mask, bg, r: Plane }

private func templateSpectrum(_ n: Int, _ log2n: vDSP_Length, _ t: IconTemplate, _ mu: [Float]) -> TemplateSpectrum {
    let out = TemplateSpectrum(mask: Plane(n * n), bg: Plane(n * n), r: Plane(n * n))
    for y in 0..<t.size {
        for x in 0..<t.size where t.mask[y * t.size + x] != 0 {
            let s = (y * t.size + x) * 3, d = y * n + x
            out.mask.split.realp[d] = 1
            out.bg.split.realp[d] = Float(t.bgr[s]) - mu[0]
            out.bg.split.imagp[d] = Float(t.bgr[s + 1]) - mu[1]
            out.r.split.realp[d] = Float(t.bgr[s + 2]) - mu[2]
        }
    }
    for p in [out.mask, out.bg, out.r] { p.transform(log2n, Int32(FFT_FORWARD)) }
    return out
}

/// Выгоднее ли плитки прямого счёта.
func spectrumPays(_ s: CropSpectrum, positions: Int, points: Int, side: Int) -> Bool {
    side <= largestTemplate && positions * points > 45 * s.n * s.n * (s.across * s.down + 1)
}

/// Приблизительные оценка и золотистость каждого места.
func spectrumScores(_ cf: CropFloats, _ t: IconTemplate, mu: [Float], qt: Float, points: Float,
                    scores: UnsafeMutablePointer<Float>, golds: UnsafeMutablePointer<Float>) {
    let s = cf.spectrum, n = s.n
    let tiles = s.tiles(cf), k = templateSpectrum(n, s.log2n, t, mu)
    let wp = cf.w - t.size + 1, hp = cf.h - t.size + 1
    let norm = 1 / Float(n * n)
    let to = UncheckedBox((scores, golds))
    DispatchQueue.concurrentPerform(iterations: tiles.count) { i in
        let tile = tiles[i], (scores, golds) = to.value
        let sBG = Plane(n * n), sRQ = Plane(n * n), sIT = Plane(n * n)
        sBG.add(tile.bg, conj: k.mask)
        sRQ.add(tile.rq, conj: k.mask)
        sIT.add(tile.bg, conj: k.bg); sIT.add(tile.rq, conj: k.r)
        for p in [sBG, sRQ, sIT] { p.transform(s.log2n, Int32(FFT_INVERSE)) }
        // крайняя плитка считает до конца, остальные — до начала следующей
        let maxX = min(wp, tile.x + (i % s.across == s.across - 1 ? n : s.step))
        let maxY = min(hp, tile.y + (i / s.across == s.down - 1 ? n : s.step))
        guard tile.x < maxX else { return }
        for y in tile.y..<max(tile.y, maxY) {
            for x in tile.x..<maxX {
                let d = (y - tile.y) * n + x - tile.x, o = y * wp + x
                let b = sBG.split.realp[d] * norm, g = sBG.split.imagp[d] * norm, r = sRQ.split.realp[d] * norm
                let spread = sRQ.split.imagp[d] * norm - (b * b + g * g + r * r) / points
                // ровное место: в нём только погрешность счёта
                scores[o] = spread > 0.3 * points ? sIT.split.realp[d] * norm / sqrt(spread * qt) : noMatch
                golds[o] = (r - b) / (255 * points)
            }
        }
    }
}
