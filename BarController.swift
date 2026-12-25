import AppKit

enum Side { case left, right }

/// How one side of the menu bar behaves.
enum Visibility: String, CaseIterable { case hover, shown, hidden }

struct BarConfig: Equatable {
    var menus = Visibility.hover
    var icons = Visibility.hover
    /// Hovering either side shows both.
    var linked = true

    /// macOS shows the menus when the pointer is anywhere in the menu bar. Anything stricter
    /// means keeping the pointer from it until the user clicks, which needs Accessibility.
    var needsAccessibility: Bool { menus == .hidden || (menus == .hover && !linked) }
}

/// Decides when the menus (left) and the status icons (right) are visible.
///
/// Icons: IconHider changes visibility on all displays together.
///
/// Pointer: invisible strips over the menu bar report the pointer arriving. A strip then lets events
/// through, or keeps blocking them if the menus must not notice the pointer. A blocking strip steps
/// aside the moment a button goes down, so the real click reaches the icon untouched, and stays
/// aside until whatever the click opened is closed. Mouse movement is observed only while a strip
/// lets events through, so nothing runs while the pointer is elsewhere.
final class BarController: NSObject {
    /// nil turns everything off.
    var config: BarConfig? {
        didSet {
            guard config != oldValue else { return }
            cancelPendingMove()
            screenChangeWork?.cancel()
            screenChangeWork = nil
            endEngagement()
            side = sideUnderPointer()
            refresh()
        }
    }

    private let hider = IconHider()
    private var strips: [Strip] = []
    private var side: Side?
    private var pendingMove: DispatchWorkItem?
    /// The side whose icon or menu is in use after a click. Everything stays visible and untouched meanwhile.
    private var engaged: Side?
    private var windowsBeforeClick: Set<Int> = []
    private var pendingCheck: DispatchWorkItem?
    private var screenChangeWork: DispatchWorkItem?
    private var tap: CFMachPort?
    private var tapWanted = false
    private var monitor: Any?
    private var monitorMask: NSEvent.EventTypeMask = []

