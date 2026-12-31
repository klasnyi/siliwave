"""The look of Silidisk for this window: AppKit through PyObjC. macOS only.

A port of Silidisk's Sources/Views.swift, Layout.swift, Sidebar.swift and Window.swift, under the
same names. The colours are the system's own, so light and dark come for free: never write hex.
Text comes here already translated (`tr`)."""

from __future__ import annotations

from collections.abc import Callable, Sequence
from dataclasses import dataclass
from typing import Any

import cv2
import numpy as np
import objc
from AppKit import (
    NSApplication,
    NSBackingStoreBuffered,
    NSBox,
    NSBoxCustom,
    NSBoxSeparator,
    NSButton,
    NSButtonTypeRadio,
    NSButtonTypeSwitch,
    NSColor,
    NSControlSizeLarge,
    NSControlStateValueOn,
    NSFont,
    NSFontAttributeName,
    NSFontWeightBold,
    NSFontWeightMedium,
    NSFontWeightRegular,
    NSFontWeightSemibold,
    NSForegroundColorAttributeName,
    NSImage,
    NSImageLeading,
    NSImageSymbolConfiguration,
    NSImageView,
    NSLayoutAttributeCenterX,
    NSLayoutAttributeCenterY,
    NSLayoutAttributeLeading,
    NSLayoutConstraint,
    NSLayoutConstraintOrientationHorizontal,
    NSLayoutConstraintOrientationVertical,
    NSLineBreakByTruncatingTail,
    NSMenu,
    NSMenuItem,
    NSPopUpButton,
    NSScrollView,
    NSSegmentedControl,
    NSSegmentSwitchTrackingSelectOne,
    NSSlider,
    NSSplitViewController,
    NSSplitViewItem,
    NSStackView,
    NSStackViewDistributionFill,
    NSSwitch,
    NSTableCellView,
    NSTableColumn,
    NSTableView,
    NSTableViewStyleSourceList,
    NSTextAlignmentCenter,
    NSTextField,
    NSTextView,
    NSToolbar,
    NSUserInterfaceLayoutOrientationVertical,
    NSView,
    NSViewController,
    NSWindow,
    NSWindowStyleMaskClosable,
    NSWindowStyleMaskFullSizeContentView,
    NSWindowStyleMaskMiniaturizable,
    NSWindowStyleMaskResizable,
    NSWindowStyleMaskTitled,
    NSWindowToolbarStyleUnifiedCompact,
)
from Foundation import (
    NSAttributedString,
    NSData,
    NSIndexSet,
    NSMakePoint,
    NSMakeRange,
    NSMakeRect,
    NSMakeSize,
    NSObject,
)

REGULAR, MEDIUM, SEMIBOLD, BOLD = (
    NSFontWeightRegular,
    NSFontWeightMedium,
    NSFontWeightSemibold,
    NSFontWeightBold,
)
EDGE = 28  # the page's margin on both sides
_H = NSLayoutConstraintOrientationHorizontal
_V = NSLayoutConstraintOrientationVertical

# -- small pieces -------------------------------------------------------------------------------


class ActionButton(NSButton):
    """`run` is called on a click. Unlike in Silidisk it survives leaving the window: the pages
    here are kept and shown again, not built anew."""

    def fire_(self, _sender: Any) -> None:
        self.run()


def keep_size(v: Any) -> Any:
    v.setContentHuggingPriority_forOrientation_(1000, _H)
    v.setContentCompressionResistancePriority_forOrientation_(1000, _H)
    return v


def _action_button(title: str, run: Callable[[], None]) -> Any:
    b = ActionButton.buttonWithTitle_target_action_(title, None, "fire:")
    b.setTarget_(b)
    b.run = run
    return keep_size(b)


def button(title: str, run: Callable[[], None], symbol_name: str | None = None) -> Any:
    b = _action_button(title, run)
    b.setControlSize_(NSControlSizeLarge)
    if symbol_name:
        b.setImage_(_symbol_image(symbol_name))
        b.setImagePosition_(NSImageLeading)
    return b


