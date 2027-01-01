// bundled клипы и их отпечатки, как audio/clips.py.
import Foundation

let clipNames = ["fishingbobber_1", "fishingbobber_2", "fishingbobber_3", "fishbite"]

func loadClips(_ dir: String) throws -> [String: [Float]] {
    var out: [String: [Float]] = [:]
    for name in clipNames {
        let w = try readWav(dir + "/" + name + ".wav")
        out[name] = resampleLinear(w.samples, srcRate: w.sampleRate, dstRate: 22050)
    }
    return out
}

func buildAllFingerprints(_ dir: String, p: MelParams = defaultMel) throws -> [Fingerprint] {
    let clips = try loadClips(dir)
    return clipNames.map { buildFingerprint(name: $0, samples: clips[$0]!, p: p) }
}
