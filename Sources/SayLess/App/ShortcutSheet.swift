import AppKit

/// A one-card cheat sheet of every shortcut. Open it from the menu bar, or press ? while drawing.
/// Esc, ?, or a click closes it. It stays out of screenshots like the toolbar.
final class ShortcutSheet: NSPanel {
    static let shared = ShortcutSheet()

    private typealias Row = (keys: String, action: String)
    private typealias Section = (title: String, rows: [Row])

    private static let columns: [[Section]] = [
        [
            ("Tools (while drawing)", [
                ("A", "Arrow: click the tip, drag out the tail"),
                ("L", "Line"),
                ("R", "Rectangle"),
                ("O", "Ellipse"),
                ("P", "Pen"),
                ("H", "Highlighter"),
                ("T", "Text"),
                ("N", "Numbered marker"),
                ("E", "Eraser: rubs out lines and shapes, removes text and markers"),
                ("1  2  3", "Red · yellow · blue"),
                ("⇧ drag", "45° lines, squares, circles, straight strokes"),
            ]),
            ("Capture (macOS)", [
                ("⌃⇧⌘4", "Copy an area: paste into Slack, Claude…"),
                ("⇧⌘4", "Save an area to the desktop"),
                ("⇧⌘5", "Screenshot and recording options"),
            ]),
        ],
        [
            ("Editing (while drawing)", [
                ("Click", "Select a mark"),
                ("Drag", "Move the selection, or draw a new mark"),
                ("Drag handle", "Reshape"),
                ("Return", "Label the selection (or double-click)"),
                ("⇧Return", "New line in a label"),
                ("Delete", "Delete the selection"),
                ("← → ↑ ↓", "Nudge (⇧ for 10pt)"),
                ("⌘C  ⌘V", "Copy · paste the selection"),
                ("⌘D", "Duplicate the selection"),
                ("⇧⌘C", "Copy every label: marker steps, then bullets"),
                ("⌘Z  ⇧⌘Z", "Undo · redo"),
                ("Esc", "Cancel · deselect · finish drawing"),
                ("?", "Show or hide this sheet"),
            ]),
        ],
        [
            ("Reference images (click one first)", [
                ("Drag  ← → ↑ ↓", "Move (⇧ for 10pt)"),
                ("1 … 9  0", "Opacity 10–100%"),
                ("⌘↑  ⌘↓", "Opacity ±5%"),
                ("=  −", "Scale (⇧ faster), or pinch / ⌘-scroll"),
                ("[  ]", "Rotate (⇧ for 15°), or twist"),
                ("H  V", "Flip horizontally · vertically"),
                ("G  E", "Grayscale · edges only"),
                ("R", "Reset size and rotation"),
                ("L", "Lock all images in place"),
                ("Delete", "Close the image"),
                ("⌘V  ⌘O", "Paste · open an image"),
            ]),
        ],
    ]

    private init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = NSWindow.Level(rawValue: NSWindow.Level.sayLessToolbar.rawValue + 1)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        sharingType = .none

        let effect = NSVisualEffectView()
        effect.appearance = NSAppearance(named: .darkAqua)
        effect.material = .hudWindow
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = 14
        effect.layer?.masksToBounds = true

        let title = NSTextField(labelWithString: "SayLess shortcuts")
        title.font = .systemFont(ofSize: 15, weight: .bold)
        title.textColor = .white
        let hint = NSTextField(labelWithString: "Esc or ? to close")
        hint.font = .systemFont(ofSize: 11)
        hint.textColor = .tertiaryLabelColor
        let header = NSStackView(views: [title, NSView(), hint])
        header.orientation = .horizontal

        let columnViews = Self.columns.map { sections -> NSView in
            // A flexible spacer at the bottom keeps shorter columns packed at the top.
            let spacer = NSView()
            spacer.setContentHuggingPriority(.init(1), for: .vertical)
            let v = NSStackView(views: sections.map(Self.sectionView) + [spacer])
            v.orientation = .vertical
            v.alignment = .leading
            v.spacing = 18
            return v
        }
        let body = NSStackView(views: columnViews)
        body.orientation = .horizontal
        body.alignment = .top
        body.spacing = 32