def primary(b: Any) -> Any:
    """The one main button of the page: blue, and Return presses it."""
    b.setKeyEquivalent_("\r")
    return b


def dangerous(b: Any) -> Any:
    b.setBezelColor_(NSColor.systemRedColor())
    return b


def checkbox(title: str, on: bool, changed: Callable[[bool], None]) -> Any:
    b = _action_button(title, lambda: changed(b.state() == NSControlStateValueOn))
    b.setButtonType_(NSButtonTypeSwitch)
    b.setState_(int(on))
    return b


def radio(name: str, run: Callable[[], None]) -> Any:
    """Only the circle; whoever makes several switches the others off."""
    b = _action_button("", run)
    b.setButtonType_(NSButtonTypeRadio)
    b.setAccessibilityLabel_(name)
    return b


class Switch(NSSwitch):
    def fire_(self, _sender: Any) -> None:
        self.changed(self.state() == NSControlStateValueOn)


def switch(on: bool, changed: Callable[[bool], None], name: str) -> Any:
    s = Switch.alloc().init()
    s.setState_(int(on))
    s.changed = changed
    s.setTarget_(s)
    s.setAction_("fire:")
    s.setAccessibilityLabel_(name)
    return keep_size(s)


class Slider(NSSlider):
    def fire_(self, _sender: Any) -> None:
        self.changed(self.doubleValue())


def slider(
    value: float, least: float, most: float, changed: Callable[[float], None], name: str
) -> Any:
    s = Slider.alloc().init()
    s.setMinValue_(least)
    s.setMaxValue_(most)
    s.setDoubleValue_(value)
    s.changed = changed
    s.setTarget_(s)
    s.setAction_("fire:")
    s.setAccessibilityLabel_(name)
    s.widthAnchor().constraintEqualToConstant_(200).setActive_(True)
    return s


class Segments(NSSegmentedControl):
    def fire_(self, _sender: Any) -> None:
        self.changed(self.selectedSegment())


def segments(titles: Sequence[str], selected: int, changed: Callable[[int], None], name: str) -> Any:
    """A few views of one place, one of them shown."""
    s = Segments.segmentedControlWithLabels_trackingMode_target_action_(
        list(titles), NSSegmentSwitchTrackingSelectOne, None, "fire:"
    )
    s.setSelectedSegment_(selected)
    s.changed = changed
    s.setTarget_(s)
    s.setAccessibilityLabel_(name)
    return keep_size(s)


class Popup(NSPopUpButton):
    def fire_(self, _sender: Any) -> None:
        self.changed(self.indexOfSelectedItem())


def popup(titles: Sequence[str], selected: int, changed: Callable[[int], None], name: str) -> Any:
    """`changed` gets the index of the choice; `name` is what VoiceOver says."""
    p = Popup.alloc().initWithFrame_pullsDown_(NSMakeRect(0, 0, 0, 0), False)
    for title in titles:  # one by one: addItemsWithTitles_ drops repeated titles
        p.menu().addItemWithTitle_action_keyEquivalent_(title, None, "")
    p.selectItemAtIndex_(selected)
    p.changed = changed
    p.setTarget_(p)
    p.setAction_("fire:")
    p.setAccessibilityLabel_(name)
    return keep_size(p)


class Field(NSTextField):
    def controlTextDidChange_(self, _note: Any) -> None:
        self.changed(self.stringValue())

    def fire_(self, _sender: Any) -> None:
        self.entered()


def field(
    value: str,
    name: str,
    width: float = 90,
    changed: Callable[[str], None] = lambda _s: None,
    entered: Callable[[], None] = lambda: None,
) -> Any:
    """`changed` gets the text after every key, `entered` is Return; `name` is for VoiceOver."""
    f = Field.textFieldWithString_(value)
    f.changed, f.entered = changed, entered
    f.setDelegate_(f)
    f.setTarget_(f)
    f.setAction_("fire:")
    f.cell().setSendsActionOnEndEditing_(False)
    f.setControlSize_(NSControlSizeLarge)
    f.setFont_(NSFont.systemFontOfSize_(13))
    f.setAccessibilityLabel_(name)
    f.widthAnchor().constraintEqualToConstant_(width).setActive_(True)
    return f


