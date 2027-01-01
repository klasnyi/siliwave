// Вид как gui/native.py: AppKit, системные цвета (светлая и тёмная тема сами), текст уже переведён.
import AppKit

let uiEdge: CGFloat = 28

final class ActionButton: NSButton {
    var run: () -> Void = {}
    @objc func fire(_ sender: Any?) { run() }
}

@discardableResult
func keepSize<T: NSView>(_ v: T) -> T {
    v.setContentHuggingPriority(NSLayoutConstraint.Priority(1000), for: .horizontal)
    v.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(1000), for: .horizontal)
    return v
}

func makeButton(_ title: String, _ run: @escaping () -> Void, _ symbolName: String? = nil) -> ActionButton {
    let b = ActionButton(title: title, target: nil, action: nil)
    b.run = run
    b.target = b
    b.action = #selector(ActionButton.fire(_:))
    keepSize(b)
    b.controlSize = .large
    if let name = symbolName {
        b.image = symbolImage(name)
        b.imagePosition = .imageLeading
    }
    return b
}

@discardableResult
func primary(_ b: NSButton) -> NSButton { b.keyEquivalent = "\r"; return b }

func checkbox(_ title: String, _ on: Bool, _ changed: @escaping (Bool) -> Void) -> ActionButton {
    let b = ActionButton(title: title, target: nil, action: nil)
    b.run = { changed(b.state == .on) }
    b.target = b
    b.action = #selector(ActionButton.fire(_:))
    b.setButtonType(.switch)
    b.state = on ? .on : .off
    return keepSize(b)
}

func radio(_ name: String, run: @escaping () -> Void) -> ActionButton {
    let b = ActionButton(title: "", target: nil, action: nil)
    b.run = run
    b.target = b
    b.action = #selector(ActionButton.fire(_:))
    b.setButtonType(.radio)
    b.setAccessibilityLabel(name)
    return keepSize(b)
}

final class FireSwitch: NSSwitch {
    var changed: (Bool) -> Void = { _ in }
    @objc func fire(_ sender: Any?) { changed(state == .on) }
}

func makeSwitch(_ on: Bool, _ changed: @escaping (Bool) -> Void, _ name: String) -> NSSwitch {
    let s = FireSwitch()
    s.state = on ? .on : .off
    s.changed = changed
    s.target = s
    s.action = #selector(FireSwitch.fire(_:))
    s.setAccessibilityLabel(name)
    return keepSize(s)
}

final class FireSlider: NSSlider {
    var changed: (Double) -> Void = { _ in }
    @objc func fire(_ sender: Any?) { changed(doubleValue) }
}

func makeSlider(_ value: Double, _ least: Double, _ most: Double, _ changed: @escaping (Double) -> Void, _ name: String) -> NSSlider {
    let s = FireSlider()
    s.minValue = least
    s.maxValue = most
    s.doubleValue = value
    s.changed = changed
    s.target = s
    s.action = #selector(FireSlider.fire(_:))
    s.setAccessibilityLabel(name)
    s.translatesAutoresizingMaskIntoConstraints = false
    s.widthAnchor.constraint(equalToConstant: 200).isActive = true
    return s
}

final class FireSegments: NSSegmentedControl {
    var changed: (Int) -> Void = { _ in }
    @objc func fire(_ sender: Any?) { changed(selectedSegment) }
}

func segments(_ titles: [String], _ selected: Int, _ changed: @escaping (Int) -> Void, _ name: String) -> NSSegmentedControl {
    let s = FireSegments(frame: NSRect(x: 0, y: 0, width: 200, height: 24))
    s.segmentCount = titles.count
    for (i, t) in titles.enumerated() { s.setLabel(t, forSegment: i) }
    s.trackingMode = .selectOne
    s.selectedSegment = selected
    s.changed = changed
    s.target = s
    s.action = #selector(FireSegments.fire(_:))
    s.setAccessibilityLabel(name)
    return keepSize(s)
}

final class FirePopup: NSPopUpButton {
    var changed: (Int) -> Void = { _ in }
    @objc func fire(_ sender: Any?) { changed(indexOfSelectedItem) }
}

func popup(_ titles: [String], _ selected: Int, _ changed: @escaping (Int) -> Void, _ name: String) -> NSPopUpButton {
    let p = FirePopup(frame: NSRect(x: 0, y: 0, width: 0, height: 0), pullsDown: false)
    for title in titles { p.menu?.addItem(withTitle: title, action: nil, keyEquivalent: "") }
    p.selectItem(at: selected)
    p.changed = changed
    p.target = p
    p.action = #selector(FirePopup.fire(_:))
    p.setAccessibilityLabel(name)
    return keepSize(p)
}

