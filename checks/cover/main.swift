
// Пробное окно на весь экран: закрывает всё сверху, нужно чтобы проверить
// снимок окна, когда оно закрыто другим окном.
import AppKit

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let win = NSWindow(contentRect: NSScreen.main!.frame, styleMask: [.borderless], backing: .buffered, defer: false)
win.backgroundColor = .white
// уровень 0, как обычное окно приложения: тогда его видит frontmostPID
win.makeKeyAndOrderFront(nil)
app.activate(ignoringOtherApps: true)
app.run()
