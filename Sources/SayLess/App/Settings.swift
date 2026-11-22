import AppKit
import ServiceManagement

/// User preferences, stored in UserDefaults.
enum Settings {
    private static let defaults = UserDefaults.standard
    private static let globalShortcutKey = "settings.globalShortcut"
    private static let defaultColorKey = "settings.defaultColor"

    static var globalShortcutEnabled: Bool {
        get { defaults.bool(forKey: globalShortcutKey) }
        set { defaults.set(newValue, forKey: globalShortcutKey); GlobalShortcut.setEnabled(newValue) }
    }

    /// Index into RGBA.palette: the color each drawing session starts with.
    static var defaultColorIndex: Int {
        get { min(max(defaults.integer(forKey: defaultColorKey), 0), RGBA.palette.count - 1) }
        set { defaults.set(newValue, forKey: defaultColorKey) }
    }

    static var defaultColor: RGBA { RGBA.palette[defaultColorIndex] }

    static var launchAtLogin: Bool { SMAppService.mainApp.status == .enabled }

    /// Returns an error message if macOS refused.
    static func setLaunchAtLogin(_ on: Bool) -> String? {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    /// Applies saved settings at launch.
    static func apply() {
        GlobalShortcut.setEnabled(globalShortcutEnabled)
    }
}

/// A small settings window: launch at login, global shortcut, default color, toolbar position.
final class SettingsWindow: NSWindow {
    static let shared = SettingsWindow()

    private let loginBox = NSButton(checkboxWithTitle: "Open SayLess when you log in", target: nil, action: nil)
    private let shortcutBox = NSButton(checkboxWithTitle: "Start and finish drawing from any app with \(GlobalShortcut.display)",
                                       target: nil, action: nil)
    private let colorPopup = NSPopUpButton()
    private let note = NSTextField(wrappingLabelWithString: "")

    private init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 440, height: 200),
                   styleMask: [.titled, .closable], backing: .buffered, defer: false)
        title = "SayLess Settings"
        isReleasedWhenClosed = false
        level = NSWindow.Level(rawValue: NSWindow.Level.sayLessToolbar.rawValue + 1)

        loginBox.target = self
        loginBox.action = #selector(loginChanged)
        shortcutBox.target = self
        shortcutBox.action = #selector(shortcutChanged)
        let shortcutHint = hint("Off by default, since it could clash with another app's shortcut.")

        colorPopup.addItems(withTitles: RGBA.names)
        for (i, item) in colorPopup.itemArray.enumerated() { item.image = Self.dot(RGBA.palette[i].nsColor) }
        colorPopup.target = self
        colorPopup.action = #selector(colorChanged)
        let colorRow = NSStackView(views: [NSTextField(labelWithString: "Default color"), colorPopup])
        colorRow.spacing = 8

        let reset = NSButton(title: "Move Toolbar to Top Center", target: self, action: #selector(resetToolbar))
        reset.bezelStyle = .rounded

        note.textColor = .systemRed
        note.font = .systemFont(ofSize: 11)
        note.isHidden = true

        let stack = NSStackView(views: [loginBox, shortcutBox, shortcutHint, colorRow, reset, note])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.setCustomSpacing(2, after: shortcutBox)
        stack.setCustomSpacing(16, after: shortcutHint)
        stack.setCustomSpacing(16, after: colorRow)
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 24, bottom: 20, right: 24)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let content = NSView()
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            stack.widthAnchor.constraint(equalToConstant: 440),
            note.widthAnchor.constraint(lessThanOrEqualToConstant: 390),
        ])
        contentView = content
        setContentSize(content.fittingSize)
    }

    /// Small gray text, indented to line up with a checkbox title.
    private func hint(_ text: String) -> NSView {
        let t = NSTextField(labelWithString: text)
        t.font = .systemFont(ofSize: 11)
        t.textColor = .secondaryLabelColor
        let wrapper = NSStackView(views: [t])
        wrapper.edgeInsets = NSEdgeInsets(top: 0, left: 20, bottom: 0, right: 0)
        return wrapper
    }

    private static func dot(_ color: NSColor) -> NSImage {
        NSImage(size: NSSize(width: 12, height: 12), flipped: false) { r in
            color.setFill()
            NSBezierPath(ovalIn: r.insetBy(dx: 1, dy: 1)).fill()
            return true
        }
    }

    func show() {
        CanvasManager.shared.setDrawing(false)
        refresh()
        note.isHidden = true
        center()
        NSApp.activate()
        makeKeyAndOrderFront(nil)
    }

    private func refresh() {
        loginBox.state = Settings.launchAtLogin ? .on : .off
        shortcutBox.state = Settings.globalShortcutEnabled ? .on : .off
        colorPopup.selectItem(at: Settings.defaultColorIndex)
    }

    @objc private func loginChanged() {
        if let error = Settings.setLaunchAtLogin(loginBox.state == .on) {
            note.stringValue = "macOS didn't allow it: \(error) Try moving SayLess to your Applications folder first."
            note.isHidden = false
        } else {
            note.isHidden = true
        }
        refresh()
    }

    @objc private func shortcutChanged() {
        Settings.globalShortcutEnabled = shortcutBox.state == .on
        if shortcutBox.state == .on, !GlobalShortcut.isRegistered {
            note.stringValue = "\(GlobalShortcut.display) is already taken by another app."
            note.isHidden = false
        } else {
            note.isHidden = true
        }
    }

    @objc private func colorChanged() {
        Settings.defaultColorIndex = colorPopup.indexOfSelectedItem
        CanvasManager.shared.resetColorToDefault()
    }

    @objc private func resetToolbar() {
        AppController.shared.setToolbarVisible(true)
        AppController.shared.toolbar.resetPosition()
    }
}
