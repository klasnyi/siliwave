// Окна и снимки как capture/_quartz.py: список окон, снимок окна его же пикселями
// (ScreenCaptureKit, работает и когда окно закрыто другим), снимок области экрана.
// left/top — в точках, width/height — в пикселях (точки × масштаб экрана).
import AppKit
import CoreGraphics
import ScreenCaptureKit

struct WindowRef {
    var title: String
    var pid: Int32?
    var left: Int      // точки
    var top: Int       // точки
    var width: Int     // пиксели
    var height: Int    // пиксели
    var handle: Int    // номер окна CGWindowID
    var scale: Double
}

struct CapturedFrame {
    var bgr: [UInt8] // h*w*3
    var width: Int
    var height: Int
}
let emptyFrame = CapturedFrame(bgr: [], width: 0, height: 0)

/// Пикселей на точку у экрана, где лежит rect (координаты Quartz, начало сверху слева).
/// nil — на экранах его нет: игру на весь экран увозит за край переход на другой стол.
func displayScale(for rect: CGRect) -> Double? {
    var display = CGDirectDisplayID(), count: UInt32 = 0
    guard CGGetDisplaysWithRect(rect, 1, &display, &count) == .success, count > 0,
          let mode = CGDisplayCopyDisplayMode(display), mode.width > 0 else { return nil }
    return Double(mode.pixelWidth) / Double(mode.width)
}

func windowInfos() -> [[String: Any]] {
    (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], 0) as? [[String: Any]]) ?? []
}

func windowBounds(_ info: [String: Any]) -> CGRect? {
    (info[kCGWindowBounds as String] as? [String: Any]).flatMap { CGRect(dictionaryRepresentation: $0 as CFDictionary) }
}

/// Обычное окно, в котором что-то видно: служебные окна бывают прозрачными или в ноль точек.
func windowVisible(_ info: [String: Any]) -> Bool {
    guard info[kCGWindowLayer as String] as? Int == 0, (info[kCGWindowAlpha as String] as? Double) ?? 1.0 > 0,
          let r = windowBounds(info) else { return false }
    return r.width >= 1 && r.height >= 1
}

func windowRef(_ info: [String: Any], scale known: Double = 1) -> WindowRef? {
    guard let r = windowBounds(info) else { return nil }
    let scale = displayScale(for: r) ?? known
    return WindowRef(title: (info[kCGWindowName as String] as? String) ?? (info[kCGWindowOwnerName as String] as? String) ?? "",
                     pid: (info[kCGWindowOwnerPID as String] as? Int).map(Int32.init),
                     left: Int(r.minX.rounded()), top: Int(r.minY.rounded()),
                     width: Int((r.width * scale).rounded()), height: Int((r.height * scale).rounded()),
                     handle: (info[kCGWindowNumber as String] as? Int) ?? 0, scale: scale)
}

func listWindowsQuartz() -> [WindowRef] {
    windowInfos().filter(windowVisible).compactMap { windowRef($0) }
        .filter { !$0.title.trimmingCharacters(in: .whitespaces).isEmpty }
}

/// То же окно, где бы оно ни было: свёрнутое и на другом столе тоже; nil — только закрытое.
func refreshedWindow(_ w: WindowRef) -> WindowRef? {
    let infos = (CGWindowListCopyWindowInfo(.optionIncludingWindow, CGWindowID(w.handle)) as? [[String: Any]]) ?? []
    return infos.first { $0[kCGWindowNumber as String] as? Int == w.handle }.flatMap { windowRef($0, scale: w.scale) }
}

/// Окна, которые предлагает выбирать: с заголовком, не меньше 50 px, не своё.
func listWindows() -> [WindowRef] {
    let own = getpid()
    return listWindowsQuartz().filter { w in
        w.pid != own && !w.title.trimmingCharacters(in: .whitespaces).isEmpty
            && min(w.width, w.height) >= 50
    }
}

func frontmostPID(_ infos: [[String: Any]] = windowInfos()) -> Int32? {
    infos.lazy.filter(windowVisible).compactMap { ($0[kCGWindowOwnerPID as String] as? Int).map(Int32.init) }.first
}

/// Что снимать: весь кадр, его кусок (в пикселях кадра) или весь кадр, уменьшенный до ширины.
enum Shot { case whole, piece(Box), small(Int) }

/// Область снимка в точках, размер картинки и лишние края. Кусок начинается с места,
/// кратного 16 точкам: с других macOS чуть смазывает картинку (замер 01.01.2027). corner — где кадр лежит на экране.
func shotPlan(_ shot: Shot, width: Int, height: Int, scale: Double, corner: CGPoint = .zero) -> (area: CGRect?, w: Int, h: Int, trim: Box?) {
    switch shot {
    case .whole: return (nil, width, height, nil)
    case let .small(limit):
        if width <= limit { return (nil, width, height, nil) }
        return (nil, limit, max(1, Int((Double(height) * Double(limit) / Double(width)).rounded(.toNearestOrEven))), nil)
    case let .piece(box):
        func side(_ from: Int, _ length: Int, _ all: Int, _ corner: Double) -> (at: Int, points: Double, count: Double, px: Int, inside: Int, left: Int) {
            let a = min(max(from, 0), all), b = min(max(from + length, a), all)
            let first = ((Double(a) / scale + corner) / 16).rounded(.down) * 16 - corner, last = (Double(b) / scale).rounded(.up)
            let at = Int((first * scale).rounded())
            return (at, first, last - first, Int(((last - first) * scale).rounded()), a - at, b - a)
        }
        let x = side(box.0, box.2, width, corner.x), y = side(box.1, box.3, height, corner.y)
        return (CGRect(x: x.points, y: y.points, width: x.count, height: y.count), x.px, y.px, (x.inside, y.inside, x.left, y.left))
    }
}

