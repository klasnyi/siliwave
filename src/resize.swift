// Ресайзы как в OpenCV: INTER_AREA, INTER_NEAREST, INTER_CUBIC.
import Foundation

// INTER_AREA как в OpenCV: separable float32, тапы computeResizeAreaTab,
// финал — округление до ближайшего с полу-к-чётному (banker's), кламп 0...255.
struct AreaTap { var si: Int; var alpha: Float }

func computeAreaTab(ssize: Int, dsize: Int, scale: Double) -> [AreaTap] {
    var tab: [AreaTap] = []
    for dx in 0..<dsize {
        let fsx1 = Double(dx) * scale
        let fsx2 = fsx1 + scale
        let cw = min(scale, Double(ssize) - fsx1)
        var sx1 = Int(ceil(fsx1)), sx2 = Int(floor(fsx2))
        sx2 = min(sx2, ssize - 1)
        sx1 = min(sx1, sx2)
        if Double(sx1) - fsx1 > 1e-3 {
            tab.append(AreaTap(si: sx1 - 1, alpha: Float((Double(sx1) - fsx1) / cw)))
        }
        for sx in sx1..<sx2 {
            tab.append(AreaTap(si: sx, alpha: Float(1.0 / cw)))
        }
        if fsx2 - Double(sx2) > 1e-3 {
            tab.append(AreaTap(si: sx2, alpha: Float(min(min(fsx2 - Double(sx2), 1.0), cw) / cw)))
        }
    }
    return tab
}

func resizeAreaBgr(_ src: [UInt8], srcW: Int, srcH: Int, dstW: Int, dstH: Int) -> [UInt8] {
    let scale_x = Double(srcW) / Double(dstW)
    let scale_y = Double(srcH) / Double(dstH)
    var xg = [[AreaTap]](repeating: [], count: dstW)
    for dx in 0..<dstW {
        let fsx1 = Double(dx) * scale_x
        let fsx2 = fsx1 + scale_x
        let cw = min(scale_x, Double(srcW) - fsx1)
        var sx1 = Int(ceil(fsx1)), sx2 = Int(floor(fsx2))
        sx2 = min(sx2, srcW - 1); sx1 = min(sx1, sx2)
        if Double(sx1) - fsx1 > 1e-3 { xg[dx].append(AreaTap(si: sx1 - 1, alpha: Float((Double(sx1) - fsx1) / cw))) }
        for sx in sx1..<sx2 { xg[dx].append(AreaTap(si: sx, alpha: Float(1.0 / cw))) }
        if fsx2 - Double(sx2) > 1e-3 { xg[dx].append(AreaTap(si: sx2, alpha: Float(min(min(fsx2 - Double(sx2), 1.0), cw) / cw))) }
    }
    var yg = [[AreaTap]](repeating: [], count: dstH)
    for dy in 0..<dstH {
        let fsy1 = Double(dy) * scale_y
        let fsy2 = fsy1 + scale_y
        let cw = min(scale_y, Double(srcH) - fsy1)
        var sy1 = Int(ceil(fsy1)), sy2 = Int(floor(fsy2))
        sy2 = min(sy2, srcH - 1); sy1 = min(sy1, sy2)
        if Double(sy1) - fsy1 > 1e-3 { yg[dy].append(AreaTap(si: sy1 - 1, alpha: Float((Double(sy1) - fsy1) / cw))) }
        for sy in sy1..<sy2 { yg[dy].append(AreaTap(si: sy, alpha: Float(1.0 / cw))) }
        if fsy2 - Double(sy2) > 1e-3 { yg[dy].append(AreaTap(si: sy2, alpha: Float(min(min(fsy2 - Double(sy2), 1.0), cw) / cw))) }
    }
    var dst = [UInt8](repeating: 0, count: dstW * dstH * 3)
    var sumv = [Float](repeating: 0, count: dstW * 3)
    for dy in 0..<dstH {
        for i in 0..<(dstW * 3) { sumv[i] = 0 }
        for dx in 0..<dstW {
            var sumB: Float = 0, sumG: Float = 0, sumR: Float = 0
            for tap in yg[dy] {
                let rowBase = tap.si * srcW * 3
                let beta = tap.alpha
                var accB: Float = 0, accG: Float = 0, accR: Float = 0
                for t in xg[dx] {
                    let p = rowBase + t.si * 3
                    accB += Float(src[p]) * t.alpha
                    accG += Float(src[p + 1]) * t.alpha
                    accR += Float(src[p + 2]) * t.alpha
                }
                sumB += beta * accB
                sumG += beta * accG
                sumR += beta * accR
            }
            let o = dx * 3
            sumv[o] = sumB
            sumv[o + 1] = sumG
            sumv[o + 2] = sumR
        }
        for dx in 0..<dstW {
            let o = dx * 3
            for k in 0..<3 {
                let v = sumv[o + k].rounded(.toNearestOrEven)
                dst[(dy * dstW + dx) * 3 + k] = UInt8(min(255, max(0, Int(v))))
            }
        }
    }
    return dst
}

