import AppKit
import CoreImage

/// Draws the (transformed, filtered) image and handles all input for one overlay.
final class OverlayView: NSView {
    // Image state
    private(set) var original: CGImage?
    private var displayImage: CGImage?
    private var baseSize = NSSize(width: 420, height: 260)  // size in points at scale 1
    private var fitScale: CGFloat = 1
    var name = "Empty overlay"
    /// Stable identity for saving (its image is stored as <id>.png).
    var overlayID = UUID()

    // Transform state
    var center = NSPoint.zero          // window center in screen coordinates (source of truth)
    private var scale: CGFloat = 1
    private var rotation: CGFloat = 0  // degrees, clockwise positive
    private var flipH = false
    private var flipV = false

    // Appearance state
    private(set) var opacity: CGFloat = 0.5
    private var grayscale = false
    private var edges = false

    // Indicators
    private let hud = NSView()
    private let hudLabel = NSTextField(labelWithString: "")
    private let border = NSView()
    private var hudHide: DispatchWorkItem?

    // Opacity slider, shown while the mouse is over the image
    private let opacityBar = NSView()
    private let opacitySlider = NSSlider(value: 0.5, minValue: 0.05, maxValue: 1, target: nil, action: nil)
    private let opacityLabel = NSTextField(labelWithString: "50%")
    private var opacityBarHide: DispatchWorkItem?
    private var opacityIcon: NSImageView?
    private let closeButton = FirstClickButton()

    private var dragStartMouse = NSPoint.zero
    private var dragStartCenter = NSPoint.zero

    private static let ciContext = CIContext()