final class FireField: NSTextField, NSTextFieldDelegate {
    var changed: (String) -> Void = { _ in }
    var entered: () -> Void = {}
    func controlTextDidChange(_ obj: Notification) { changed(stringValue) }
    @objc func fire(_ sender: Any?) { entered() }
}

func field(_ value: String, _ name: String, _ width: CGFloat = 90,
           changed: @escaping (String) -> Void = { _ in },
           entered: @escaping () -> Void = {}) -> FireField {
    let f = FireField(labelWithString: "")
    f.stringValue = value
    f.isEditable = true
    f.isBezeled = true
    f.bezelStyle = .roundedBezel
    f.changed = changed
    f.entered = entered
    f.delegate = f
    f.target = f
    f.action = #selector(FireField.fire(_:))
    f.cell?.sendsActionOnEndEditing = false
    f.controlSize = .large
    f.font = .systemFont(ofSize: 13)
    f.setAccessibilityLabel(name)
    f.translatesAutoresizingMaskIntoConstraints = false
    f.widthAnchor.constraint(equalToConstant: width).isActive = true
    return f
}

func label(_ s: String, _ size: CGFloat = 13, _ weight: NSFont.Weight = .regular, _ color: NSColor? = nil) -> NSTextField {
    let v = NSTextField(labelWithString: s)
    v.font = .systemFont(ofSize: size, weight: weight)
    v.textColor = color ?? .labelColor
    v.lineBreakMode = .byTruncatingTail
    v.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(250), for: .horizontal)
    return v
}

func text(_ s: String, _ size: CGFloat = 13, _ color: NSColor? = nil) -> NSTextField {
    let v = NSTextField(wrappingLabelWithString: s)
    v.font = .systemFont(ofSize: size)
    v.textColor = color ?? .secondaryLabelColor
    v.isSelectable = false
    v.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(250), for: .horizontal)
    return v
}

func symbolImage(_ name: String) -> NSImage {
    guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil) else {
        fatalError("no SF Symbol named \(name)")
    }
    return image
}

func symbol(_ name: String, _ size: CGFloat, _ color: NSColor? = nil, _ width: CGFloat? = nil) -> NSImageView {
    let v = NSImageView(image: symbolImage(name))
    v.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: size, weight: .regular)
    v.contentTintColor = color ?? .secondaryLabelColor
    if let width {
        v.translatesAutoresizingMaskIntoConstraints = false
        v.widthAnchor.constraint(equalToConstant: width).isActive = true
    }
    return keepSize(v)
}

func makeRow(_ views: [NSView], _ spacing: CGFloat = 10) -> NSStackView {
    let s = NSStackView(views: views)
    s.spacing = spacing
    s.alignment = .centerY
    s.distribution = .fill
    return s
}

func makeColumn(_ views: [NSView], _ spacing: CGFloat = 4) -> NSStackView {
    let s = NSStackView(views: views)
    s.orientation = .vertical
    s.spacing = spacing
    s.alignment = .leading
    for v in views {
        v.translatesAutoresizingMaskIntoConstraints = false
        v.widthAnchor.constraint(equalTo: s.widthAnchor).isActive = true
    }
    return s
}

func spacer() -> NSView {
    let v = NSView()
    v.setContentHuggingPriority(NSLayoutConstraint.Priority(1), for: .horizontal)
    v.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(1), for: .horizontal)
    return v
}

func pin(_ v: NSView, _ to: NSView, _ top: CGFloat = 0, _ left: CGFloat = 0, _ bottom: CGFloat = 0, _ right: CGFloat = 0) {
    v.translatesAutoresizingMaskIntoConstraints = false
    to.addSubview(v)
    NSLayoutConstraint.activate([
        v.topAnchor.constraint(equalTo: to.topAnchor, constant: top),
        v.bottomAnchor.constraint(equalTo: to.bottomAnchor, constant: -bottom),
        v.leadingAnchor.constraint(equalTo: to.leadingAnchor, constant: left),
        v.trailingAnchor.constraint(equalTo: to.trailingAnchor, constant: -right),
    ])
}