def label(s: str, size: float = 13, weight: float = REGULAR, color: Any = None) -> Any:
    """One line; too long a line is cut with an ellipsis."""
    v = NSTextField.labelWithString_(s)
    v.setFont_(NSFont.systemFontOfSize_weight_(size, weight))
    v.setTextColor_(color or NSColor.labelColor())
    v.setLineBreakMode_(NSLineBreakByTruncatingTail)
    v.setContentCompressionResistancePriority_forOrientation_(250, _H)
    return v


def text(s: str, size: float = 13, color: Any = None) -> Any:
    """Many lines, wrapped to the width there is."""
    v = NSTextField.wrappingLabelWithString_(s)
    v.setFont_(NSFont.systemFontOfSize_(size))
    v.setTextColor_(color or NSColor.secondaryLabelColor())
    v.setSelectable_(False)
    v.setContentCompressionResistancePriority_forOrientation_(250, _H)
    return v


def _symbol_image(name: str) -> Any:
    image = NSImage.imageWithSystemSymbolName_accessibilityDescription_(name, None)
    if image is None:
        raise ValueError(f"no SF Symbol named {name!r}")
    return image


def symbol(name: str, size: float, color: Any = None, width: float | None = None) -> Any:
    v = NSImageView.imageViewWithImage_(_symbol_image(name))
    v.setSymbolConfiguration_(
        NSImageSymbolConfiguration.configurationWithPointSize_weight_(size, REGULAR)
    )
    v.setContentTintColor_(color or NSColor.secondaryLabelColor())
    if width:
        v.widthAnchor().constraintEqualToConstant_(width).setActive_(True)
    return keep_size(v)


# -- putting them together ----------------------------------------------------------------------


def row(views: Sequence[Any], spacing: float = 10) -> Any:
    s = NSStackView.stackViewWithViews_(list(views))
    s.setSpacing_(spacing)
    s.setAlignment_(NSLayoutAttributeCenterY)
    s.setDistribution_(NSStackViewDistributionFill)
    return s


def column(views: Sequence[Any], spacing: float = 4) -> Any:
    """Every view takes the whole width."""
    s = NSStackView.stackViewWithViews_(list(views))
    s.setOrientation_(NSUserInterfaceLayoutOrientationVertical)
    s.setSpacing_(spacing)
    s.setAlignment_(NSLayoutAttributeLeading)
    for v in views:
        v.widthAnchor().constraintEqualToAnchor_(s.widthAnchor()).setActive_(True)
    return s


def spacer() -> Any:
    v = NSView.alloc().init()
    v.setContentHuggingPriority_forOrientation_(1, _H)
    v.setContentCompressionResistancePriority_forOrientation_(1, _H)
    return v


def pin(
    v: Any, to: Any, top: float = 0, left: float = 0, bottom: float = 0, right: float = 0
) -> None:
    """Put `v` inside `to`, this far from its edges."""
    v.setTranslatesAutoresizingMaskIntoConstraints_(False)
    to.addSubview_(v)
    NSLayoutConstraint.activateConstraints_(
        [
            v.topAnchor().constraintEqualToAnchor_constant_(to.topAnchor(), top),
            v.bottomAnchor().constraintEqualToAnchor_constant_(to.bottomAnchor(), -bottom),
            v.leadingAnchor().constraintEqualToAnchor_constant_(to.leadingAnchor(), left),
            v.trailingAnchor().constraintEqualToAnchor_constant_(to.trailingAnchor(), -right),
        ]
    )


def box(rows: Sequence[Any], fill: Any = None) -> Any:
    """Rows in one rounded card with thin lines between them, as in System Settings."""
    b = NSBox.alloc().init()
    b.setBoxType_(NSBoxCustom)
    b.setBorderWidth_(0)
    b.setCornerRadius_(10)
    b.setFillColor_(fill or NSColor.quaternarySystemFillColor())
    b.setContentViewMargins_(NSMakeSize(0, 0))
    views = []
    for r in rows:
        if views:
            line = NSBox.alloc().init()
            line.setBoxType_(NSBoxSeparator)
            views.append(line)
        padded = NSView.alloc().init()
        pin(r, padded, 11, 14, 11, 14)
        views.append(padded)
    pin(column(views, 0), b.contentView())
    return b


