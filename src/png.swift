// PNG через ImageIO: RGBA8 прямо из data provider, без сторонних библиотек.
import Foundation
import ImageIO
import CoreGraphics

struct RgbaImage {
    var width: Int
    var height: Int
    var rgba: [UInt8] // width*height*4, R,G,B,A построчно
}

func loadPngRgba(_ path: String) throws -> RgbaImage {
    guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
          let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
        throw NSError(domain: "png", code: 1)
    }
    let w = img.width, h = img.height
    // Быстрый путь: RGBA8 лежит в данных как есть (bpr == w*4, 32 бита на пиксель).
    if img.bytesPerRow == w * 4 && img.bitsPerPixel == 32,
       let provider = img.dataProvider, let data = provider.data {
        let ptr = CFDataGetBytePtr(data)!
        let n = min(CFDataGetLength(data), w * h * 4)
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        for i in 0..<n { bytes[i] = ptr[i] }
        return RgbaImage(width: w, height: h, rgba: bytes)
    }
    // Запасной путь: нарисовать в контекст RGBA8.
    var bytes = [UInt8](repeating: 0, count: w * h * 4)
    let cs = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8,
                              bytesPerRow: w * 4, space: cs,
                              bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
        throw NSError(domain: "png", code: 2)
    }
    ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
    return RgbaImage(width: w, height: h, rgba: bytes)
}

// BGR uint8 построчно, как в cv2 (каналы B,G,R).
func toBgr(_ img: RgbaImage) -> [UInt8] {
    var out = [UInt8](repeating: 0, count: img.width * img.height * 3)
    for i in 0..<(img.width * img.height) {
        out[3 * i] = img.rgba[4 * i + 2]
        out[3 * i + 1] = img.rgba[4 * i + 1]
        out[3 * i + 2] = img.rgba[4 * i]
    }
    return out
}
