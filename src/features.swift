// Лог-мел спектрограмма как в audio/features.py: окно 512, шаг 64, 40 полос 300-8000 Гц.
import Accelerate
import Foundation

struct MelParams {
    var sampleRate = 22050
    var nFft = 512
    var hop = 64
    var nMels = 40
    var fmin = 300.0
    var fmax = 8000.0

    var frameS: Double { Double(hop) / Double(sampleRate) }

    func framesFor(_ nSamples: Int) -> Int {
        if nSamples < nFft { return 0 }
        return 1 + (nSamples - nFft) / hop
    }
}

let defaultMel = MelParams()
let silenceLevelDb: Float = -20.0

func hzToMel(_ f: Double) -> Double { 2595.0 * log10(1.0 + f / 700.0) }
func melToHz(_ m: Double) -> Double { 700.0 * (pow(10.0, m / 2595.0) - 1.0) }

// (nMels, nBins) треугольные фильтры, как mel_filterbank в Python: linspace + floor + clip.
func melFilterbank(_ p: MelParams) -> [Float] {
    let nBins = p.nFft / 2 + 1
    let loMel = hzToMel(p.fmin), hiMel = hzToMel(p.fmax)
    var bins = [Int](repeating: 0, count: p.nMels + 2)
    for i in 0..<(p.nMels + 2) {
        let m = loMel + (hiMel - loMel) * Double(i) / Double(p.nMels + 1)
        let b = Int(floor((Double(p.nFft) + 1.0) * melToHz(m) / Double(p.sampleRate)))
        bins[i] = min(max(b, 0), nBins - 1)
    }
    var fb = [Float](repeating: 0, count: p.nMels * nBins)
    for i in 0..<p.nMels {
        var left = bins[i], centre = bins[i + 1], right = bins[i + 2]
        centre = max(centre, left + 1)
        right = max(right, centre + 1)
        for k in left..<centre {
            fb[i * nBins + k] = Float(k - left) / Float(centre - left)
        }
        for k in centre..<right {
            fb[i * nBins + k] = Float(right - k) / Float(right - centre)
        }
    }
    return fb
}

// Симметричное окно Ханна как numpy.hanning: 0.5 - 0.5*cos(2*pi*n/(N-1)).
func hanning(_ n: Int) -> [Float] {
    var w = [Float](repeating: 0, count: n)
    for i in 0..<n {
        w[i] = Float(0.5 - 0.5 * cos(2.0 * Double.pi * Double(i) / Double(n - 1)))
    }
    return w
}

// Таблицы cos/sin для прямого DFT: X[k] = sum x[n]*exp(-2*pi*i*k*n/N).
// vDSP_fft_zrip в этой среде даёт мусор, поэтому считаем DFT матрицей — совпадает с numpy.
final class DftTables {
    let n: Int
    let cosT: [Float] // (nBins, n)
    let sinT: [Float]
    init(nFft: Int) {
        n = nFft
        let nBins = nFft / 2 + 1
        var c = [Float](repeating: 0, count: nBins * n)
        var s = [Float](repeating: 0, count: nBins * n)
        for k in 0..<nBins {
            for i in 0..<n {
                let a = 2.0 * Double.pi * Double(k) * Double(i) / Double(n)
                c[k * n + i] = Float(cos(a))
                s[k * n + i] = Float(sin(a))
            }
        }
        cosT = c
        sinT = s
    }
}

let dftTables = DftTables(nFft: 512)

// (T, nMels) в дБ. Мощность без деления: прямой DFT совпадает с numpy rfft.
func logMel(_ samples: [Float], _ p: MelParams = defaultMel) -> [Float] {
    let n = p.framesFor(samples.count)
    let nBins = p.nFft / 2 + 1
    if n == 0 { return [] }
    let fb = melFilterbank(p)
    let win = hanning(p.nFft)
    var out = [Float](repeating: 0, count: n * p.nMels)
    var xw = [Float](repeating: 0, count: p.nFft)
    var re = [Float](repeating: 0, count: nBins)
    var im = [Float](repeating: 0, count: nBins)
    for t in 0..<n {
        let base = t * p.hop
        for i in 0..<p.nFft { xw[i] = samples[base + i] * win[i] }
        xw.withUnsafeBufferPointer { xptr in
            dftTables.cosT.withUnsafeBufferPointer { cptr in
                dftTables.sinT.withUnsafeBufferPointer { sptr in
                    for k in 0..<nBins {
                        var sr: Float = 0
                        var si: Float = 0
                        let row = k * p.nFft
                        for i in 0..<p.nFft {
                            let xv = xptr[i]
                            sr += xv * cptr[row + i]
                            si += xv * sptr[row + i]
                        }
                        re[k] = sr
                        im[k] = si
                    }
                }
            }
        }
        for m in 0..<p.nMels {
            var e: Float = 0
            let row = m * nBins
            for k in 0..<nBins where fb[row + k] != 0 {
                e += (re[k] * re[k] + im[k] * im[k]) * fb[row + k]
            }
            out[t * p.nMels + m] = 10.0 * log10(e + 1e-10)
        }
    }
    return out
}
