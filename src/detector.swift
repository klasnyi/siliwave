// Потоковый детектор поклёвок как в audio/detector.py: подаём отсчёты, получаем события.
import Foundation

struct BiteEvent {
    var clip: String
    var score: Float
    var onset: Double // секунды потока, начало окна отпечатка
}

let peakHoldS = 0.02

final class BiteDetector {
    let fps: [Fingerprint]
    let p: MelParams
    let threshold: Float
    let refractoryS: Double
    let minConsecutive: Int
    let holdFrames: Int
    private var maxLen: Int
    private var pending: [Float] = []
    private var feats: [Float] = [] // хвост не больше 2*maxLen кадров
    private var framesTotal = 0
    private var runs: [String: Int]
    private var armed: [String: (peak: Float, onset: Double, since: Int)] = [:]
    private var quietUntil = -Double.infinity
    private var bestName = ""
    private var bestScore: Float = -1.0
    private var peaks: [String: Float] = [:]

    init(fingerprints: [Fingerprint], p: MelParams = defaultMel, threshold: Float = 0.66,
         refractoryS: Double = 3.0, minConsecutive: Int = 1) {
        self.fps = fingerprints
        self.p = p
        self.threshold = threshold
        self.refractoryS = refractoryS
        self.minConsecutive = minConsecutive
        self.maxLen = fingerprints.map(\.length).max() ?? 0
        self.runs = Dictionary(uniqueKeysWithValues: fingerprints.map { ($0.name, 0) })
        self.holdFrames = max(1, Int((peakHoldS / p.frameS).rounded()))
    }

    func feed(_ chunk: [Float]) -> [BiteEvent] {
        let p = self.p
        let buf = pending + chunk
        let nNew = p.framesFor(buf.count)
        if nNew == 0 {
            pending = buf
            return []
        }
        for fp in fps { peaks[fp.name] = peaks[fp.name] ?? -1.0 }
        let keep = (nNew - 1) * p.hop + p.nFft
        let new = logMel(Array(buf[0..<keep]), p)
        pending = Array(buf[(nNew * p.hop)...])
        feats.append(contentsOf: new)
        framesTotal += nNew

        // Оценки для каждого нового кадра: окно из последних L кадров, как score_sequence.
        var scores: [String: [Float]] = [:]
        let featsRows = feats.count / p.nMels
        var rowMeans = [Float](repeating: 0, count: featsRows)
        for r in 0..<featsRows {
            var s: Float = 0
            for c in 0..<p.nMels { s += feats[r * p.nMels + c] }
            rowMeans[r] = s / Float(p.nMels)
        }
        // Как Python: score_sequence по хвосту feats, окна считаем от хвоста, а не от глобального номера.
        for fp in fps {
            let avail = min(nNew, featsRows - fp.length + 1)
            var col = [Float](repeating: .nan, count: nNew)
            if avail > 0 {
                let startRow = featsRows - (avail + fp.length - 1)
                for j in 0..<avail {
                    let r0 = startRow + j
                    var win = Array(feats[r0 * p.nMels..<(r0 + fp.length) * p.nMels])
                    normalizeBlock(&win, rows: fp.length, cols: p.nMels)
                    var dot: Float = 0
                    for i in 0..<win.count { dot += win[i] * fp.feats[i] }
                    var levelSum: Float = 0
                    for r in r0..<(r0 + fp.length) { levelSum += rowMeans[r] }
                    let quiet = levelSum / Float(fp.length) < silenceLevelDb
                    col[nNew - avail + j] = quiet ? -1.0 : dot
                }
            }
            scores[fp.name] = col
        }

        var events: [BiteEvent] = []
        for j in 0..<nNew {
            let frame = framesTotal - nNew + j
            let tEnd = (Double(frame) * Double(p.hop) + Double(p.nFft)) / Double(p.sampleRate)
            for fp in fps {
                let name = fp.name
                let score = scores[name]![j]
                if score.isNaN { continue }
                let tOnset = tEnd - Double(fp.length) * Double(p.hop) / Double(p.sampleRate)
                if score > bestScore { bestScore = score; bestName = name }
                if score > (peaks[name] ?? -1.0) { peaks[name] = score }
                if score > threshold {
                    runs[name, default: 0] += 1
                    if var a = armed[name] {
                        if score > a.peak { a = (score, tOnset, 0) } else { a.since += 1 }
                        armed[name] = a
                        if a.since >= holdFrames {
                            events.append(BiteEvent(clip: name, score: a.peak, onset: a.onset))
                            quietUntil = tEnd + refractoryS
                            armed[name] = nil
                        }
                    } else if runs[name] == minConsecutive && tEnd >= quietUntil {
                        armed[name] = (score, tOnset, 0)
                    }
                } else {
                    runs[name] = 0
                    if let a = armed[name] {
                        events.append(BiteEvent(clip: name, score: a.peak, onset: a.onset))
                        quietUntil = tEnd + refractoryS
                        armed[name] = nil
                    }
                }
            }
        }
        // Хвост обрезаем после оценок, как в Python: self._feats = feats[-(2 * max_len):].
        let finalRows = feats.count / p.nMels
        if finalRows > 2 * maxLen {
            feats = Array(feats[((finalRows - 2 * maxLen) * p.nMels)...])
        }
        return events
    }
}

extension BiteDetector {
    var bestHeard: (name: String, score: Float) { (bestName, bestScore) }
    func takePeaks() -> [String: Float] {
        let p = peaks
        peaks = Dictionary(uniqueKeysWithValues: fps.map { ($0.name, -1.0) })
        return p
    }
    func reset() {
        pending = []
        feats = []
        framesTotal = 0
        for name in runs.keys { runs[name] = 0 }
        armed = [:]
        quietUntil = -Double.infinity
        bestName = ""
        bestScore = -1.0
        peaks = Dictionary(uniqueKeysWithValues: fps.map { ($0.name, -1.0) })
    }
}
