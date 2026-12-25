import AppKit

/// All displays share one set of status items. A spacer wider than half a display
/// is ignored there. Cross that threshold on every display in the same update
/// so macOS can fade the icons in place without sliding them into a smaller gap.
final class IconHider {
    private static let positionKey = "NSStatusItem Preferred Position "
    private var spacers: [NSStatusItem] = []
    private var position: Double?
    private var nextChange = DispatchTime.now()
    private var pendingChange: DispatchWorkItem?

    func reset() {
        cancelPendingChange()
        spacers.forEach(NSStatusBar.system.removeStatusItem)
        spacers.removeAll()
        position = nil
    }

    private func cancelPendingChange() {
        pendingChange?.cancel()
        pendingChange = nil
    }

    /// Reuse spacers from smaller displays. Each new display needs at most
    /// two more, even when it is much wider than the built-in screen.
    static func spacerLengths(for displays: [(width: CGFloat, notchArea: CGFloat?)]) -> [CGFloat] {
        let padding: CGFloat = 16
        var sizes: [CGFloat] = []
        for display in displays.sorted(by: { $0.width < $1.width }) {
            // macOS ignores items over half the display width, including padding.
            let limit = floor(display.width / 2) - 10
            guard limit > padding else { continue }
            // On displays without a notch the Apple menu and clock take up
            // more than the 20 pt left by two spacers at the limit.
            let span = display.notchArea ?? 2 * limit
            let remaining = span - sizes.reduce(0, +)
            guard remaining > 0 else { continue }
            if remaining <= limit {
                sizes.append(limit)
            } else {
                // Leave room for the system icons before the last spacer
                // overflows. Keep both new spacers the same size.
                let size = ceil((limit + remaining / 2) / 2)
                sizes += [size, size]
            }
        }
        return sizes.sorted(by: >).map { $0 - padding }
    }

    func setHidden(_ hidden: Bool) {
        cancelPendingChange()
        let screens = NSScreen.screens
        guard let widest = screens.map(\.frame.width).max() else { return }
        let lengths = Self.spacerLengths(for: screens.map { ($0.frame.width, $0.auxiliaryTopRightArea?.width) })
        let count = lengths.count
        let widths = hidden ? lengths : Array(repeating: ceil(widest / 2) + 10, count: count)
        let prefs = UserDefaults.standard
        let target = prefs.double(forKey: Self.positionKey + "MenuHover")

        if position != target || spacers.count != count {
            reset()
            guard hidden else { return }
            position = target
            // Without content AppKit defers the initial layout of a status item.
            let image = NSImage(size: NSSize(width: 1, height: 1), flipped: false) { _ in true }
            spacers = (0..<count).map { index in
                // Positions count from the right. Keep all spacers immediately
                // to the right of MenuHover, including after a Command-drag.
                let name = "Blank\(index)"
                prefs.set(target - 0.9 + Double(index) / 100, forKey: Self.positionKey + name)
                let item = NSStatusBar.system.statusItem(withLength: widths[index])
                item.autosaveName = name
                item.button?.image = image
                return item
            }
            nextChange = .now() + 0.3
            return
        }

        guard spacers.map(\.length) != widths else { return }
        // Reversing an unfinished layout can leave just one spacer on screen
        // for a frame. Keep only the latest request while macOS finishes.
        if DispatchTime.now() < nextChange {
            let change = DispatchWorkItem { [weak self] in
                self?.pendingChange = nil
                self?.setHidden(hidden)
            }
            pendingChange = change
            DispatchQueue.main.asyncAfter(deadline: nextChange, execute: change)
            return
        }
        nextChange = .now() + (hidden ? 0.3 : 0.45)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (item, width) in zip(spacers, widths) { item.length = width }
        CATransaction.commit()
    }
}
