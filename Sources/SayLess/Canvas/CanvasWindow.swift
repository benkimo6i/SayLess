import AppKit

extension NSWindow.Level {
    /// Reference overlays use `.floating`; annotations draw above them, and the toolbar above everything.
    static let sayLessCanvas = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
    static let sayLessToolbar = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 2)
}

/// A transparent, borderless window covering one display. It ignores the mouse except in draw mode.
final class CanvasWindow: NSWindow {
    let canvasView: CanvasView

    init(screen: NSScreen) {
        canvasView = CanvasView(frame: NSRect(origin: .zero, size: screen.frame.size))
        super.init(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        setFrame(screen.frame, display: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .sayLessCanvas
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isReleasedWhenClosed = false
        ignoresMouseEvents = true
        contentView = canvasView
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}
