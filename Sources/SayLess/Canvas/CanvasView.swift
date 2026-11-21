import AppKit
import QuartzCore

/// Renders every annotation as its own lightweight shape layer and handles drawing / erasing input.
/// Only changed annotations are rebuilt, so idle cost is ~zero and drawing touches one layer.
final class CanvasView: NSView {
    var isDrawing = false {
        didSet {
            guard isDrawing != oldValue else { return }
            withoutAnimation { border.isHidden = !isDrawing }
            window?.invalidateCursorRects(for: self)
        }
    }

    private var rendered: [UUID: (annotation: Annotation, layer: CAShapeLayer)] = [:]
    private let draftLayer = CAShapeLayer()
    private let border = CALayer()
    private var draft: Annotation?
    private var anchor: CGPoint?  // where the drag began: an arrow's tip, or a shape's first corner
    private var lastRawPoint: CGPoint?
    private var erasing: Set<UUID> = []
    private var lastErasePoint: CGPoint?

    private var manager: CanvasManager { .shared }
    private var origin: CGPoint { window?.frame.origin ?? .zero }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        border.borderWidth = 3
        border.borderColor = NSColor.controlAccentColor.withAlphaComponent(0.7).cgColor
        border.isHidden = true
        border.frame = bounds
        layer?.addSublayer(border)
        layer?.addSublayer(draftLayer)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        withoutAnimation { border.frame = bounds }
    }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: - Rendering

    func render(_ list: [Annotation]) {
        withoutAnimation {
            var keep = Set<UUID>()
            for a in list {
                keep.insert(a.id)
                if let r = rendered[a.id] {
                    if r.annotation != a {
                        style(r.layer, a)
                        rendered[a.id] = (a, r.layer)
                    }
                    r.layer.opacity = erasing.contains(a.id) ? 0.25 : 1
                    continue
                }
                let l = CAShapeLayer()
                style(l, a)
                layer?.insertSublayer(l, below: draftLayer)
                rendered[a.id] = (a, l)
            }
            for (id, r) in rendered where !keep.contains(id) {
                r.layer.removeFromSuperlayer()
                rendered[id] = nil
            }
        }
    }

    private func style(_ l: CAShapeLayer, _ a: Annotation) {
        let p = Geometry.path(for: a, origin: origin)
        l.frame = bounds
        l.path = p
        l.fillColor = a.color.cgColor
        l.strokeColor = nil
        // A soft dark halo keeps every color (even white) readable on any background.
        l.shadowPath = p
        l.shadowColor = NSColor.black.cgColor
        l.shadowOpacity = 0.35
        l.shadowRadius = 1.5
        l.shadowOffset = .zero
        l.contentsScale = window?.backingScaleFactor ?? 2
    }

    private func updateDraft() {
        withoutAnimation {
            if let d = draft {
                style(draftLayer, d)
            } else {
                draftLayer.path = nil
                draftLayer.shadowPath = nil
            }
        }
    }

    /// Drops any in-progress stroke or erase (e.g. when leaving draw mode).
    func cancelInteraction() {
        draft = nil
        anchor = nil
        lastRawPoint = nil
        updateDraft()
        withoutAnimation { for id in erasing { rendered[id]?.layer.opacity = 1 } }
        erasing = []
        lastErasePoint = nil
    }

    private func withoutAnimation(_ body: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        body()
        CATransaction.commit()
    }

    // MARK: - Cursor

    override func resetCursorRects() {
        guard isDrawing else { return }
        addCursorRect(bounds, cursor: manager.tool == .eraser ? Self.eraserCursor : .crosshair)
    }

    private static let eraserCursor: NSCursor = {
        let d: CGFloat = 20
        let image = NSImage(size: NSSize(width: d, height: d), flipped: false) { r in
            let p = NSBezierPath(ovalIn: r.insetBy(dx: 2, dy: 2))
            NSColor.white.withAlphaComponent(0.35).setFill()
            p.fill()
            NSColor.black.setStroke()
            p.lineWidth = 2.5
            p.stroke()
            NSColor.white.setStroke()
            p.lineWidth = 1
            p.stroke()
            return true
        }
        return NSCursor(image: image, hotSpot: NSPoint(x: d / 2, y: d / 2))
    }()

    // MARK: - Mouse

    private func globalPoint(_ e: NSEvent) -> CGPoint {
        window?.convertPoint(toScreen: e.locationInWindow) ?? NSEvent.mouseLocation
    }

    override func mouseDown(with e: NSEvent) {
        guard isDrawing else { return }
        let p = globalPoint(e)
        if manager.tool == .eraser {
            erasing = []
            lastErasePoint = p
            eraseAt(p)
            return
        }
        guard let kind = manager.tool.kind else { return }
        draft = Annotation(kind: kind, start: p, end: p, color: manager.color, width: manager.width)
        anchor = p
        lastRawPoint = p
        updateDraft()
    }

    override func mouseDragged(with e: NSEvent) {
        guard isDrawing else { return }
        let p = globalPoint(e)
        if manager.tool == .eraser {
            erase(from: lastErasePoint ?? p, to: p)
            lastErasePoint = p
            return
        }
        lastRawPoint = p
        applyDrag(p, shift: e.modifierFlags.contains(.shift))
    }

    override func mouseUp(with e: NSEvent) {
        guard isDrawing else { return }
        if manager.tool == .eraser {
            let ids = erasing
            erasing = []
            lastErasePoint = nil
            manager.store.remove(ids: ids)
            return
        }
        let finished = draft
        draft = nil
        anchor = nil
        lastRawPoint = nil
        if let finished, Geometry.isMeaningful(finished) { manager.store.add(finished) }
        updateDraft()
    }

    override func flagsChanged(with e: NSEvent) {
        // Pressing or releasing ⇧ mid-drag re-snaps without needing to move the mouse.
        if let p = lastRawPoint, draft != nil { applyDrag(p, shift: e.modifierFlags.contains(.shift)) }
        super.flagsChanged(with: e)
    }

    private func applyDrag(_ p: CGPoint, shift: Bool) {
        guard var d = draft, let anchor else { return }
        let moving = shift ? Geometry.constrained(d.kind, start: anchor, end: p) : p
        if d.kind == .arrow {
            // Click where the arrow should point; dragging away pulls out the tail.
            d.start = moving
            d.end = anchor
        } else {
            d.start = anchor
            d.end = moving
        }
        draft = d
        updateDraft()
    }

    private func erase(from a: CGPoint, to b: CGPoint) {
        // Sample along the drag so fast swipes don't skip over thin lines.
        let steps = max(1, Int(hypot(b.x - a.x, b.y - a.y) / 4))
        for i in 0...steps {
            let t = CGFloat(i) / CGFloat(steps)
            eraseAt(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
        }
    }

    private func eraseAt(_ p: CGPoint) {
        withoutAnimation {
            for a in manager.store.annotations where !erasing.contains(a.id) && Geometry.hits(p, a) {
                erasing.insert(a.id)
                rendered[a.id]?.layer.opacity = 0.25  // preview; removed for real on mouse up (one undo step)
            }
        }
    }

    // MARK: - Keyboard (only while SayLess is in draw mode and focused, so no clashes with other apps)

    override func keyDown(with e: NSEvent) {
        guard isDrawing else { return super.keyDown(with: e) }
        if e.keyCode == 53 {  // Esc
            if draft != nil || !erasing.isEmpty { cancelInteraction() } else { manager.setDrawing(false) }
            return
        }
        let mods = e.modifierFlags.intersection([.command, .control, .option])
        guard mods.isEmpty, let c = e.charactersIgnoringModifiers?.lowercased().first else {
            return super.keyDown(with: e)
        }
        if let tool = Tool.allCases.first(where: { $0.key == c }) {
            manager.tool = tool
        } else if let n = c.wholeNumberValue, (1...RGBA.palette.count).contains(n) {
            manager.color = RGBA.palette[n - 1]
        } else if c == "[" || c == "]" {
            manager.stepWidth(c == "]" ? 1 : -1)
        } else {
            super.keyDown(with: e)
        }
    }

    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        guard isDrawing else { return super.performKeyEquivalent(with: e) }
        let mods = e.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if mods.contains(.command), !mods.contains(.control), !mods.contains(.option),
           e.charactersIgnoringModifiers?.lowercased() == "z" {
            if mods.contains(.shift) { manager.redo() } else { manager.undo() }
            return true
        }
        return super.performKeyEquivalent(with: e)
    }
}
