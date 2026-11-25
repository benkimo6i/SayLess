import AppKit

/// The always-available floating toolbar. It's a non-activating panel, so clicking it never steals focus
/// from the app you're working in. It remembers where you dragged it.
final class ToolbarPanel: NSPanel {
    private let bar = ToolbarView()
    private let toast = ToastPanel()
    private static let originKey = "toolbar.origin"

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 300, height: 44),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .sayLessToolbar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        hidesOnDeactivate = false
        isMovableByWindowBackground = true
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        becomesKeyOnlyIfNeeded = true
        isReleasedWhenClosed = false
        sharingType = .none  // best effort: keep the toolbar out of screenshots (honored on some macOS versions)
        contentView = bar
        bar.onSizeChange = { [weak self] in self?.fitToContent() }
        bar.refresh()
        fitToContent()
        restorePosition()
        NotificationCenter.default.addObserver(self, selector: #selector(didMove),
                                               name: NSWindow.didMoveNotification, object: self)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// Grow or shrink to the toolbar's content, keeping the left edge and top fixed (and staying on screen).
    func fitToContent() {
        bar.layoutSubtreeIfNeeded()
        let size = bar.fittingSize
        var f = frame
        let top = f.maxY
        f.size = size
        f.origin.y = top - size.height
        if let visible = (screen ?? NSScreen.main)?.visibleFrame, f.maxX > visible.maxX {
            f.origin.x = max(visible.minX, visible.maxX - f.width)
        }
        setFrame(f, display: true)
        invalidateShadow()
    }

    private func restorePosition() {
        if let saved = UserDefaults.standard.string(forKey: Self.originKey) {
            let p = NSPointFromString(saved)
            let probe = NSPoint(x: p.x + 20, y: p.y + 20)
            if NSScreen.screens.contains(where: { $0.visibleFrame.contains(probe) }) {
                setFrameOrigin(p)
                return
            }
        }
        resetPosition()
    }

    /// Top center of the main display, just under the menu bar.
    func resetPosition() {
        let visible = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        setFrameOrigin(NSPoint(x: visible.midX - frame.width / 2, y: visible.maxY - frame.height - 12))
    }

    /// "Copied 3 notes": the button turns into a checkmark and a toast confirms.
    func showCopied(count: Int) {
        if count > 0 { bar.flashCopied() }
        // Under the toolbar, or at the top of the main display when the toolbar is hidden (copied from the menu).
        let visible = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        let anchor = isVisible ? frame : NSRect(x: visible.midX, y: visible.maxY - 4, width: 0, height: 0)
        toast.show(count == 0 ? "No notes to copy" : count == 1 ? "Copied 1 note" : "Copied \(count) notes", below: anchor)
    }

    @objc private func didMove() {
        UserDefaults.standard.set(NSStringFromPoint(frame.origin), forKey: Self.originKey)
    }
}
