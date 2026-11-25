import AppKit

/// A small message that fades in under the toolbar, e.g. "Copied 3 notes". It never takes clicks or focus.
final class ToastPanel: NSPanel {
    private let label = NSTextField(labelWithString: "")
    private var hide: DispatchWorkItem?

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 160, height: 30),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        level = .sayLessToolbar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        sharingType = .none  // like the toolbar: best effort to stay out of screenshots

        let pill = NSVisualEffectView()
        pill.appearance = NSAppearance(named: .darkAqua)
        pill.material = .hudWindow
        pill.state = .active
        pill.wantsLayer = true
        pill.layer?.cornerRadius = 15
        pill.layer?.masksToBounds = true
        label.font = .systemFont(ofSize: 13, weight: .semibold)
        label.textColor = .white
        label.alignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        pill.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: pill.centerXAnchor),
            label.centerYAnchor.constraint(equalTo: pill.centerYAnchor),
        ])
        contentView = pill
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// Shows `text` centered under `anchor` (or above it, if there's no room below) for about 1.5 seconds.
    private var generation = 0

    func show(_ text: String, below anchor: NSRect) {
        label.stringValue = text
        label.sizeToFit()
        let size = NSSize(width: ceil(label.frame.width) + 32, height: 30)
        var origin = NSPoint(x: (anchor.midX - size.width / 2).rounded(), y: anchor.minY - size.height - 8)
        let screen = NSScreen.screens.first { $0.frame.intersects(anchor) } ?? NSScreen.main
        if let visible = screen?.visibleFrame, origin.y < visible.minY { origin.y = anchor.maxY + 8 }
        setFrame(NSRect(origin: origin, size: size), display: true)

        hide?.cancel()
        generation += 1
        let shown = generation
        // A zero-length animation replaces a fade still running from the last toast, so it can't finish at 0.
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0
            animator().alphaValue = 1
        }
        orderFrontRegardless()
        let work = DispatchWorkItem { [weak self] in
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.3
                self?.animator().alphaValue = 0
            }, completionHandler: { [weak self] in
                // A newer toast may have been shown during the fade: leave it up.
                if let self, self.generation == shown { self.orderOut(nil) }
            })
        }
        hide = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }
}