    override init() {
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(accessibilityChanged),
            name: Notification.Name("com.apple.accessibility.api"), object: nil)
    }

    // MARK: State

    private func refresh() {
        guard let config else {
            removeStrips()
            setMonitor([])
            setTapEnabled(false)
            hider.reset()
            return
        }
        let guarding = config.needsAccessibility && AXIsProcessTrusted() && ensureTap()
        func blocks(_ s: Side) -> Bool { guarding && (s == .right || config.menus == .hidden) }
        func passes(_ s: Side) -> Bool { engaged != nil || !blocks(s) && (side == s || (config.linked && side != nil)) }

        var needed: Set<Side> = []
        if config.icons == .hover || guarding { needed.insert(.right) }
        if (config.icons == .hover && config.linked) || blocks(.left) { needed.insert(.left) }
        updateStrips(needed)

        switch config.icons {
        case .shown: hider.reset()
        case .hidden: hider.setHidden(true)
        case .hover:
            func shows(_ side: Side?) -> Bool { side == .right || (config.linked && side == .left) }
            hider.setHidden(!(shows(side) || shows(engaged)))
        }

        for strip in strips where strip.ignoresMouseEvents != passes(strip.side) {
            strip.ignoresMouseEvents.toggle()
        }
        setTapEnabled(engaged == nil && side.map(blocks) == true)
        let observing = side != nil && strips.contains { passes($0.side) }
        setMonitor(observing ? [.mouseMoved, .leftMouseDown, .rightMouseDown]
            : engaged != nil ? [.leftMouseDown, .rightMouseDown] : [])
    }

    fileprivate func pointerChanged() {
        guard sideUnderPointer() != side else {
            cancelPendingMove()
            return
        }
        guard pendingMove == nil else { return }
        // The pointer may only be passing through, for example on its way to a screen above.
        let move = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pendingMove = nil
            self.side = self.sideUnderPointer()
            self.refresh()
            if self.engaged != nil { self.checkEngagement(after: 0.1) }
        }
        pendingMove = move
        // A brief trip off the bar and back should count as one hover.
        DispatchQueue.main.asyncAfter(deadline: .now() + (side == nil ? 0.035 : 0.26), execute: move)
    }

    private func cancelPendingMove() {
        pendingMove?.cancel()
        pendingMove = nil
    }

    private func buttonDown() {
        cancelPendingMove()
        side = sideUnderPointer()
        if let side {
            if engaged == nil { windowsBeforeClick = Set(windowsBelowBar()) }
            engaged = side
        }
        refresh()
        // Menus and popovers need a moment to open or close.
        if engaged != nil { checkEngagement(after: 0.6) }
    }

    // MARK: Waiting for a menu or popover to close

    private func checkEngagement(after delay: Double) {
        // A click's longer wait must not be cut short by the pointer moving.
        if let pendingCheck, !pendingCheck.isCancelled, delay < 0.6 { return }
        pendingCheck?.cancel()
        let check = DispatchWorkItem { [weak self] in
            guard let self, self.engaged != nil else { return }
            self.pendingCheck = nil
            // While the pointer is in the menu bar, leaving it triggers the next check.
            guard self.sideUnderPointer() == nil else { return }
            if self.windowsBelowBar().contains(where: { !self.windowsBeforeClick.contains($0) }) {
                self.checkEngagement(after: 0.5)
            } else {
                self.endEngagement()
                self.side = nil
                self.refresh()
            }
        }
        pendingCheck = check
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: check)
    }

    private func endEngagement() {
        pendingCheck?.cancel()
        pendingCheck = nil
        engaged = nil
        windowsBeforeClick = []
    }

    /// Windows that could be a menu or popover hanging from the menu bar.
    private func windowsBelowBar() -> [Int] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]],
              let origin = NSScreen.screens.first?.frame.maxY else { return [] }
        let bars = NSScreen.screens.map(\.menuBar)
        return list.compactMap { window in
            guard let id = window[kCGWindowNumber] as? Int, let layer = window[kCGWindowLayer] as? Int,
                  let bounds = window[kCGWindowBounds] as? NSDictionary, let rect = CGRect(dictionaryRepresentation: bounds),
                  layer > 0 || rect.width < 700 else { return nil }
            // Starts at the menu bar or above it (menus include a wide shadow) and reaches below it.
            let top = origin - rect.minY, bottom = origin - rect.maxY
            return bars.contains { top > $0.minY - 40 && bottom < $0.minY - 20 && rect.midX >= $0.minX && rect.midX <= $0.maxX } ? id : nil
        }
    }

    // MARK: Observing the mouse

    private func setMonitor(_ mask: NSEvent.EventTypeMask) {
        guard mask != monitorMask else { return }
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitorMask = mask
        monitor = mask.isEmpty ? nil : NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
            guard let self else { return }
            if event.type == .mouseMoved { self.pointerChanged() } else { self.buttonDown() }
        }
    }

    private func ensureTap() -> Bool {
        if tap != nil { return true }
        let mask = CGEventMask(1 << CGEventType.leftMouseDown.rawValue | 1 << CGEventType.rightMouseDown.rawValue)
        tap = CGEvent.tapCreate(tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask,
            callback: { _, type, event, context in
                let controller = Unmanaged<BarController>.fromOpaque(context!).takeUnretainedValue()
                if type == .leftMouseDown || type == .rightMouseDown {
                    controller.stepAside()
                } else if type == .tapDisabledByTimeout, controller.tapWanted, let tap = controller.tap {
                    CGEvent.tapEnable(tap: tap, enable: true)
                }
                return Unmanaged.passUnretained(event)
            }, userInfo: Unmanaged.passUnretained(self).toOpaque())
        guard let tap else {
            log.error("event tap unavailable; skipping menu bar guard")
            return false
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
        CGEvent.tapEnable(tap: tap, enable: false)
        return true
    }

    /// Sees a button go down before any window does, only while the pointer is over a blocking strip.
    private func setTapEnabled(_ enabled: Bool) {
        tapWanted = enabled
        if enabled, !ensureTap() { return }
        if let tap, CGEvent.tapIsEnabled(tap: tap) != enabled { CGEvent.tapEnable(tap: tap, enable: enabled) }
    }

    private func stepAside() {
        strips.forEach { $0.ignoresMouseEvents = true }
        CATransaction.flush()
        // The click is held here until the window server has applied that, about one frame.
        let point = NSEvent.mouseLocation, ids = strips.map(\.windowNumber)
        for _ in 0..<40 where ids.contains(NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0)) {
            usleep(1000)
        }
        // The rest can wait until the click is on its way.
        DispatchQueue.main.async { self.buttonDown() }
    }

    // MARK: Geometry

    private static func split(of screen: NSScreen) -> CGFloat {
        screen.auxiliaryTopRightArea?.minX ?? screen.frame.midX
    }

    private func sideUnderPointer() -> Side? {
        let p = NSEvent.mouseLocation
        for screen in NSScreen.screens {
            let bar = screen.menuBar
            // The top edge counts as inside, the bottom edge is already outside the strip.
            if p.x >= bar.minX, p.x < bar.maxX, p.y > bar.minY, p.y <= bar.maxY {
                return p.x < Self.split(of: screen) ? .left : .right
            }
        }
        return nil
    }

    // MARK: Strips

    private func updateStrips(_ sides: Set<Side>) {
        let screens = NSScreen.screens
        if strips.count == screens.count * sides.count, Set(strips.map(\.side)) == sides { return }
        removeStrips()
        for screen in screens {
            let bar = screen.menuBar, split = Self.split(of: screen)
            for side in sides {
                let frame = side == .left
                    ? NSRect(x: bar.minX, y: bar.minY, width: split - bar.minX, height: bar.height)
                    : NSRect(x: split, y: bar.minY, width: bar.maxX - split, height: bar.height)
                let strip = Strip(side: side, frame: frame, controller: self)
                strip.orderFrontRegardless()
                strips.append(strip)
            }
        }
    }

    private func removeStrips() {
        strips.forEach { $0.orderOut(nil) }
        strips = []
    }

    @objc private func screensChanged() {
        guard config != nil else { return }
        cancelPendingMove()
        screenChangeWork?.cancel()
        endEngagement()
        removeStrips()
        setMonitor([])
        setTapEnabled(false)
        // Give the menu bar a moment to lay itself out on the new screen.
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.screenChangeWork = nil
            self.side = self.sideUnderPointer()
            self.refresh()
        }
        screenChangeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
    }

    @objc private func accessibilityChanged() {
        // The new permission is not readable at the moment of the notification.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.refresh() }
    }
}

/// An invisible window over one side of the menu bar.
private final class Strip: NSPanel {
    let side: Side

    init(side: Side, frame: NSRect, controller: BarController) {
        self.side = side
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        level = .statusBar
        isOpaque = false
        hasShadow = false
        backgroundColor = .clear
        ignoresMouseEvents = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        let view = StripView()
        view.controller = controller
        contentView = view
        view.addTrackingArea(NSTrackingArea(rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: view))
        setFrame(frame, display: false)
    }

    override func constrainFrameRect(_ rect: NSRect, to screen: NSScreen?) -> NSRect { rect }
}

private final class StripView: NSView {
    weak var controller: BarController?

    override func mouseEntered(with event: NSEvent) { controller?.pointerChanged() }
    override func mouseExited(with event: NSEvent) { controller?.pointerChanged() }
}

private extension NSScreen {
    var menuBar: NSRect {
        let height = max(safeAreaInsets.top + 1, frame.maxY - visibleFrame.maxY, NSStatusBar.system.thickness + 1)
        return NSRect(x: frame.minX, y: frame.maxY - height, width: frame.width, height: height)
    }
}