        let content = NSStackView(views: [header, body])
        content.orientation = .vertical
        content.alignment = .leading
        content.spacing = 16
        content.edgeInsets = NSEdgeInsets(top: 18, left: 22, bottom: 22, right: 22)
        content.translatesAutoresizingMaskIntoConstraints = false
        header.widthAnchor.constraint(equalTo: body.widthAnchor).isActive = true

        effect.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: effect.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: effect.trailingAnchor),
            content.topAnchor.constraint(equalTo: effect.topAnchor),
            content.bottomAnchor.constraint(equalTo: effect.bottomAnchor),
        ])
        contentView = effect
        setContentSize(effect.fittingSize)
    }

    private static func sectionView(_ section: Section) -> NSView {
        let title = NSTextField(labelWithString: section.title.uppercased())
        title.font = .systemFont(ofSize: 10.5, weight: .semibold)
        title.textColor = .secondaryLabelColor

        let grid = NSGridView(views: section.rows.map { row -> [NSView] in
            let action = NSTextField(labelWithString: row.action)
            action.font = .systemFont(ofSize: 12.5)
            action.textColor = .labelColor
            return [KeyCaps(row.keys), action]
        })
        grid.rowSpacing = 6
        grid.columnSpacing = 10
        grid.column(at: 0).xPlacement = .trailing
        grid.rowAlignment = .firstBaseline
        grid.setContentHuggingPriority(.required, for: .vertical)

        let v = NSStackView(views: [title, grid])
        v.orientation = .vertical
        v.alignment = .leading
        v.spacing = 8
        v.setHuggingPriority(.required, for: .vertical)
        return v
    }

    override var canBecomeKey: Bool { true }  // so Esc works when opened from the menu

    func toggle() { isVisible ? close() : show() }

    func show() {
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        if let f = screen?.visibleFrame {
            setFrameOrigin(NSPoint(x: f.midX - frame.width / 2, y: f.midY - frame.height / 2))
        }
        orderFrontRegardless()
    }

    override func cancelOperation(_ sender: Any?) { close() }
    override func mouseDown(with event: NSEvent) { close() }

    override func keyDown(with event: NSEvent) {
        if event.characters == "?" || event.keyCode == 53 { close() } else { super.keyDown(with: event) }
    }
}

/// Keys drawn as little caps: "⌘Z  ⇧⌘Z" becomes two caps; mouse actions ("Click", "Drag") stay plain text.
private final class KeyCaps: NSStackView {
    init(_ keys: String) {
        super.init(frame: .zero)
        orientation = .horizontal
        spacing = 4
        for part in keys.components(separatedBy: "  ") {
            let isWord = part.localizedCaseInsensitiveContains("click") || part.localizedCaseInsensitiveContains("drag")
            let label = NSTextField(labelWithString: part)
            label.font = isWord ? .systemFont(ofSize: 12, weight: .medium) : .systemFont(ofSize: 12, weight: .semibold)
            label.textColor = isWord ? .secondaryLabelColor : .white
            if isWord {
                addArrangedSubview(label)
                continue
            }
            let cap = NSView()
            cap.wantsLayer = true
            cap.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.14).cgColor
            cap.layer?.cornerRadius = 5
            label.translatesAutoresizingMaskIntoConstraints = false
            cap.addSubview(label)
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: cap.leadingAnchor, constant: 6),
                label.trailingAnchor.constraint(equalTo: cap.trailingAnchor, constant: -6),
                label.topAnchor.constraint(equalTo: cap.topAnchor, constant: 2),
                label.bottomAnchor.constraint(equalTo: cap.bottomAnchor, constant: -2),
                cap.widthAnchor.constraint(greaterThanOrEqualToConstant: 22),
            ])
            addArrangedSubview(cap)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    override var firstBaselineOffsetFromTop: CGFloat {
        arrangedSubviews.first.map { v in
            (v.subviews.first ?? v).firstBaselineOffsetFromTop + (v.subviews.isEmpty ? 0 : 2)
        } ?? 0
    }
}