def warning(s: str) -> Any:
    sign = symbol("exclamationmark.triangle.fill", 16, NSColor.systemOrangeColor())
    words = text(s, 13, NSColor.labelColor())
    return box([row([sign, words])], NSColor.systemOrangeColor().colorWithAlphaComponent_(0.12))


def section(title: str) -> Any:
    return label(title, 13, SEMIBOLD)


def setting(name: str, note: str, control: Any = None) -> Any:
    """A line of a card: what it is, a word of explanation under it, the control on the right."""
    words = [label(name)] + ([text(note, 12)] if note else [])
    return row([column(words, 2), control], 16) if control else column(words, 2)


def heading(title: str, note: str) -> Any:
    return column([label(title, 22, BOLD), text(note)])


# -- pages --------------------------------------------------------------------------------------


class Flipped(NSView):
    """A page longer than the window starts from its top."""

    def isFlipped(self) -> bool:
        return True


def page(body: Sequence[Any], left: Sequence[Any] = (), right: Sequence[Any] = ()) -> Any:
    """The body scrolls; the buttons, if any, stay in their place under it."""
    v, inside, scroll = NSView.alloc().init(), Flipped.alloc().init(), NSScrollView.alloc().init()
    pin(column(body, 14), inside, 18, EDGE, 14, EDGE)
    scroll.setDrawsBackground_(False)
    scroll.setHasVerticalScroller_(True)
    scroll.setAutohidesScrollers_(True)
    scroll.setAutomaticallyAdjustsContentInsets_(False)
    scroll.setDocumentView_(inside)
    for s in (scroll, inside):
        s.setTranslatesAutoresizingMaskIntoConstraints_(False)
    v.addSubview_(scroll)
    clip = scroll.contentView()
    rules = [
        scroll.topAnchor().constraintEqualToAnchor_(v.safeAreaLayoutGuide().topAnchor()),
        scroll.leadingAnchor().constraintEqualToAnchor_(v.leadingAnchor()),
        scroll.trailingAnchor().constraintEqualToAnchor_(v.trailingAnchor()),
        inside.topAnchor().constraintEqualToAnchor_(clip.topAnchor()),
        inside.leadingAnchor().constraintEqualToAnchor_(clip.leadingAnchor()),
        inside.trailingAnchor().constraintEqualToAnchor_(clip.trailingAnchor()),
    ]
    if left or right:
        footer = row([*left, spacer(), *right])
        footer.setTranslatesAutoresizingMaskIntoConstraints_(False)
        v.addSubview_(footer)
        rules += [
            scroll.bottomAnchor().constraintEqualToAnchor_(footer.topAnchor()),
            footer.leadingAnchor().constraintEqualToAnchor_constant_(v.leadingAnchor(), EDGE),
            footer.trailingAnchor().constraintEqualToAnchor_constant_(v.trailingAnchor(), -EDGE),
            footer.bottomAnchor().constraintEqualToAnchor_constant_(v.bottomAnchor(), -22),
        ]
    else:
        rules.append(scroll.bottomAnchor().constraintEqualToAnchor_(v.bottomAnchor()))
    NSLayoutConstraint.activateConstraints_(rules)
    return v


def fill(body: Sequence[Any]) -> Any:
    """A page that does not scroll: the last view takes all the height that is left."""
    v, c = NSView.alloc().init(), column(body, 14)
    c.setDistribution_(NSStackViewDistributionFill)
    for part in body[:-1]:
        part.setContentHuggingPriority_forOrientation_(750, _V)
    c.setTranslatesAutoresizingMaskIntoConstraints_(False)
    v.addSubview_(c)
    top = v.safeAreaLayoutGuide().topAnchor()
    NSLayoutConstraint.activateConstraints_(
        [
            c.topAnchor().constraintEqualToAnchor_constant_(top, 18),
            c.leadingAnchor().constraintEqualToAnchor_constant_(v.leadingAnchor(), EDGE),
            c.trailingAnchor().constraintEqualToAnchor_constant_(v.trailingAnchor(), -EDGE),
            c.bottomAnchor().constraintEqualToAnchor_constant_(v.bottomAnchor(), -18),
        ]
    )
    return v