    var hasImage: Bool { original != nil }
    private var locked: Bool { AppController.shared.locked }

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 420, height: 260))
        wantsLayer = true
        registerForDraggedTypes([.fileURL, .png, .tiff])

        border.wantsLayer = true
        border.layer?.borderWidth = 3
        border.alphaValue = 0
        border.autoresizingMask = [.width, .height]
        border.frame = bounds
        addSubview(border)

        hud.wantsLayer = true
        hud.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.75).cgColor
        hud.layer?.cornerRadius = 7
        hud.alphaValue = 0
        hudLabel.font = .monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
        hudLabel.textColor = .white
        hud.addSubview(hudLabel)
        addSubview(hud)
        buildOpacityBar()
    }

    required init?(coder: NSCoder) { fatalError() }

    // Subviews never steal clicks, except the opacity slider while it's showing.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let p = convert(point, from: superview)
        guard bounds.contains(p) else { return nil }
        if !opacityBar.isHidden, opacityBar.alphaValue > 0, opacityBar.frame.contains(p) {
            return super.hitTest(point)
        }
        return self
    }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: - Image loading & filtering

    func setImage(_ image: NSImage, name: String) {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        original = cg
        overlayID = UUID()
        self.name = name
        window?.title = name
        // NSImage.size respects DPI (e.g. Retina screenshots come in at point size).
        var size = image.size
        if size.width < 1 || size.height < 1 { size = NSSize(width: cg.width, height: cg.height) }
        baseSize = size
        let screen = (window?.screen ?? NSScreen.main)?.visibleFrame.size ?? NSSize(width: 1440, height: 900)
        fitScale = min(1, screen.width * 0.8 / size.width, screen.height * 0.8 / size.height)
        scale = fitScale
        rotation = 0
        flipH = false
        flipV = false
        refilter()
        updateWindowFrame()
        showHUD("\(name) — \(Int(round(scale * 100)))%")
    }

    private func refilter() {
        stateDidChange()
        guard let original else { displayImage = nil; return }
        if !grayscale && !edges { displayImage = original; needsDisplay = true; return }

        let input = CIImage(cgImage: original)
        let extent = input.extent
        var out = input.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0])

        if edges {
            // Soften noise, detect edges, then use edge strength as a mask for a solid line color
            // so everything that isn't an edge becomes transparent.
            let softened = out.clampedToExtent().applyingGaussianBlur(sigma: 1.0).cropped(to: extent)
            let edgeMap = softened
                .applyingFilter("CIEdges", parameters: [kCIInputIntensityKey: 6.0])
                .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0])
                .applyingFilter("CIGammaAdjust", parameters: ["inputPower": 0.6])
            let lineColor = CIImage(color: CIColor(red: 1, green: 0.15, blue: 0.35)).cropped(to: extent)
            let clear = CIImage(color: .clear).cropped(to: extent)
            out = lineColor.applyingFilter("CIBlendWithMask", parameters: [
                kCIInputBackgroundImageKey: clear,
                kCIInputMaskImageKey: edgeMap,
            ])
        }
        displayImage = Self.ciContext.createCGImage(out, from: extent)
        needsDisplay = true
    }

    // MARK: - Geometry

    /// Sizes the window to the rotated image's bounding box, centered on `center`.
    func updateWindowFrame() {
        guard let window else { return }
        let size: NSSize
        if hasImage {
            let r = rotation * .pi / 180
            let w = baseSize.width * scale, h = baseSize.height * scale
            size = NSSize(width: max(1, abs(w * cos(r)) + abs(h * sin(r))),
                          height: max(1, abs(w * sin(r)) + abs(h * cos(r))))
        } else {
            size = baseSize
        }
        window.setFrame(NSRect(x: center.x - size.width / 2, y: center.y - size.height / 2,
                               width: size.width, height: size.height), display: true)
        needsDisplay = true
        stateDidChange()
    }

    /// Anything worth remembering changed (position, size, opacity, filters…).
    private func stateDidChange() {
        if hasImage { AppController.shared.scheduleOverlaySave() }
    }

    /// The window was moved, by us or by macOS: follow it.
    func windowDidMove() {
        guard let f = window?.frame else { return }
        let c = NSPoint(x: f.midX, y: f.midY)
        // Our own setFrame rounds to whole points; only a real move (more than rounding) changes `center`.
        guard abs(c.x - center.x) > 1 || abs(c.y - center.y) > 1 else { return }
        center = c
        stateDidChange()
    }

    /// Moves the image to the middle of the main display if no display shows a usable part of it.
    func bringOnScreenIfLost() {
        guard let frame = window?.frame else { return }
        let visible = NSScreen.screens.contains { s in
            let i = s.visibleFrame.intersection(frame)
            return !i.isNull && i.width >= 60 && i.height >= 60
        }
        guard !visible, let main = NSScreen.main ?? NSScreen.screens.first else { return }
        center = NSPoint(x: main.visibleFrame.midX, y: main.visibleFrame.midY)
        updateWindowFrame()
    }

    private func setScale(_ s: CGFloat) {
        guard hasImage, !locked else { return lockedNotice() }
        let minScale = 20 / max(baseSize.width, baseSize.height)
        scale = min(max(s, minScale), 20)
        updateWindowFrame()
        showHUD("Scale \(String(format: "%.1f", scale * 100))%")
    }

    private func setRotation(_ deg: CGFloat) {
        guard hasImage, !locked else { return lockedNotice() }
        rotation = deg.truncatingRemainder(dividingBy: 360)
        updateWindowFrame()
        showHUD("Rotation \(String(format: "%.1f", rotation))°")
    }

    private func nudge(_ dx: CGFloat, _ dy: CGFloat) {
        guard !locked else { return lockedNotice() }
        center.x += dx
        center.y += dy
        updateWindowFrame()
    }

    private func reset() {
        guard hasImage, !locked else { return lockedNotice() }
        scale = fitScale
        rotation = 0
        flipH = false
        flipV = false
        updateWindowFrame()
        showHUD("Reset")
    }

    // MARK: - Appearance

    func setOpacity(_ value: CGFloat, showingHUD: Bool = true) {
        opacity = min(max((value * 20).rounded() / 20, 0.05), 1)
        needsDisplay = true
        opacitySlider.doubleValue = Double(opacity)
        opacityLabel.stringValue = "\(Int(round(opacity * 100)))%"
        stateDidChange()
        if showingHUD { showHUD("Opacity \(Int(round(opacity * 100)))%") }
    }

    // MARK: - Opacity slider (appears on hover)

    private func buildOpacityBar() {
        opacityBar.wantsLayer = true
        opacityBar.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.72).cgColor
        opacityBar.layer?.cornerRadius = 9
        opacityBar.appearance = NSAppearance(named: .darkAqua)
        opacityBar.alphaValue = 0
        opacityBar.isHidden = true

        let icon = NSImageView(image: NSImage(systemSymbolName: "circle.lefthalf.filled",
                                              accessibilityDescription: "Opacity") ?? NSImage())
        icon.contentTintColor = .white
        opacityIcon = icon
        opacityBar.addSubview(icon)

        opacitySlider.controlSize = .small
        opacitySlider.target = self
        opacitySlider.action = #selector(opacitySliderChanged)
        opacitySlider.toolTip = "Opacity of this image"
        opacitySlider.setAccessibilityLabel("Opacity")
        opacityBar.addSubview(opacitySlider)

        opacityLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
        opacityLabel.textColor = .white
        opacityLabel.alignment = .right
        opacityBar.addSubview(opacityLabel)

        let x = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: "Close image")?
            .withSymbolConfiguration(.init(pointSize: 14, weight: .medium))
        closeButton.image = x
        closeButton.isBordered = false
        closeButton.imagePosition = .imageOnly
        closeButton.contentTintColor = NSColor.white.withAlphaComponent(0.85)
        closeButton.toolTip = "Close this image (Delete)"
        closeButton.target = self
        closeButton.action = #selector(closeClicked)
        opacityBar.addSubview(closeButton)
        addSubview(opacityBar)
    }

    private static let minBarWidth: CGFloat = 150

    private func positionOpacityBar() {
        let width = min(230, bounds.width - 20)
        // Too small to fit a usable slider: rely on the keyboard (1–9, 0, ⌘↑/⌘↓, Delete) and the menu instead.
        let fits = width >= Self.minBarWidth && bounds.height >= 56
        let w = max(width, Self.minBarWidth)
        let bar = NSRect(x: ((bounds.width - w) / 2).rounded(), y: 10, width: w, height: 28)
        opacityBar.frame = bar
        // Laid out by hand so everything always fits inside the bar: icon · slider · percent · close.
        opacityIcon?.frame = NSRect(x: 8, y: 6, width: 16, height: 16)
        closeButton.frame = NSRect(x: bar.width - 6 - 20, y: 4, width: 20, height: 20)
        let labelWidth: CGFloat = 38
        opacityLabel.frame = NSRect(x: closeButton.frame.minX - 4 - labelWidth, y: 7, width: labelWidth, height: 14)
        opacitySlider.frame = NSRect(x: 30, y: 4, width: opacityLabel.frame.minX - 6 - 30, height: 20)
        if !fits { opacityBar.isHidden = true }
    }

    private func showOpacityBar() {
        guard hasImage else { return }
        opacityBarHide?.cancel()
        positionOpacityBar()
        guard bounds.width - 20 >= Self.minBarWidth, bounds.height >= 56 else { return }
        opacityBar.isHidden = false
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.15
            opacityBar.animator().alphaValue = 1
        }
    }

    private func hideOpacityBar(after delay: TimeInterval = 0.8) {
        opacityBarHide?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.3
                self.opacityBar.animator().alphaValue = 0
            }, completionHandler: { [weak self] in
                if self?.opacityBar.alphaValue == 0 { self?.opacityBar.isHidden = true }
            })
        }
        opacityBarHide = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    @objc private func closeClicked() {
        AppController.shared.close(window as? OverlayWindow)
    }

    @objc private func opacitySliderChanged() {
        setOpacity(CGFloat(opacitySlider.doubleValue), showingHUD: false)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) { showOpacityBar() }
    override func mouseExited(with event: NSEvent) { hideOpacityBar() }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        if !opacityBar.isHidden { positionOpacityBar() }
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        guard let img = displayImage else { return drawPlaceholder() }
        ctx.saveGState()
        ctx.interpolationQuality = .high
        ctx.setAlpha(opacity)
        ctx.translateBy(x: bounds.midX, y: bounds.midY)
        ctx.rotate(by: -rotation * .pi / 180)
        ctx.scaleBy(x: scale * (flipH ? -1 : 1), y: scale * (flipV ? -1 : 1))
        ctx.draw(img, in: CGRect(x: -baseSize.width / 2, y: -baseSize.height / 2,
                                 width: baseSize.width, height: baseSize.height))
        ctx.restoreGState()
    }

    private func drawPlaceholder() {
        let rect = bounds.insetBy(dx: 4, dy: 4)
        let path = NSBezierPath(roundedRect: rect, xRadius: 14, yRadius: 14)
        NSColor.black.withAlphaComponent(0.6).setFill()
        path.fill()
        NSColor.white.withAlphaComponent(0.7).setStroke()
        path.lineWidth = 2
        path.setLineDash([8, 6], count: 2, phase: 0)
        path.stroke()

        let style = NSMutableParagraphStyle()
        style.alignment = .center
        let text = NSAttributedString(
            string: "Drop an image here\n⌘O open  ·  ⌘V paste  ·  ⌘W close",
            attributes: [.font: NSFont.systemFont(ofSize: 15, weight: .medium),
                         .foregroundColor: NSColor.white, .paragraphStyle: style])
        let h = text.boundingRect(with: rect.size, options: .usesLineFragmentOrigin).height
        text.draw(in: NSRect(x: rect.minX, y: rect.midY - h / 2, width: rect.width, height: h))
    }

    // MARK: - Indicators

    override func layout() {
        super.layout()
        hud.frame.origin = NSPoint(x: (bounds.width - hud.frame.width) / 2,
                                   y: (bounds.height - hud.frame.height) / 2)
    }

    func showHUD(_ text: String) {
        hudLabel.stringValue = text
        hudLabel.sizeToFit()
        hudLabel.frame.origin = NSPoint(x: 12, y: 7)
        hud.frame.size = NSSize(width: hudLabel.frame.width + 24, height: hudLabel.frame.height + 14)
        needsLayout = true
        hud.alphaValue = 1
        hudHide?.cancel()
        let work = DispatchWorkItem { [weak self] in
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.4
                self?.hud.animator().alphaValue = 0
            }
        }
        hudHide = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: work)
    }

    /// Thin colored border flash + HUD, used for click-through / lock state changes.
    func flash(_ color: NSColor, _ text: String) {
        border.layer?.borderColor = color.cgColor
        border.alphaValue = 1
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 1.2
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            border.animator().alphaValue = 0
        }
        showHUD(text)
    }

    private func lockedNotice() {
        if locked { flash(.systemOrange, "Locked (L to unlock)") }
    }

    // MARK: - Mouse & gestures

    override func mouseDown(with event: NSEvent) {
        dragStartMouse = NSEvent.mouseLocation
        dragStartCenter = center
    }

    override func mouseDragged(with event: NSEvent) {
        guard !locked else { return }
        let m = NSEvent.mouseLocation
        center = NSPoint(x: dragStartCenter.x + m.x - dragStartMouse.x,
                         y: dragStartCenter.y + m.y - dragStartMouse.y)
        updateWindowFrame()
    }

    override func magnify(with event: NSEvent) {
        setScale(scale * (1 + event.magnification))
    }

    override func rotate(with event: NSEvent) {
        setRotation(rotation - CGFloat(event.rotation))
    }

    override func scrollWheel(with event: NSEvent) {
        guard event.modifierFlags.contains(.command) else { return }
        let k: CGFloat = event.hasPreciseScrollingDeltas ? 0.005 : 0.05
        setScale(scale * exp(event.scrollingDeltaY * k))
    }

    // MARK: - Keyboard

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard flags.contains(.command), !flags.contains(.control), !flags.contains(.option) else {
            return super.performKeyEquivalent(with: event)
        }
        switch event.keyCode {
        case 126: setOpacity(opacity + 0.05); return true   // ⌘↑
        case 125: setOpacity(opacity - 0.05); return true   // ⌘↓
        default: break
        }
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "o": AppController.shared.openImagePanel(target: window as? OverlayWindow); return true
        case "v": paste(nil); return true
        case "w": AppController.shared.close(window as? OverlayWindow); return true
        case "q": NSApp.terminate(nil); return true
        default: return super.performKeyEquivalent(with: event)
        }
    }

    @objc func paste(_ sender: Any?) {
        AppController.shared.openImages(from: .general, target: window as? OverlayWindow)
    }

    override func keyDown(with event: NSEvent) {
        let shift = event.modifierFlags.contains(.shift)
        let step: CGFloat = shift ? 10 : 1

        switch event.keyCode {
        case 123: return nudge(-step, 0)   // ←
        case 124: return nudge(step, 0)    // →
        case 126: return nudge(0, step)    // ↑
        case 125: return nudge(0, -step)   // ↓
        case 51, 117:  // Delete: close this image (unless locked, so a stray key can't remove it)
            guard !locked else { return lockedNotice() }
            return AppController.shared.close(window as? OverlayWindow)
        case 33: return setRotation(rotation - (shift ? 15 : 1))  // [
        case 30: return setRotation(rotation + (shift ? 15 : 1))  // ]
        default: break
        }

        guard let ch = event.charactersIgnoringModifiers?.lowercased(), let c = ch.first else {
            return super.keyDown(with: event)
        }
        switch c {
        case "1"..."9": setOpacity(CGFloat(Int(String(c))!) / 10)
        case "0": setOpacity(1)
        case "=", "+": setScale(scale * (shift ? 1.10 : 1.01))
        case "-", "_": setScale(scale / (shift ? 1.10 : 1.01))
        case "l": AppController.shared.setLocked(!locked)
        case "h":
            guard hasImage, !locked else { return lockedNotice() }
            flipH.toggle(); needsDisplay = true; stateDidChange(); showHUD(flipH ? "Flipped horizontally" : "Flip H off")
        case "v":
            guard hasImage, !locked else { return lockedNotice() }
            flipV.toggle(); needsDisplay = true; stateDidChange(); showHUD(flipV ? "Flipped vertically" : "Flip V off")
        case "g":
            grayscale.toggle(); refilter(); showHUD("Grayscale \(grayscale ? "ON" : "OFF")")
        case "e":
            edges.toggle(); refilter(); showHUD("Edges \(edges ? "ON" : "OFF")")
        case "r": reset()
        default: super.keyDown(with: event)
        }
    }

    // MARK: - Drag & drop

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        NSImage.canInit(with: sender.draggingPasteboard) ? .copy : []
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        AppController.shared.openImages(from: sender.draggingPasteboard, target: window as? OverlayWindow)
    }
}

