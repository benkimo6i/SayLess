import AppKit

/// A borderless, transparent, always-on-top window that hosts one reference image.
final class OverlayWindow: NSWindow {
    let overlayView = OverlayView()

    init(center: NSPoint) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 420, height: 260),
                   styleMask: [.borderless], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isReleasedWhenClosed = false
        title = "Empty overlay"
        contentView = overlayView
        overlayView.center = center
        overlayView.updateWindowFrame()
        // macOS moves windows itself (e.g. off a display that was unplugged): keep `center` in step,
        // or the next drag or resize would jump back to the old spot.
        NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: self, queue: .main) { [weak self] _ in
            self?.overlayView.windowDidMove()
        }
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}