def side_by_side(left: Any, right: Any, right_width: float) -> Any:
    """Two views of full height; the left one takes the width that is left."""
    v = NSView.alloc().init()
    for s in (left, right):
        s.setTranslatesAutoresizingMaskIntoConstraints_(False)
        v.addSubview_(s)
        s.topAnchor().constraintEqualToAnchor_(v.topAnchor()).setActive_(True)
        s.bottomAnchor().constraintEqualToAnchor_(v.bottomAnchor()).setActive_(True)
    NSLayoutConstraint.activateConstraints_(
        [
            left.leadingAnchor().constraintEqualToAnchor_(v.leadingAnchor()),
            right.leadingAnchor().constraintEqualToAnchor_constant_(left.trailingAnchor(), 18),
            right.trailingAnchor().constraintEqualToAnchor_(v.trailingAnchor()),
            right.widthAnchor().constraintEqualToConstant_(right_width),
        ]
    )
    return v


def stretch(views: Sequence[Any], tall: int, spacing: float = 10) -> Any:
    """A column of full height where the view number `tall` takes what the others leave."""
    c = column(views, spacing)
    c.setDistribution_(NSStackViewDistributionFill)
    for i, v in enumerate(views):
        v.setContentHuggingPriority_forOrientation_(1 if i == tall else 750, _V)
    return c


class Log(NSObject):
    """Lines of text, the newest at the bottom; `view` goes on the page."""

    @objc.python_method
    def setup(self, lines: Sequence[str]) -> Any:
        self.view = NSTextView.scrollableTextView()
        self.view.setDrawsBackground_(False)
        self.words = self.view.documentView()
        self.words.setEditable_(False)
        self.words.setDrawsBackground_(False)
        self.add(lines)
        return self

    @objc.python_method
    def add(self, lines: Sequence[str]) -> None:
        if not lines:
            return
        store = self.words.textStorage()
        store.appendAttributedString_(styled("".join(s + "\n" for s in lines), 12))
        self.words.scrollRangeToVisible_(NSMakeRange(store.length(), 0))


# -- drawing by hand ----------------------------------------------------------------------------


def styled(s: str, size: float = 11, color: Any = None, weight: float = REGULAR) -> Any:
    look = {
        NSFontAttributeName: NSFont.monospacedDigitSystemFontOfSize_weight_(size, weight),
        NSForegroundColorAttributeName: color or NSColor.labelColor(),
    }
    return NSAttributedString.alloc().initWithString_attributes_(s, look)


def draw_text(s: Any, x: float, y: float, across: float = 0, down: float = 0) -> None:
    """`s` (from `styled`) at (x, y) of a flipped view; `across` and `down` say which part of the
    text stands there: 0 its left or top edge, 0.5 the middle, 1 the right or bottom edge."""
    size = s.size()
    s.drawAtPoint_(NSMakePoint(x - size.width * across, y - size.height * down))


def picture(frame: np.ndarray) -> Any:
    """A BGR or BGRA frame as an NSImage. BMP: nothing to compress, it is drawn five times a
    second; PNG only where there is transparency, which BMP readers ignore."""
    ok, data = cv2.imencode(".png" if frame.shape[2] == 4 else ".bmp", frame)
    if not ok:
        raise ValueError("не удалось закодировать кадр")
    return NSImage.alloc().initWithData_(NSData.dataWithBytes_length_(data.tobytes(), data.size))