func box(_ rows: [NSView], _ fill: NSColor? = nil) -> NSBox {
    let b = NSBox()
    b.boxType = .custom
    b.borderWidth = 0
    b.cornerRadius = 10
    b.fillColor = fill ?? NSColor.quaternarySystemFill
    b.contentViewMargins = NSSize(width: 0, height: 0)
    var views: [NSView] = []
    for (i, r) in rows.enumerated() {
        if i > 0 {
            let line = NSBox()
            line.boxType = .separator
            views.append(line)
        }
        let padded = NSView()
        pin(r, padded, 11, 14, 11, 14)
        views.append(padded)
    }
    let col = makeColumn(views, 0)
    col.translatesAutoresizingMaskIntoConstraints = false
    let cv = b.contentView!
    cv.addSubview(col)
    NSLayoutConstraint.activate([
        col.topAnchor.constraint(equalTo: cv.topAnchor),
        col.bottomAnchor.constraint(equalTo: cv.bottomAnchor),
        col.leadingAnchor.constraint(equalTo: cv.leadingAnchor),
        col.trailingAnchor.constraint(equalTo: cv.trailingAnchor),
    ])
    return b
}

func warning(_ s: String) -> NSBox {
    let sign = symbol("exclamationmark.triangle.fill", 16, .systemOrange)
    let words = text(s, 13, .labelColor)
    return box([makeRow([sign, words])], NSColor.systemOrange.withAlphaComponent(0.12))
}

func section(_ title: String) -> NSTextField { label(title, 13, .semibold) }

func setting(_ name: String, note: String, control: NSView? = nil) -> NSView {
    var words: [NSView] = [label(name)]
    if !note.isEmpty { words.append(text(note, 12)) }
    if let control { return makeRow([makeColumn(words, 2), control], 16) }
    return makeColumn(words, 2)
}

func heading(_ title: String, _ note: String) -> NSStackView {
    makeColumn([label(title, 22, .bold), text(note)])
}

final class FlippedView: NSView { override var isFlipped: Bool { true } }

func makePage(_ body: [NSView], _ left: [NSView] = [], _ right: [NSView] = []) -> NSView {
    let v = NSView()
    let inside = FlippedView()
    let scroll = NSScrollView()
    let col = makeColumn(body, 14)
    pin(col, inside, 18, uiEdge, 14, uiEdge)
    scroll.drawsBackground = false
    scroll.hasVerticalScroller = true
    scroll.autohidesScrollers = true
    scroll.automaticallyAdjustsContentInsets = false
    scroll.documentView = inside
    scroll.translatesAutoresizingMaskIntoConstraints = false
    inside.translatesAutoresizingMaskIntoConstraints = false
    v.addSubview(scroll)
    let clip = scroll.contentView
    var rules = [
        scroll.topAnchor.constraint(equalTo: v.safeAreaLayoutGuide.topAnchor),
        scroll.leadingAnchor.constraint(equalTo: v.leadingAnchor),
        scroll.trailingAnchor.constraint(equalTo: v.trailingAnchor),
        inside.topAnchor.constraint(equalTo: clip.topAnchor),
        inside.leadingAnchor.constraint(equalTo: clip.leadingAnchor),
        inside.trailingAnchor.constraint(equalTo: clip.trailingAnchor),
    ]
    if !left.isEmpty || !right.isEmpty {
        let footer = makeRow(left + [spacer()] + right)
        footer.translatesAutoresizingMaskIntoConstraints = false
        v.addSubview(footer)
        rules += [
            scroll.bottomAnchor.constraint(equalTo: footer.topAnchor),
            footer.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: uiEdge),
            footer.trailingAnchor.constraint(equalTo: v.trailingAnchor, constant: -uiEdge),
            footer.bottomAnchor.constraint(equalTo: v.bottomAnchor, constant: -22),
        ]
    } else {
        rules.append(scroll.bottomAnchor.constraint(equalTo: v.bottomAnchor))
    }
    NSLayoutConstraint.activate(rules)
    return v
}

func fillPage(_ body: [NSView]) -> NSView {
    let v = NSView()
    let c = makeColumn(body, 14)
    c.distribution = .fill
    for part in body.dropLast() {
        part.setContentHuggingPriority(NSLayoutConstraint.Priority(750), for: .vertical)
    }
    c.translatesAutoresizingMaskIntoConstraints = false
    v.addSubview(c)
    NSLayoutConstraint.activate([
        c.topAnchor.constraint(equalTo: v.safeAreaLayoutGuide.topAnchor, constant: 18),
        c.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: uiEdge),
        c.trailingAnchor.constraint(equalTo: v.trailingAnchor, constant: -uiEdge),
        c.bottomAnchor.constraint(equalTo: v.bottomAnchor, constant: -18),
    ])
    return v
}

