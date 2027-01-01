// Ненастоящая игра для ./checks pond: окно «World of Warcraft», клавиша 1 бросает поплавок,
// через 4 с звучит всплеск, F его вытаскивает. Аргументы: папка эталонов, папка клипов.
import AppKit
import AVFoundation

final class Water: NSImageView {
    let bare: NSImage, bobber: NSImage, splash: AVAudioPlayer
    var cast = 0
    init(_ pictures: String, _ clips: String) {
        func load(_ name: String) -> NSImage {
            let rep = NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: "\(pictures)/\(name).png")))!
            let image = NSImage(size: NSSize(width: rep.pixelsWide / 2, height: rep.pixelsHigh / 2)) // Retina: пиксель в пиксель
            image.addRepresentation(rep)
            return image
        }
        bare = load("без_поплавка"); bobber = load("поплавок")
        splash = try! AVAudioPlayer(contentsOf: URL(fileURLWithPath: "\(clips)/fishbite.wav"))
        super.init(frame: NSRect(origin: .zero, size: bare.size))
        image = bare
        splash.volume = 0.02; splash.play() // игра уже звучала, иначе подключиться не к чему
    }
    required init?(coder: NSCoder) { nil }
    override var acceptsFirstResponder: Bool { true }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 18 {
            cast += 1
            let mine = cast
            splash.stop()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self.image = self.bobber }
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
                guard self.cast == mine else { return }
                self.splash.currentTime = 0; self.splash.volume = quiet ? Float(CommandLine.arguments.last!) ?? 0.1 : 0.6; self.splash.play()
            }
        } else if event.keyCode == 3 { cast += 1; image = bare }
    }
}
/// Тихий прогон: клавиши приходят, хотя окно не впереди.
final class PondApp: NSApplication {
    override func sendEvent(_ event: NSEvent) {
        if quiet && event.type == .keyDown { water.keyDown(with: event) } else { super.sendEvent(event) }
    }
}
let quiet = CommandLine.arguments.contains("quiet")
let app = PondApp.shared
app.setActivationPolicy(quiet ? .accessory : .regular)
let water = Water(CommandLine.arguments[1], CommandLine.arguments[2])
let window = NSWindow(contentRect: water.frame, styleMask: [.titled], backing: .buffered, defer: false)
window.title = "World of Warcraft"
window.contentView = water
window.center()
if quiet { window.orderBack(nil) } else {
    window.makeKeyAndOrderFront(nil)
    window.makeFirstResponder(water)
    app.activate(ignoringOtherApps: true)
}
DispatchQueue.main.asyncAfter(deadline: .now() + 75) { exit(0) } // сама не останется
app.run()