def message(icon: str, title: str, note: str, buttons: Sequence[Any] = (), color: Any = None) -> Any:
    """A page with nothing but a large symbol, a line and a note in the middle."""
    words = text(note)
    words.setAlignment_(NSTextAlignmentCenter)
    words.widthAnchor().constraintLessThanOrEqualToConstant_(420).setActive_(True)
    views = [symbol(icon, 52, color), label(title, 20, BOLD), words]
    if buttons:
        views.append(row(buttons))
    s, v = NSStackView.stackViewWithViews_(views), NSView.alloc().init()
    s.setOrientation_(NSUserInterfaceLayoutOrientationVertical)
    s.setAlignment_(NSLayoutAttributeCenterX)
    s.setSpacing_(10)
    s.setCustomSpacing_afterView_(18, views[0])
    s.setCustomSpacing_afterView_(20, words)
    s.setTranslatesAutoresizingMaskIntoConstraints_(False)
    v.addSubview_(s)
    middle = v.safeAreaLayoutGuide().centerYAnchor()
    NSLayoutConstraint.activateConstraints_(
        [
            s.centerXAnchor().constraintEqualToAnchor_(v.centerXAnchor()),
            s.centerYAnchor().constraintEqualToAnchor_constant_(middle, -16),
            s.widthAnchor().constraintLessThanOrEqualToAnchor_constant_(v.widthAnchor(), -56),
        ]
    )
    return v


# -- the window: a list of pages on the left, one page on the right -----------------------------


@dataclass(frozen=True)
class Item:
    """A line of the sidebar; without `build` it is the title of a group."""

    title: str
    symbol: str = ""
    build: Callable[[], Any] | None = None  # makes the page's view, once, when first opened


class Sidebar(NSViewController):
    def loadView(self) -> None:
        self.items: list[Item] = []
        self.picked: Callable[[int], None] = lambda _i: None
        t = self.table = NSTableView.alloc().init()
        t.addTableColumn_(NSTableColumn.alloc().initWithIdentifier_("page"))
        t.setHeaderView_(None)
        t.setStyle_(NSTableViewStyleSourceList)
        t.setFloatsGroupRows_(False)
        t.setAllowsEmptySelection_(False)
        t.setDataSource_(self)
        t.setDelegate_(self)
        scroll = NSScrollView.alloc().init()
        scroll.setDocumentView_(t)
        scroll.setDrawsBackground_(False)
        scroll.setHasVerticalScroller_(True)
        scroll.setAutohidesScrollers_(True)
        self.setView_(scroll)

    def numberOfRowsInTableView_(self, _t: Any) -> int:
        return len(self.items)

    def tableView_isGroupRow_(self, _t: Any, i: int) -> bool:
        return self.items[i].build is None

    def tableView_shouldSelectRow_(self, _t: Any, i: int) -> bool:
        return self.items[i].build is not None

    def tableView_heightOfRow_(self, _t: Any, i: int) -> float:
        return 34 if self.items[i].build else 28

    def tableViewSelectionDidChange_(self, _note: Any) -> None:
        if self.table.selectedRow() >= 0:
            self.picked(self.table.selectedRow())

    def tableView_viewForTableColumn_row_(self, _t: Any, _column: Any, i: int) -> Any:
        item = self.items[i]
        if item.build is None:
            content = label(item.title, 11, SEMIBOLD, NSColor.secondaryLabelColor())
        else:
            content = row(
                [symbol(item.symbol, 15, width=24), label(item.title, 13, MEDIUM), spacer()], 8
            )
        cell = NSTableCellView.alloc().init()
        content.setTranslatesAutoresizingMaskIntoConstraints_(False)
        cell.addSubview_(content)
        NSLayoutConstraint.activateConstraints_(
            [
                content.leadingAnchor().constraintEqualToAnchor_constant_(cell.leadingAnchor(), 4),
                content.trailingAnchor().constraintEqualToAnchor_constant_(
                    cell.trailingAnchor(), -4
                ),
                content.centerYAnchor().constraintEqualToAnchor_(cell.centerYAnchor()),
            ]
        )
        return cell


