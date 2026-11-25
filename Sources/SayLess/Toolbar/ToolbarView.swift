import AppKit

/// Toolbar contents. Collapsed (work mode): Draw · undo/redo · show/hide · clear · overlay controls.
/// Expanded (draw mode) adds tools and colors. Colors recolor the selection, or set the next annotation's color.
final class ToolbarView: NSVisualEffectView {
    var onSizeChange: (() -> Void)?

    private let stack = NSStackView()
    private var drawOnly: [NSView] = []
    private let drawButton = NSButton()
    private var toolButtons: [Tool: NSButton] = [:]
    private var swatches: [SwatchView] = []
    private var customColorView: CustomColorView!
    private var undoButton: NSButton!
    private var redoButton: NSButton!
    private var eyeButton: NSButton!
    private var clearButton: NSButton!
    private var copyNotesButton: NSButton!
    private var copyNotesReset: DispatchWorkItem?
    private var clickThroughButton: NSButton!
    private var lockButton: NSButton!
    private var lastDrawing: Bool?

    private var manager: CanvasManager { .shared }

    init() {
        super.init(frame: .zero)
        appearance = NSAppearance(named: .darkAqua)
        material = .hudWindow
        blendingMode = .behindWindow
        state = .active
        maskImage = Self.roundedMask(radius: 12)

        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 2
        stack.edgeInsets = NSEdgeInsets(top: 6, left: 6, bottom: 6, right: 8)
        stack.detachesHiddenViews = true
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])

        build()
        registerForDraggedTypes([.fileURL, .png, .tiff])
        NotificationCenter.default.addObserver(self, selector: #selector(stateChanged),
                                               name: .sayLessStateChanged, object: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    // MARK: - Building

    private func build() {
        let handle = DragHandleView(image: Self.symbol("line.3.horizontal", size: 11))
        handle.contentTintColor = .tertiaryLabelColor
        handle.toolTip = "Drag to move the toolbar"
        handle.widthAnchor.constraint(equalToConstant: 16).isActive = true
        add(handle)

        drawButton.isBordered = false
        drawButton.wantsLayer = true
        drawButton.layer?.cornerRadius = 8
        drawButton.imagePosition = .imageLeading
        drawButton.imageHugsTitle = true
        drawButton.font = .systemFont(ofSize: 13, weight: .semibold)
        drawButton.target = self
        drawButton.action = #selector(toggleDraw)
        drawButton.translatesAutoresizingMaskIntoConstraints = false
        drawButton.widthAnchor.constraint(equalToConstant: 78).isActive = true
        drawButton.heightAnchor.constraint(equalToConstant: 30).isActive = true
        add(drawButton)

        addSeparator(drawOnly: true)
        for (i, tool) in Tool.allCases.enumerated() {
            let b = iconButton(tool.symbol, tool.hint, #selector(toolClicked(_:)))
            b.tag = i
            toolButtons[tool] = b
            add(b, drawOnly: true)
        }

        addSeparator(drawOnly: true)
        for (i, color) in RGBA.palette.enumerated() {
            let s = SwatchView(color: color) { [weak self] in self?.manager.pickColor(color) }
            s.toolTip = "\(RGBA.names[i]) (\(i + 1))"
            swatches.append(s)
            add(s, drawOnly: true)
        }
        customColorView = CustomColorView { [weak self] in self?.openColorPanel() }
        customColorView.toolTip = "Custom color…"
        add(customColorView, drawOnly: true)

        addSeparator(drawOnly: false)
        undoButton = iconButton("arrow.uturn.backward", "Undo (⌘Z)", #selector(undo))
        redoButton = iconButton("arrow.uturn.forward", "Redo (⇧⌘Z)", #selector(redo))
        eyeButton = iconButton("eye", "Hide annotations", #selector(toggleVisible))
        clearButton = iconButton("trash", "Clear all annotations (undo with ⌘Z)", #selector(clear))
        copyNotesButton = iconButton("list.number", "Copy notes: marker steps, then bullets (⇧⌘C)", #selector(copyNotes))
        [undoButton, redoButton, eyeButton, clearButton, copyNotesButton].forEach { add($0) }

        addSeparator(drawOnly: false)
        let image = iconButton("photo.badge.plus", "Add a reference image (or drop one on the toolbar)", #selector(addImage))
        clickThroughButton = iconButton("cursorarrow.rays", "Reference images: click-through", #selector(toggleClickThrough))
        lockButton = iconButton("lock", "Reference images: lock in place", #selector(toggleLock))
        [image, clickThroughButton, lockButton].forEach { add($0) }
    }

    private func add(_ v: NSView, drawOnly: Bool = false) {
        stack.addArrangedSubview(v)
        if drawOnly { self.drawOnly.append(v) }
    }

    private func addSeparator(drawOnly: Bool) {
        add(DividerView(), drawOnly: drawOnly)
    }

    private func iconButton(_ symbol: String, _ tip: String, _ action: Selector) -> NSButton {
        let b = NSButton(image: Self.symbol(symbol, size: 15), target: self, action: action)
        b.isBordered = false
        b.toolTip = tip
        b.setAccessibilityLabel(tip)
        b.wantsLayer = true
        b.layer?.cornerRadius = 7
        b.contentTintColor = .labelColor
        b.translatesAutoresizingMaskIntoConstraints = false
        b.widthAnchor.constraint(equalToConstant: 30).isActive = true
        b.heightAnchor.constraint(equalToConstant: 30).isActive = true
        return b
    }

    private func setSelected(_ b: NSButton, _ on: Bool) {
        b.layer?.backgroundColor = on ? NSColor.controlAccentColor.cgColor : nil
        b.contentTintColor = on ? .white : .labelColor
    }

    static func symbol(_ name: String, size: CGFloat) -> NSImage {
        let config = NSImage.SymbolConfiguration(pointSize: size, weight: .medium)
        let img = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config)
        return img ?? NSImage(size: NSSize(width: size, height: size))
    }

    private static func roundedMask(radius r: CGFloat) -> NSImage {
        let edge = 2 * r + 1
        let img = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: r, yRadius: r).fill()
            return true
        }
        img.capInsets = NSEdgeInsets(top: r, left: r, bottom: r, right: r)
        img.resizingMode = .stretch
        return img
    }

    // MARK: - State

    @objc private func stateChanged() { refresh() }

    func refresh() {
        let drawing = manager.isDrawing
        drawOnly.forEach { $0.isHidden = !drawing }

        drawButton.title = drawing ? "Done" : "Draw"
        drawButton.image = Self.symbol(drawing ? "checkmark" : "pencil.tip", size: 13)
        drawButton.toolTip = drawing ? "Finish drawing (Esc). Your apps get the mouse back. Press ? for all shortcuts." : "Draw on the screen"
        drawButton.layer?.backgroundColor = (drawing ? NSColor.controlAccentColor : NSColor.white.withAlphaComponent(0.12)).cgColor
        drawButton.contentTintColor = .white
        drawButton.attributedTitle = NSAttributedString(string: drawButton.title, attributes: [
            .foregroundColor: NSColor.white, .font: NSFont.systemFont(ofSize: 13, weight: .semibold),
        ])

        for (tool, b) in toolButtons { setSelected(b, tool == manager.tool) }
        let current = manager.effectiveColor
        let paletteIndex = RGBA.palette.firstIndex(of: current)
        for (i, s) in swatches.enumerated() { s.isSelected = i == paletteIndex }
        customColorView.isSelected = paletteIndex == nil
        customColorView.customColor = paletteIndex == nil ? current.nsColor : nil
        if !drawing, NSColorPanel.sharedColorPanelExists, NSColorPanel.shared.isVisible {
            NSColorPanel.shared.orderOut(nil)
        }

        undoButton.isEnabled = manager.store.canUndo
        redoButton.isEnabled = manager.store.canRedo
        clearButton.isEnabled = !manager.store.annotations.isEmpty
        eyeButton.image = Self.symbol(manager.annotationsVisible ? "eye" : "eye.slash", size: 15)
        eyeButton.toolTip = manager.annotationsVisible ? "Hide annotations" : "Show annotations"

        let app = AppController.shared
        let hasOverlays = !app.overlays.isEmpty
        clickThroughButton.isEnabled = hasOverlays
        lockButton.isEnabled = hasOverlays
        setSelected(clickThroughButton, hasOverlays && app.clickThrough)
        setSelected(lockButton, hasOverlays && app.locked)
        lockButton.image = Self.symbol(app.locked ? "lock.fill" : "lock", size: 15)

        if lastDrawing != drawing {
            lastDrawing = drawing
            onSizeChange?()
        }
    }

    // MARK: - Actions

    @objc private func toggleDraw() { manager.toggleDrawing() }
    @objc private func toolClicked(_ b: NSButton) { manager.tool = Tool.allCases[b.tag] }
    @objc private func undo() { manager.undo() }
    @objc private func redo() { manager.redo() }
    @objc private func clear() { manager.clear() }
    @objc private func copyNotes() { AppController.shared.copyNotes() }

    /// The copy button briefly turns into a checkmark.
    func flashCopied() {
        copyNotesReset?.cancel()
        copyNotesButton.image = Self.symbol("checkmark", size: 15)
        copyNotesButton.contentTintColor = .systemGreen
        let work = DispatchWorkItem { [weak self] in
            self?.copyNotesButton.image = Self.symbol("list.number", size: 15)
            self?.copyNotesButton.contentTintColor = .labelColor
        }
        copyNotesReset = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }
    @objc private func toggleVisible() { manager.setAnnotationsVisible(!manager.annotationsVisible) }

    private func openColorPanel() {
        let panel = NSColorPanel.shared
        panel.setTarget(nil)
        panel.showsAlpha = false
        panel.isContinuous = false  // one recolor (one undo step) per pick, not one per pixel of dragging
        panel.color = manager.effectiveColor.nsColor
        panel.setTarget(self)
        panel.setAction(#selector(colorPanelChanged(_:)))
        // Above the drawing layer, so it stays clickable in draw mode.
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.sayLessToolbar.rawValue + 1)
        panel.orderFrontRegardless()
    }

    @objc private func colorPanelChanged(_ panel: NSColorPanel) {
        // Only real picks: a hidden panel can still be poked by other code (e.g. a text view syncing its color).
        guard panel.isVisible, let c = RGBA(panel.color) else { return }
        manager.pickColor(c)
    }

    @objc private func addImage() {
        manager.setDrawing(false)
        let app = AppController.shared
        app.openImagePanel(target: app.overlays.first { !$0.overlayView.hasImage })
    }

    @objc private func toggleClickThrough() {
        AppController.shared.setClickThrough(!AppController.shared.clickThrough)
    }

    @objc private func toggleLock() {
        AppController.shared.setLocked(!AppController.shared.locked)
    }

    // MARK: - Drop an image on the toolbar to open it as a reference overlay

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        NSImage.canInit(with: sender.draggingPasteboard) ? .copy : []
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        manager.setDrawing(false)
        return AppController.shared.openImages(from: sender.draggingPasteboard, target: nil)
    }
}

// MARK: - Small controls

/// The ≡ grip. Image views swallow clicks, so it moves the toolbar itself.
final class DragHandleView: NSImageView {
    override var mouseDownCanMoveWindow: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
}

/// A thin vertical line, centered in a button-height box so it lines up with the icons.
final class DividerView: NSView {
    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 11, height: 30))
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: 11).isActive = true
        heightAnchor.constraint(equalToConstant: 30).isActive = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override var mouseDownCanMoveWindow: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.white.withAlphaComponent(0.18).setFill()
        let scale = window?.backingScaleFactor ?? 2
        let x = (floor(bounds.midX * scale) / scale)
        NSRect(x: x, y: bounds.midY - 10, width: 1, height: 20).fill()
    }
}

/// A custom-drawn control that fires on click and never drags the toolbar.
class ClickableView: NSView {
    private let onClick: () -> Void
    var isSelected = false { didSet { needsDisplay = true } }

    init(size: NSSize, onClick: @escaping () -> Void) {
        self.onClick = onClick
        super.init(frame: NSRect(origin: .zero, size: size))
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: size.width).isActive = true
        heightAnchor.constraint(equalToConstant: size.height).isActive = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onClick() }
    }
}