// MARK: - Saving across launches

extension OverlayView {
    struct Snapshot: Codable {
        var id: UUID
        var name: String
        var center: CGPoint
        var baseSize: CGSize
        var fitScale: CGFloat
        var scale: CGFloat
        var rotation: CGFloat
        var flipH: Bool
        var flipV: Bool
        var opacity: CGFloat
        var grayscale: Bool
        var edges: Bool
    }

    func snapshot() -> Snapshot? {
        guard hasImage else { return nil }
        return Snapshot(id: overlayID, name: name, center: center, baseSize: baseSize, fitScale: fitScale,
                        scale: scale, rotation: rotation, flipH: flipH, flipV: flipV,
                        opacity: opacity, grayscale: grayscale, edges: edges)
    }

    func restore(_ s: Snapshot, image: CGImage) {
        overlayID = s.id
        original = image
        name = s.name
        window?.title = s.name
        center = s.center
        baseSize = s.baseSize
        fitScale = s.fitScale
        scale = s.scale
        rotation = s.rotation
        flipH = s.flipH
        flipV = s.flipV
        grayscale = s.grayscale
        edges = s.edges
        setOpacity(s.opacity, showingHUD: false)
        refilter()
        updateWindowFrame()
    }
}

/// Works on the first click even when SayLess isn't the active app.
final class FirstClickButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