class Shell(NSSplitViewController):
    """`show_items` fills the sidebar and opens a page. Call it again after a change of language:
    the pages are built anew, in the new one."""

    def viewDidLoad(self) -> None:
        objc.super(Shell, self).viewDidLoad()
        self.sidebar, self.content = Sidebar.alloc().init(), NSViewController.alloc().init()
        self.content.setView_(NSView.alloc().init())
        self.pages: dict[int, Any] = {}
        left = NSSplitViewItem.sidebarWithViewController_(self.sidebar)
        left.setMinimumThickness_(200)
        left.setMaximumThickness_(260)
        left.setCanCollapse_(False)
        self.addSplitViewItem_(left)
        self.addSplitViewItem_(NSSplitViewItem.splitViewItemWithViewController_(self.content))

    @objc.python_method
    def show_items(self, items: Sequence[Item], selected: int) -> None:
        self.view(), self.sidebar.view()  # both are made on the first call
        self.pages = {}
        self.sidebar.items = list(items)
        self.sidebar.picked = lambda _i: None  # reloading must not open pages on its own
        self.sidebar.table.reloadData()
        self.sidebar.table.selectRowIndexes_byExtendingSelection_(
            NSIndexSet.indexSetWithIndex_(selected), False
        )
        self.sidebar.picked = self.open_page
        self.open_page(selected)

    @objc.python_method
    def select(self, i: int) -> None:
        """Open a page as if it was clicked in the sidebar."""
        self.sidebar.table.selectRowIndexes_byExtendingSelection_(
            NSIndexSet.indexSetWithIndex_(i), False
        )

    @objc.python_method
    def open_page(self, i: int) -> None:
        if i not in self.pages:
            self.pages[i] = self.sidebar.items[i].build()
        for old in list(self.content.view().subviews()):
            old.removeFromSuperview()
        pin(self.pages[i], self.content.view())


def make_window(title: str, size: tuple[float, float] = (1100, 760)) -> tuple[Any, Any]:
    """The window and its Shell. Keep both for as long as the program runs."""
    style = (
        NSWindowStyleMaskTitled
        | NSWindowStyleMaskClosable
        | NSWindowStyleMaskMiniaturizable
        | NSWindowStyleMaskResizable
        | NSWindowStyleMaskFullSizeContentView
    )
    w = NSWindow.alloc().initWithContentRect_styleMask_backing_defer_(
        NSMakeRect(0, 0, *size), style, NSBackingStoreBuffered, True
    )
    shell = Shell.alloc().init()
    w.setTitle_(title)
    w.setToolbar_(NSToolbar.alloc().initWithIdentifier_("main"))
    w.setToolbarStyle_(NSWindowToolbarStyleUnifiedCompact)
    w.setTitlebarAppearsTransparent_(True)
    w.setReleasedWhenClosed_(False)
    w.setContentViewController_(shell)
    w.setContentSize_(NSMakeSize(*size))
    w.setContentMinSize_(NSMakeSize(900, 700))
    w.center()
    return w, shell


class MenuItem(NSMenuItem):
    def fire_(self, _sender: Any) -> None:
        self.run()


def make_menu(menus: Sequence[tuple[str, Sequence[tuple[str, str, Any] | None]]]) -> None:
    """The menu bar: menus of (title, key, action), None for a line between them. An action is a
    function, or the name of a selector for whatever is in focus. The first menu is the app's own.
    Without cut, copy and paste in the menu ⌘C and ⌘V do not work in the fields."""
    main = NSMenu.alloc().init()
    for title, items in menus:
        menu, holder = NSMenu.alloc().initWithTitle_(title), NSMenuItem.alloc().init()
        for item in items:
            if item is None:
                menu.addItem_(NSMenuItem.separatorItem())
                continue
            name, key, action = item
            kind, selector = (MenuItem, "fire:") if callable(action) else (NSMenuItem, action)
            m = kind.alloc().initWithTitle_action_keyEquivalent_(name, selector, key)
            if callable(action):
                m.run = action
                m.setTarget_(m)
            menu.addItem_(m)
        holder.setSubmenu_(menu)
        main.addItem_(holder)
    NSApplication.sharedApplication().setMainMenu_(main)