final class SwatchView: ClickableView {
    let color: RGBA

    init(color: RGBA, onClick: @escaping () -> Void) {
        self.color = color
        super.init(size: NSSize(width: 24, height: 30), onClick: onClick)
        setAccessibilityRole(.button)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        let c = NSPoint(x: bounds.midX, y: bounds.midY)
        if isSelected {
            let ring = NSBezierPath(ovalIn: NSRect(x: c.x - 10.5, y: c.y - 10.5, width: 21, height: 21))
            ring.lineWidth = 2
            NSColor.white.setStroke()
            ring.stroke()
        }
        let dot = NSBezierPath(ovalIn: NSRect(x: c.x - 7.5, y: c.y - 7.5, width: 15, height: 15))
        color.nsColor.setFill()
        dot.fill()
        NSColor.black.withAlphaComponent(0.35).setStroke()
        dot.lineWidth = 0.5
        dot.stroke()
    }
}

/// A rainbow ring that opens the color panel; shows the custom color in its center once one is chosen.
final class CustomColorView: ClickableView {
    var customColor: NSColor? { didSet { needsDisplay = true } }

    init(onClick: @escaping () -> Void) {
        super.init(size: NSSize(width: 24, height: 30), onClick: onClick)
        setAccessibilityRole(.button)
        setAccessibilityLabel("Custom color")
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        let c = NSPoint(x: bounds.midX, y: bounds.midY)
        if isSelected {
            let ring = NSBezierPath(ovalIn: NSRect(x: c.x - 10.5, y: c.y - 10.5, width: 21, height: 21))
            ring.lineWidth = 2
            NSColor.white.setStroke()
            ring.stroke()
        }
        let segments = 12
        for i in 0..<segments {
            let arc = NSBezierPath()
            let a0 = CGFloat(i) * 360 / CGFloat(segments)
            arc.appendArc(withCenter: c, radius: 6, startAngle: a0, endAngle: a0 + 360 / CGFloat(segments) + 1)
            arc.lineWidth = 3
            NSColor(calibratedHue: CGFloat(i) / CGFloat(segments), saturation: 0.85, brightness: 1, alpha: 1).setStroke()
            arc.stroke()
        }
        if let customColor {
            customColor.setFill()
            NSBezierPath(ovalIn: NSRect(x: c.x - 3.5, y: c.y - 3.5, width: 7, height: 7)).fill()
        }
    }
}

extension RGBA {
    init?(_ color: NSColor) {
        guard let c = color.usingColorSpace(.sRGB) else { return nil }
        self.init(r: Double(c.redComponent), g: Double(c.greenComponent), b: Double(c.blueComponent), a: Double(c.alphaComponent))
    }

    var nsColor: NSColor {
        NSColor(srgbRed: CGFloat(r), green: CGFloat(g), blue: CGFloat(b), alpha: CGFloat(a))
    }
}
