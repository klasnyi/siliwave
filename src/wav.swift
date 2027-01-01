// WAV-файлы как в audio/wav.py: моно float32 в [-1, 1] и частота. Многоканальные усредняются.
import Foundation

struct WavFile {
    var samples: [Float]
    var sampleRate: Int
}

func readWav(_ path: String) throws -> WavFile {
    let data = try Data(contentsOf: URL(fileURLWithPath: path))
    func u16(_ o: Int) -> Int { Int(data[o]) | Int(data[o + 1]) << 8 }
    func u32(_ o: Int) -> Int { Int(data[o]) | Int(data[o + 1]) << 8 | Int(data[o + 2]) << 16 | Int(data[o + 3]) << 24 }
    guard data.count > 12, data[0...3] == Data("RIFF".utf8), data[8...11] == Data("WAVE".utf8) else {
        throw NSError(domain: "wav", code: 1)
    }
    var off = 12
    var channels = 0, width = 0, rate = 0, dataOff = -1, dataLen = 0
    while off + 8 <= data.count {
        let id = data[off..<off + 4]
        let size = u32(off + 4)
        if id == Data("fmt ".utf8) {
            channels = u16(off + 10)
            width = u16(off + 22) / 8
            rate = u32(off + 12)
        } else if id == Data("data".utf8) {
            dataOff = off + 8
            dataLen = size
        }
        off += 8 + size + (size & 1)
    }
    guard dataOff >= 0 else { throw NSError(domain: "wav", code: 2) }
    let raw = Data(data[dataOff..<dataOff + dataLen])
    var n = raw.count / width
    if channels > 1 { n /= channels }
    var y = [Float](repeating: 0, count: n)
    if width == 2 {
        for i in 0..<n {
            let v = Int16(bitPattern: UInt16(raw[2 * i]) | UInt16(raw[2 * i + 1]) << 8)
            y[i] = Float(v) / 32768.0
        }
    } else if width == 1 {
        for i in 0..<n { y[i] = (Float(raw[i]) - 128.0) / 128.0 }
    } else if width == 4 {
        for i in 0..<n {
            let v = Int32(bitPattern: UInt32(raw[4 * i]) | UInt32(raw[4 * i + 1]) << 8 | UInt32(raw[4 * i + 2]) << 16 | UInt32(raw[4 * i + 3]) << 24)
            y[i] = Float(v) / 2147483648.0
        }
    } else if width == 3 {
        for i in 0..<n {
            let lo = Int(raw[3 * i]), mid = Int(raw[3 * i + 1])
            let hi = Int(Int8(bitPattern: raw[3 * i + 2]))
            y[i] = Float(lo | (mid << 8) | (hi << 16)) / 8388608.0
        }
    } else {
        throw NSError(domain: "wav", code: 3)
    }
    if channels > 1 {
        let frames = raw.count / width / channels
        var mean = [Float](repeating: 0, count: frames)
        for i in 0..<frames {
            var s: Float = 0
            for c in 0..<channels { s += y[i * channels + c] }
            mean[i] = s / Float(channels)
        }
        y = mean
    }
    return WavFile(samples: y, sampleRate: rate)
}

// Линейный ресемплинг как в wav.py: нужен, если частота клипа не 22050.
func resampleLinear(_ samples: [Float], srcRate: Int, dstRate: Int) -> [Float] {
    if srcRate == dstRate { return samples }
    let nOut = Int((Double(samples.count) * Double(dstRate) / Double(srcRate)).rounded())
    var out = [Float](repeating: 0, count: nOut)
    if samples.isEmpty || nOut == 0 { return out }
    for i in 0..<nOut {
        let x = Double(nOut == 1 ? 0 : i) * Double(samples.count - 1) / Double(nOut - 1)
        let i0 = Int(x.rounded(.down))
        let i1 = min(i0 + 1, samples.count - 1)
        let frac = Float(x - Double(i0))
        out[i] = samples[i0] * (1 - frac) + samples[i1] * frac
    }
    return out
}
