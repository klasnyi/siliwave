import AppKit
import SwiftUI

// Draws the icon, a fishing bobber: swiftc tools/icon.swift -o /tmp/icon && /tmp/icon src/wowfish/assets
// Writes Siliwave.icns; small sizes are drawn separately: larger, no glow, fewer details.
let out = URL(fileURLWithPath: CommandLine.arguments[1])
let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ hex: UInt32, _ alpha: Double = 1) -> CGColor {
    CGColor(colorSpace: sRGB, components: [16, 8, 0].map { Double(hex >> $0 & 255) / 255 } + [alpha])!
}
func box(_ x: Double, _ y: Double, _ width: Double, _ height: Double, _ corner: Double) -> CGPath {
    RoundedRectangle(cornerRadius: corner, style: .continuous).path(in: CGRect(x: x, y: y, width: width, height: height)).cgPath
}
func circle(_ x: Double, _ y: Double, _ r: Double) -> CGPath { CGPath(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r), transform: nil) }

extension CGContext {
    /// From the top of the shape to its bottom.
    func fill(_ path: CGPath, _ colors: CGColor...) {
        saveGState()
        addPath(path)
        clip()
        let r = path.boundingBox
        let gradient = CGGradient(colorsSpace: sRGB, colors: (colors.count == 1 ? colors + colors : colors) as CFArray, locations: nil)!
        drawLinearGradient(gradient, start: CGPoint(x: r.midX, y: r.minY), end: CGPoint(x: r.midX, y: r.maxY), options: [])
        restoreGState()
    }
}

/// Everything is on a grid of 1024, y goes down.
func icon(_ pixels: Int) -> CGImage {
    let x = CGContext(
        data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let k = Double(pixels) / 1024, large = pixels > 64, dark = color(0x1B1E28), white = color(0xF4F7FF)
    x.translateBy(x: 0, y: Double(pixels))
    x.scaleBy(x: k, y: -k)

    let plate = box(100, 100, 824, 824, 185)
    x.saveGState()
    x.setShadow(offset: CGSize(width: 0, height: -12 * k), blur: 26 * k, color: color(0, 0.45))
    x.setFillColor(color(0x0F1117))
    x.addPath(plate)
    x.fillPath()
    x.restoreGState()
    x.fill(plate, color(0x3A4152), dark, color(0x0F1117))

    func wave(_ top: Double, _ height: Double, _ shift: Double) -> CGPath {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 100, y: top))
        for i in 0..<4 {
            let from = 100 + Double(i) * 206, side = (i % 2 == 0 ? -1.0 : 1) * shift
            p.addQuadCurve(to: CGPoint(x: from + 206, y: top), control: CGPoint(x: from + 103, y: top + side * height))
        }
        p.addLine(to: CGPoint(x: 924, y: 924))
        p.addLine(to: CGPoint(x: 100, y: 924))
        p.closeSubpath()
        return p
    }
    x.saveGState()
    x.addPath(plate)
    x.clip()
    x.fill(wave(596, 70, 1), color(0x2FB8F0, 0.55), color(0x1E5FD0, 0.35))

    // The bobber leans a little, as when a fish has touched it.
    x.saveGState()
    x.translateBy(x: 512, y: 560)
    x.rotate(by: .pi / 15)
    x.scaleBy(x: large ? 1 : 1.16, y: large ? 1 : 1.16)
    x.translateBy(x: -512, y: -560)
    x.fill(box(488, 176, 48, 220, 24), white)
    if pixels > 16 { x.fill(box(488, 176, 48, 76, 24), color(0xFFC247)) }
    let ball = circle(512, 540, 200)
    x.saveGState()
    if large { x.setShadow(offset: .zero, blur: 60 * k, color: color(0xFF5A4F, 0.6)) }
    x.beginTransparencyLayer(auxiliaryInfo: nil)
    x.saveGState()
    x.addPath(ball)
    x.clip()
    x.fill(CGPath(rect: CGRect(x: 300, y: 330, width: 424, height: 216), transform: nil), color(0xFF9A62), color(0xF9414E))
    x.fill(CGPath(rect: CGRect(x: 300, y: 546, width: 424, height: 200), transform: nil), white, color(0xC9D6EE))
    x.fill(CGPath(rect: CGRect(x: 300, y: 530, width: 424, height: 32), transform: nil), dark)
    x.restoreGState()
    x.endTransparencyLayer()
    x.restoreGState()
    if large { x.fill(box(400, 408, 84, 44, 22), color(0xFFFFFF, 0.45)) }
    x.restoreGState()

    x.fill(wave(690, 80, -1), color(0x3DE0C2, 0.92), color(0x2FB8F0, 0.95), color(0x3A6FF0))
    x.restoreGState()
    return x.makeImage()!
}

let set = FileManager.default.temporaryDirectory.appendingPathComponent("Siliwave.iconset")
try! FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    for density in [1, 2] {
        let name = "icon_\(points)x\(points)\(density == 2 ? "@2x" : "").png"
        try! NSBitmapImageRep(cgImage: icon(points * density)).representation(using: .png, properties: [:])!.write(to: set.appendingPathComponent(name))
    }
}
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", set.path, "-o", out.appendingPathComponent("Siliwave.icns").path]
try! p.run()
p.waitUntilExit()
try! FileManager.default.removeItem(at: set)
exit(p.terminationStatus)
