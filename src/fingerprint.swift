// Отпечатки поклёвок и нормализация как в audio/fingerprint.py.
import Foundation

struct Fingerprint {
    var name: String
    var feats: [Float] // (L, nMels), нормализованные normalizeBlock
    var length: Int
}

// Убрать среднее по полосам у каждого кадра, потом общее среднее, потом делить на норму.
func normalizeBlock(_ f: inout [Float], rows: Int, cols: Int) {
    for r in 0..<rows {
        var sum: Float = 0
        for c in 0..<cols { sum += f[r * cols + c] }
        let mean = sum / Float(cols)
        for c in 0..<cols { f[r * cols + c] -= mean }
    }
    var total: Float = 0
    for v in f { total += v }
    let mean = total / Float(f.count)
    var sq: Float = 0
    for i in 0..<f.count {
        f[i] -= mean
        sq += f[i] * f[i]
    }
    let norm = sqrt(sq) + 1e-9
    for i in 0..<f.count { f[i] /= norm }
}

func buildFingerprint(name: String, samples: [Float], p: MelParams = defaultMel, onsetSec: Double = 0.8) -> Fingerprint {
    let cut = min(Int(onsetSec * Double(p.sampleRate)), samples.count)
    let feats = logMel(Array(samples[0..<cut]), p)
    let rows = feats.count / p.nMels
    guard rows >= 2 else {
        fatalError("clip \(name) слишком короткий для отпечатка \(onsetSec)s")
    }
    var f = feats
    normalizeBlock(&f, rows: rows, cols: p.nMels)
    return Fingerprint(name: name, feats: f, length: rows)
}