func sideBySide(_ left: NSView, _ right: NSView, _ rightWidth: CGFloat) -> NSView {
    let v = NSView()
    for s in [left, right] {
        s.translatesAutoresizingMaskIntoConstraints = false
        v.addSubview(s)
        s.topAnchor.constraint(equalTo: v.topAnchor).isActive = true
        s.bottomAnchor.constraint(equalTo: v.bottomAnchor).isActive = true
    }
    NSLayoutConstraint.activate([
        left.leadingAnchor.constraint(equalTo: v.leadingAnchor),
        right.leadingAnchor.constraint(equalTo: left.trailingAnchor, constant: 18),
        right.trailingAnchor.constraint(equalTo: v.trailingAnchor),
        right.widthAnchor.constraint(equalToConstant: rightWidth),
    ])
    return v
}

func stretch(_ views: [NSView], tall: Int, spacing: CGFloat = 10) -> NSStackView {
    let c = makeColumn(views, spacing)
    c.distribution = .fill
    for (i, v) in views.enumerated() {
        v.setContentHuggingPriority(NSLayoutConstraint.Priority(i == tall ? 1 : 750), for: .vertical)
    }
    return c
}

final class LogBox {
    let view = NSTextView.scrollableTextView()
    private let words: NSTextView
    init(lines: [String]) {
        view.drawsBackground = false
        words = view.documentView! as! NSTextView
        words.isEditable = false
        words.drawsBackground = false
        add(lines)
    }
    func add(_ lines: [String]) {
        guard !lines.isEmpty else { return }
        let store = words.textStorage!
        store.append(styled(lines.map { $0 + "\n" }.joined(), 12))
        words.scrollRangeToVisible(NSRange(location: store.length, length: 0))
    }
}

func styled(_ s: String, _ size: CGFloat = 11, _ color: NSColor? = nil, _ weight: NSFont.Weight = .regular) -> NSAttributedString {
    NSAttributedString(string: s, attributes: [
        .font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight),
        .foregroundColor: color ?? NSColor.labelColor,
    ])
}

func drawText(_ s: NSAttributedString, x: CGFloat, y: CGFloat, across: CGFloat = 0, down: CGFloat = 0) {
    let size = s.size()
    s.draw(at: NSPoint(x: x - size.width * across, y: y - size.height * down))
}