// INTER_CUBIC как в OpenCV: separable fixed-point, SCALE=2048, финал (val + 1<<21) >> 22.
func interpolateCubic(_ x: Float) -> [Float] {
    let A: Float = -0.75
    let c0 = ((A * (x + 1) - 5 * A) * (x + 1) + 8 * A) * (x + 1) - 4 * A
    let c1 = ((A + 2) * x - (A + 3)) * x * x + 1
    let c2 = ((A + 2) * (1 - x) - (A + 3)) * (1 - x) * (1 - x) + 1
    let c3 = 1 - c0 - c1 - c2
    return [c0, c1, c2, c3]
}

func resizeCubicBgr(_ src: [UInt8], srcW: Int, srcH: Int, dstW: Int, dstH: Int) -> [UInt8] {
    let scale_x = Double(srcW) / Double(dstW)
    let scale_y = Double(srcH) / Double(dstH)
    let SCALE = 2048
    var xalpha = [[Int]](repeating: [0, 0, 0, 0], count: dstW)
    var xtaps = [[Int]](repeating: [0, 0, 0, 0], count: dstW)
    for x in 0..<dstW {
        var fx = (Double(x) + 0.5) * scale_x - 0.5
        var sx = Int(floor(fx))
        var fr = fx - Double(sx)
        if sx < 1 { if sx < 0 { fr = 0; sx = 0 } }
        if sx + 2 >= srcW { if sx >= srcW - 1 { fr = 0; sx = srcW - 1 } }
        let c = interpolateCubic(Float(fr))
        for k in 0..<4 {
            let v = Int(floor(c[k] * Float(SCALE) + 0.5))
            xalpha[x][k] = min(32767, max(-32768, v))
            xtaps[x][k] = min(srcW - 1, max(0, sx - 1 + k))
        }
    }
    var yalpha = [[Int]](repeating: [0, 0, 0, 0], count: dstH)
    var ytaps = [[Int]](repeating: [0, 0, 0, 0], count: dstH)
    for y in 0..<dstH {
        var fy = (Double(y) + 0.5) * scale_y - 0.5
        var sy = Int(floor(fy))
        var fr = fy - Double(sy)
        if sy < 1 { if sy < 0 { fr = 0; sy = 0 } }
        if sy + 2 >= srcH { if sy >= srcH - 1 { fr = 0; sy = srcH - 1 } }
        let c = interpolateCubic(Float(fr))
        for k in 0..<4 {
            let v = Int(floor(c[k] * Float(SCALE) + 0.5))
            yalpha[y][k] = min(32767, max(-32768, v))
            ytaps[y][k] = min(srcH - 1, max(0, sy - 1 + k))
        }
    }
    var hres = [[Int]](repeating: [Int](repeating: 0, count: dstW * 3), count: srcH)
    for y in 0..<srcH {
        let rowBase = y * srcW * 3
        for x in 0..<dstW {
            var s = [0, 0, 0]
            for k in 0..<4 {
                let p = rowBase + xtaps[x][k] * 3
                let a = xalpha[x][k]
                s[0] += Int(src[p]) * a
                s[1] += Int(src[p + 1]) * a
                s[2] += Int(src[p + 2]) * a
            }
            let o = x * 3
            hres[y][o] = s[0]; hres[y][o + 1] = s[1]; hres[y][o + 2] = s[2]
        }
    }
    var dst = [UInt8](repeating: 0, count: dstW * dstH * 3)
    for y in 0..<dstH {
        for x in 0..<dstW {
            let o = x * 3
            for c in 0..<3 {
                var val = 0
                for j in 0..<4 { val += yalpha[y][j] * hres[ytaps[y][j]][o + c] }
                let r = (val + (1 << 21)) >> 22
                dst[(y * dstW + x) * 3 + c] = UInt8(min(255, max(0, r)))
            }
        }
    }
    return dst
}

// INTER_NEAREST: floor(j*fx), с зажимом.
func resizeNearestMask(_ src: [UInt8], srcW: Int, srcH: Int, dstW: Int, dstH: Int) -> [UInt8] {
    var dst = [UInt8](repeating: 0, count: dstW * dstH)
    let fx = Double(srcW) / Double(dstW), fy = Double(srcH) / Double(dstH)
    for j in 0..<dstH {
        let sy = min(srcH - 1, Int(floor(Double(j) * fy)))
        for i in 0..<dstW {
            let sx = min(srcW - 1, Int(floor(Double(i) * fx)))
            dst[j * dstW + i] = src[sy * srcW + sx]
        }
    }
    return dst
}
