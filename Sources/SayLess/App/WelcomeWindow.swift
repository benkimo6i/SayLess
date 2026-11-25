import AppKit

/// Shown once, on first launch: what SayLess does and where to find things.
final class WelcomeWindow: NSWindow {
    static let shared = WelcomeWindow()
    private static let shownKey = "welcome.shown"

    private let loginBox = NSButton(checkboxWithTitle: "Open SayLess when you log in", target: nil, action: nil)

    /// Shows the welcome window if this is the first launch.
    static func showIfFirstLaunch() {
        guard !UserDefaults.standard.bool(forKey: shownKey) else { return }
        UserDefaults.standard.set(true, forKey: shownKey)
        shared.show()
    }

    private init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 480, height: 400),
                   styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        titlebarAppearsTransparent = true
        titleVisibility = .hidden
        isReleasedWhenClosed = false
        isMovableByWindowBackground = true
        level = NSWindow.Level(rawValue: NSWindow.Level.sayLessToolbar.rawValue + 1)

        let icon = NSImageView(image: NSApp.applicationIconImage)
        icon.imageScaling = .scaleProportionallyUpOrDown
        let title = NSTextField(labelWithString: "Welcome to SayLess")
        title.font = .systemFont(ofSize: 22, weight: .bold)
        let subtitle = NSTextField(labelWithString: "Say less, do more.")
        subtitle.textColor = .secondaryLabelColor

        let rows = [
            row("pencil.tip.crop.circle", "Draw on anything",
                "Click Draw on the toolbar at the top of your screen, then point things out with arrows, boxes, labels and numbers."),
            row("camera.viewfinder", "Capture it",
                "Take a screenshot as usual (⇧⌘4 or ⇧⌘5) and your marks are in it. Press Done to use your mouse normally again."),
            row("list.number", "Copy your notes",
                "The list button on the toolbar copies your labels: marker captions as numbered steps, the rest as bullets. Paste them next to the screenshot."),
            row("photo.on.rectangle", "Pin reference images",
                "Choose Add Reference Image… from the menu bar icon. It floats above your windows; fade it to trace over."),
            row("keyboard", "Learn the shortcuts",
                "Press ? while drawing to see every shortcut. Everything else is in the menu bar icon."),
        ]

        loginBox.target = self
        loginBox.action = #selector(loginChanged)
        let start = NSButton(title: "Get Started", target: self, action: #selector(getStarted))
        start.bezelStyle = .rounded
        start.keyEquivalent = "\r"
        start.controlSize = .large
        let footer = NSStackView(views: [loginBox, NSView(), start])
        footer.distribution = .fill

        let header = NSStackView(views: [icon, title, subtitle])
        header.orientation = .vertical
        header.spacing = 6
        header.setCustomSpacing(12, after: icon)

        let list = NSStackView(views: rows)
        list.orientation = .vertical
        list.alignment = .leading
        list.spacing = 16

        let stack = NSStackView(views: [header, list, footer])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 24
        stack.edgeInsets = NSEdgeInsets(top: 36, left: 32, bottom: 20, right: 32)
        stack.translatesAutoresizingMaskIntoConstraints = false

        let content = NSView()
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            stack.widthAnchor.constraint(equalToConstant: 480),
            icon.widthAnchor.constraint(equalToConstant: 72),
            icon.heightAnchor.constraint(equalToConstant: 72),
            footer.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -64),
        ])
        contentView = content
        setContentSize(content.fittingSize)
    }

    private func row(_ symbol: String, _ heading: String, _ body: String) -> NSView {
        let image = NSImageView(image: NSImage(systemSymbolName: symbol, accessibilityDescription: nil) ?? NSImage())
        image.symbolConfiguration = .init(pointSize: 22, weight: .regular)
        image.contentTintColor = .systemRed
        image.translatesAutoresizingMaskIntoConstraints = false
        image.widthAnchor.constraint(equalToConstant: 32).isActive = true

        let h = NSTextField(labelWithString: heading)
        h.font = .systemFont(ofSize: 13, weight: .semibold)
        let b = NSTextField(wrappingLabelWithString: body)
        b.textColor = .secondaryLabelColor
        b.preferredMaxLayoutWidth = 360
        b.widthAnchor.constraint(equalToConstant: 360).isActive = true
        let text = NSStackView(views: [h, b])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 2

        let r = NSStackView(views: [image, text])
        r.alignment = .top
        r.spacing = 12
        return r
    }

    func show() {
        CanvasManager.shared.setDrawing(false)
        loginBox.state = Settings.launchAtLogin ? .on : .off
        center()
        NSApp.activate()
        makeKeyAndOrderFront(nil)
    }

    @objc private func loginChanged() {
        if Settings.setLaunchAtLogin(loginBox.state == .on) != nil { NSSound.beep() }
        loginBox.state = Settings.launchAtLogin ? .on : .off
    }

    @objc private func getStarted() { close() }
}