func picture(_ frame: CapturedFrame) -> NSImage? {
    guard frame.width > 0, frame.height > 0, !frame.bgr.isEmpty else { return nil }
    guard let ctx = CGContext(data: nil, width: frame.width, height: frame.height,
                              bitsPerComponent: 8, bytesPerRow: frame.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
          let dst = ctx.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
    frame.bgr.withUnsafeBufferPointer { src in
        for i in 0..<frame.width * frame.height { // BGR -> RGB
            dst[i * 4] = src[i * 3 + 2]
            dst[i * 4 + 1] = src[i * 3 + 1]
            dst[i * 4 + 2] = src[i * 3]
        }
    }
    guard let cg = ctx.makeImage() else { return nil }
    return NSImage(cgImage: cg, size: NSSize(width: frame.width, height: frame.height))
}

func message(_ icon: String, _ title: String, _ note: String, _ buttons: [NSView] = [], _ color: NSColor? = nil) -> NSView {
    let words = text(note)
    words.alignment = .center
    words.widthAnchor.constraint(lessThanOrEqualToConstant: 420).isActive = true
    var views: [NSView] = [symbol(icon, 52, color), label(title, 20, .bold), words]
    if !buttons.isEmpty { views.append(makeRow(buttons)) }
    let s = NSStackView(views: views)
    s.orientation = .vertical
    s.alignment = .centerX
    s.spacing = 10
    s.setCustomSpacing(18, after: views[0])
    s.setCustomSpacing(20, after: words)
    let v = NSView()
    s.translatesAutoresizingMaskIntoConstraints = false
    v.addSubview(s)
    NSLayoutConstraint.activate([
        s.centerXAnchor.constraint(equalTo: v.centerXAnchor),
        s.centerYAnchor.constraint(equalTo: v.safeAreaLayoutGuide.centerYAnchor, constant: -16),
        s.widthAnchor.constraint(lessThanOrEqualTo: v.widthAnchor, constant: -56),
    ])
    return v
}

// -- окно: список страниц слева, одна страница справа --------------------------------------------

struct SidebarItem {
    var title: String
    var symbol: String = ""
    var build: (() -> NSView)?
}

final class SidebarController: NSViewController, NSTableViewDataSource, NSTableViewDelegate {
    var items: [SidebarItem] = []
    var picked: (Int) -> Void = { _ in }
    let table = NSTableView()

    override func loadView() {
        table.addTableColumn(NSTableColumn(identifier: NSUserInterfaceItemIdentifier("page")))
        table.headerView = nil
        table.style = .sourceList
        table.floatsGroupRows = false
        table.allowsEmptySelection = false
        table.dataSource = self
        table.delegate = self
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        view = scroll
    }

    func numberOfRows(in tableView: NSTableView) -> Int { items.count }
    func tableView(_ tableView: NSTableView, isGroupRow row: Int) -> Bool { items[row].build == nil }
    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { items[row].build != nil }
    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat { items[row].build != nil ? 34 : 28 }

    func tableViewSelectionDidChange(_ notification: Notification) {
        if table.selectedRow >= 0 { picked(table.selectedRow) }
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let item = items[row]
        let content: NSView
        if item.build == nil {
            content = label(item.title, 11, .semibold, .secondaryLabelColor)
        } else {
            content = makeRow([symbol(item.symbol, 15, nil, 24), label(item.title, 13, .medium), spacer()], 8)
        }
        let cell = NSTableCellView()
        content.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
            content.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
            content.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }
}

final class ShellController: NSSplitViewController {
    let sidebar = SidebarController()
    let content = NSViewController()
    var pages: [Int: NSView] = [:]

    override func viewDidLoad() {
        super.viewDidLoad()
        content.view = NSView()
        let left = NSSplitViewItem(sidebarWithViewController: sidebar)
        left.minimumThickness = 200
        left.maximumThickness = 260
        left.canCollapse = false
        addSplitViewItem(left)
        addSplitViewItem(NSSplitViewItem(viewController: content))
    }

    func showItems(_ items: [SidebarItem], _ selected: Int) {
        _ = view; _ = sidebar.view
        pages = [:]
        sidebar.items = items
        sidebar.picked = { _ in }
        sidebar.table.reloadData()
        sidebar.table.selectRowIndexes(IndexSet(integer: selected), byExtendingSelection: false)
        sidebar.picked = openPage
        openPage(selected)
    }

    func select(_ i: Int) {
        sidebar.table.selectRowIndexes(IndexSet(integer: i), byExtendingSelection: false)
    }

    func openPage(_ i: Int) {
        if pages[i] == nil { pages[i] = sidebar.items[i].build?() ?? NSView() }
        for old in content.view.subviews { old.removeFromSuperview() }
        pin(pages[i]!, content.view)
    }
}

func makeWindow(_ title: String, _ size: (CGFloat, CGFloat) = (1100, 760)) -> (NSWindow, ShellController) {
    let style: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
    let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: size.0, height: size.1),
                     styleMask: style, backing: .buffered, defer: true)
    let shell = ShellController()
    w.title = title
    w.toolbar = NSToolbar(identifier: "main")
    w.toolbarStyle = .unifiedCompact
    w.titlebarAppearsTransparent = true
    w.isReleasedWhenClosed = false
    w.contentViewController = shell
    w.setContentSize(NSSize(width: size.0, height: size.1))
    w.minSize = NSSize(width: 900, height: 700)
    w.center()
    return (w, shell)
}

final class ClosureMenuItem: NSMenuItem {
    var run: () -> Void = {}
    @objc func fire(_ sender: Any?) { run() }
}

func makeMenu(_ menus: [(String, [(String, String, Any)?])]) {
    let main = NSMenu()
    for (title, items) in menus {
        let menu = NSMenu(title: title)
        for item in items {
            if item == nil { menu.addItem(.separator()); continue }
            let (name, key, action) = item!
            if let fn = action as? () -> Void {
                let m = ClosureMenuItem(title: name, action: #selector(ClosureMenuItem.fire(_:)), keyEquivalent: key)
                m.run = fn
                m.target = m
                menu.addItem(m)
            } else {
                menu.addItem(NSMenuItem(title: name, action: Selector((action as! String)), keyEquivalent: key))
            }
        }
        let holder = NSMenuItem()
        holder.submenu = menu
        main.addItem(holder)
    }
    NSApp.mainMenu = main
}