/// Снимок окна его же пикселями: SCScreenshotManager, работает и когда окно закрыто другим.
/// content — список окон от прошлого раза: собирать его на каждый снимок дорого.
func snapshotWindow(_ win: WindowRef, _ shot: Shot = .whole, content known: SCShareableContent? = nil) async throws -> CapturedFrame {
    _ = NSApplication.shared
    let content = if let known { known } else { try await awaitValue { try await SCShareableContent.current } }
    guard let scWin = content.windows.first(where: { UInt32($0.windowID) == UInt32(win.handle) }) else {
        throw NSError(domain: "capture", code: 2, userInfo: [NSLocalizedDescriptionKey: "окно не найдено в ScreenCaptureKit"])
    }
    let filter = SCContentFilter(desktopIndependentWindow: scWin)
    let config = SCStreamConfiguration()
    config.ignoreShadowsSingleWindow = true // тень сдвинула бы картинку
    let plan = shotPlan(shot, width: win.width, height: win.height, scale: win.scale)
    if let trim = plan.trim, trim.2 == 0 || trim.3 == 0 { return emptyFrame } // кусок целиком за краем
    if let area = plan.area { config.sourceRect = area }
    config.width = plan.w
    config.height = plan.h
    config.showsCursor = false
    let img = try await awaitValue { try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) }
    let frame = cgImageToFrame(img, w: plan.w, h: plan.h)
    return plan.trim.map { cropped(frame, $0) } ?? frame
}

/// Область экрана, где окно, в пикселях экрана; что лежит сверху, попадёт в снимок.
func snapshotScreenRegion(_ win: WindowRef, _ shot: Shot = .whole, content known: SCShareableContent? = nil) async throws -> CapturedFrame {
    _ = NSApplication.shared
    let rect = CGRect(x: Double(win.left), y: Double(win.top),
                      width: Double(win.width) / win.scale, height: Double(win.height) / win.scale)
    let content = if let known { known } else { try await awaitValue { try await SCShareableContent.current } }
    func seen(_ d: SCDisplay) -> CGFloat {
        let r = d.frame.intersection(rect)
        return r.isNull ? 0 : r.width * r.height
    }
    guard let display = content.displays.max(by: { seen($0) < seen($1) }), seen(display) >= 1 else {
        throw NSError(domain: "capture", code: 4, userInfo: [NSLocalizedDescriptionKey: "окно игры за краем экрана"])
    }
    // shortcut: окно на стыке двух мониторов видно частью; склеивать снимки, если кому-то понадобится
    let part = display.frame.intersection(rect)
    let config = SCStreamConfiguration()
    let corner = part.offsetBy(dx: -display.frame.minX, dy: -display.frame.minY)
    let w = Int((part.width * win.scale).rounded()), h = Int((part.height * win.scale).rounded())
    let exact = if case .whole = shot { Shot.piece((0, 0, w, h)) } else { shot }
    let plan = shotPlan(exact, width: w, height: h, scale: win.scale, corner: corner.origin)
    if let trim = plan.trim, trim.2 == 0 || trim.3 == 0 { return emptyFrame }
    config.sourceRect = plan.area?.offsetBy(dx: corner.minX, dy: corner.minY) ?? corner
    config.width = plan.w
    config.height = plan.h
    config.showsCursor = false
    let filter = SCContentFilter(display: display, excludingWindows: [])
    let img = try await awaitValue { try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) }
    let frame = cgImageToFrame(img, w: plan.w, h: plan.h)
    return plan.trim.map { cropped(frame, $0) } ?? frame
}

/// CGImage в BGR-массив нужного размера: рисуем в BGRA-контекст и разворачиваем.
func cgImageToFrame(_ img: CGImage, w: Int, h: Int) -> CapturedFrame {
    let cs = CGColorSpaceCreateDeviceRGB()
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                        space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
    let base = ctx.data!.assumingMemoryBound(to: UInt8.self)
    var bgr = [UInt8](repeating: 0, count: w * h * 3)
    for row in 0..<h {
        let src = row * w * 4
        let dst = row * w * 3
        for col in 0..<w {
            bgr[dst + col * 3] = base[src + col * 4 + 2]
            bgr[dst + col * 3 + 1] = base[src + col * 4 + 1]
            bgr[dst + col * 3 + 2] = base[src + col * 4]
        }
    }
    return CapturedFrame(bgr: bgr, width: w, height: h)
}

/// Синхронная обёртка над async-выражением ScreenCaptureKit.
func awaitValue<T>(_ body: @escaping () async throws -> T, timeoutS: Double = 15) async throws -> T {
    return try await withThrowingTaskGroup(of: T.self) { group in
        group.addTask { try await body() }
        group.addTask {
            try await Task.sleep(nanoseconds: UInt64(timeoutS * 1_000_000_000))
            throw NSError(domain: "capture", code: 6, userInfo: [NSLocalizedDescriptionKey: "таймаут ожидания async"])
        }
        let first = try await group.next()!
        group.cancelAll()
        return first
    }
}
