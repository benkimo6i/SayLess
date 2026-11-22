import AppKit
import QuartzCore

/// Renders every annotation as its own lightweight shape layer and handles drawing, editing and erasing.
/// Only changed annotations are rebuilt, so idle cost is ~zero and drawing touches one layer.
///
/// Editing rule: **click** an annotation to select it, **drag** to draw. Dragging a selected annotation
/// moves it; dragging one of its handles reshapes it.
final class CanvasView: NSView {
    var isDrawing = false {
        didSet {
            guard isDrawing != oldValue else { return }
            withoutAnimation { border.isHidden = !isDrawing }
        }
    }

    private enum Interaction {
        case drawing                              // `draft` is being dragged out from `anchor`
        case pendingSelect(Annotation, CGPoint)   // pressed on an unselected annotation: click selects, drag draws
        case moving(Annotation, CGPoint)          // original, mouse-down point
        case reshaping(Annotation, Int)           // original, handle index
        case erasing
    }

    private var interaction: Interaction?
    private var rendered: [UUID: (annotation: Annotation, layer: CAShapeLayer)] = [:]
    private let draftLayer = CAShapeLayer()        // new annotation, or the live preview of an edit
    private let selectionBoxLayer = CAShapeLayer()
    private let handlesLayer = CAShapeLayer()
    private let border = CALayer()
    private var draft: Annotation?
    private var preview: Annotation?               // edited copy shown while moving/reshaping
    private var anchor: CGPoint?                   // where a new drag began: an arrow's tip, or a shape's first corner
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

        selectionBoxLayer.fillColor = nil
        selectionBoxLayer.strokeColor = NSColor.white.withAlphaComponent(0.85).cgColor
        selectionBoxLayer.lineWidth = 1
        selectionBoxLayer.lineDashPattern = [4, 3]
        handlesLayer.fillColor = NSColor.white.cgColor
        handlesLayer.strokeColor = NSColor.controlAccentColor.cgColor
        handlesLayer.lineWidth = 2
        handlesLayer.shadowColor = NSColor.black.cgColor
        handlesLayer.shadowOpacity = 0.4
        handlesLayer.shadowRadius = 1.5
        handlesLayer.shadowOffset = .zero

        for l in [border, draftLayer, selectionBoxLayer, handlesLayer] { layer?.addSublayer(l) }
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
                let l: CAShapeLayer
                if let r = rendered[a.id] {
                    l = r.layer
                    if r.annotation != a { style(l, a) }
                } else {
                    l = CAShapeLayer()
                    style(l, a)
                    layer?.insertSublayer(l, below: draftLayer)
                }
                rendered[a.id] = (a, l)
                l.opacity = opacity(for: a.id)
            }
            for (id, r) in rendered where !keep.contains(id) {
                r.layer.removeFromSuperlayer()
                rendered[id] = nil
            }
        }
    }

    private func opacity(for id: UUID) -> Float {
        if preview?.id == id { return 0 }   // the preview copy stands in for it
        return erasing.contains(id) ? 0.25 : 1
    }

    /// Handles (and a dashed box for ellipses) around the selected annotation.
    func renderSelection(_ a: Annotation?) {
        withoutAnimation {
            guard let a else {
                handlesLayer.path = nil
                handlesLayer.shadowPath = nil
                selectionBoxLayer.path = nil
                return
            }
            let o = origin
            let handles = CGMutablePath()
            for h in Geometry.handles(a) {
                handles.addEllipse(in: CGRect(x: h.x - o.x - 5, y: h.y - o.y - 5, width: 10, height: 10))
            }
            handlesLayer.path = handles
            handlesLayer.shadowPath = handles
            handlesLayer.contentsScale = window?.backingScaleFactor ?? 2
            if a.kind == .ellipse {
                selectionBoxLayer.path = CGPath(rect: Geometry.rect(a).offsetBy(dx: -o.x, dy: -o.y), transform: nil)
            } else {
                selectionBoxLayer.path = nil
            }
        }
    }

    private func style(_ l: CAShapeLayer, _ a: Annotation) {
        let p = Geometry.path(for: a, origin: origin)
        l.frame = bounds
        l.path = p
        l.fillColor = a.color.cgColor
        l.strokeColor = nil
        // A soft dark halo keeps every color readable on any background.
        l.shadowPath = p
        l.shadowColor = NSColor.black.cgColor
        l.shadowOpacity = 0.35
        l.shadowRadius = 1.5
        l.shadowOffset = .zero
        l.contentsScale = window?.backingScaleFactor ?? 2
    }

    private func updateDraftLayer() {
        withoutAnimation {
            if let a = draft ?? preview {
                style(draftLayer, a)
            } else {
                draftLayer.path = nil
                draftLayer.shadowPath = nil
            }
        }
    }

    private func showPreview(_ a: Annotation) {
        preview = a
        withoutAnimation { rendered[a.id]?.layer.opacity = 0 }
        updateDraftLayer()
        renderSelection(a)
    }

    private func endPreview() {
        if let id = preview?.id {
            preview = nil
            withoutAnimation { rendered[id]?.layer.opacity = opacity(for: id) }
        }
        updateDraftLayer()
    }

    /// Drops any in-progress stroke, edit or erase (e.g. when leaving draw mode).
    func cancelInteraction() {
        interaction = nil
        draft = nil
        anchor = nil
        lastRawPoint = nil
        endPreview()
        withoutAnimation { for id in erasing { rendered[id]?.layer.opacity = 1 } }
        erasing = []
        lastErasePoint = nil
        renderSelection(manager.isDrawing ? manager.selected : nil)
    }

    private func withoutAnimation(_ body: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        body()
        CATransaction.commit()
    }

    // MARK: - Cursor

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .cursorUpdate, .activeInKeyWindow, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    override func cursorUpdate(with e: NSEvent) { refreshCursor(at: globalPoint(e)) }
    override func mouseMoved(with e: NSEvent) { refreshCursor(at: globalPoint(e)) }

    func refreshCursor(at point: CGPoint? = nil) {
        guard isDrawing, window?.isKeyWindow == true, interaction == nil else { return }
        let p = point ?? NSEvent.mouseLocation
        cursor(at: p).set()
    }

    /// Crosshair to draw; a hand over things you can click (select) or drag (move / reshape).
    private func cursor(at p: CGPoint) -> NSCursor {
        if manager.tool == .eraser { return Self.eraserCursor }
        if let sel = manager.selected {
            if Geometry.handleIndex(at: p, for: sel) != nil { return .pointingHand }
            if Geometry.hits(p, sel) { return .openHand }
        }
        if Geometry.topmost(at: p, in: manager.store.annotations) != nil { return .pointingHand }
        return .crosshair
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
        lastRawPoint = p

        if manager.tool == .eraser {
            interaction = .erasing
            erasing = []
            lastErasePoint = p
            eraseAt(p)
            return
        }
        if let sel = manager.selected {
            if let h = Geometry.handleIndex(at: p, for: sel) {
                interaction = .reshaping(sel, h)
                return
            }
            if Geometry.hits(p, sel) {
                interaction = .moving(sel, p)
                NSCursor.closedHand.set()
                return
            }
        }
        if let hit = Geometry.topmost(at: p, in: manager.store.annotations) {
            interaction = .pendingSelect(hit, p)
            return
        }
        manager.selectedID = nil
        startDraft(at: p)
    }

    override func mouseDragged(with e: NSEvent) {
        guard isDrawing, let interaction else { return }
        let p = globalPoint(e)
        let shift = e.modifierFlags.contains(.shift)
        lastRawPoint = p

        switch interaction {
        case .erasing:
            erase(from: lastErasePoint ?? p, to: p)
            lastErasePoint = p
        case .drawing:
            applyDrag(p, shift: shift)
        case .pendingSelect(_, let down):
            // Moved far enough: this was a drag, so draw a new annotation starting where the press began.
            guard hypot(p.x - down.x, p.y - down.y) > 4 else { return }
            manager.selectedID = nil
            startDraft(at: down)
            applyDrag(p, shift: shift)
        case .moving(let original, let down):
            showPreview(Geometry.moved(original, dx: p.x - down.x, dy: p.y - down.y))
        case .reshaping(let original, let handle):
            showPreview(Geometry.reshaped(original, handle: handle, to: p, constrain: shift))
        }
    }

    override func mouseUp(with e: NSEvent) {
        guard isDrawing, let finished = interaction else { return }
        interaction = nil
        lastRawPoint = nil

        switch finished {
        case .erasing:
            let ids = erasing
            erasing = []
            lastErasePoint = nil
            manager.store.remove(ids: ids)
        case .drawing:
            let new = draft
            draft = nil
            anchor = nil
            if let new, Geometry.isMeaningful(new) { manager.store.add(new) }
            updateDraftLayer()
        case .pendingSelect(let a, _):
            manager.selectedID = a.id
        case .moving, .reshaping:
            let edited = preview
            endPreview()
            if let edited, Geometry.isMeaningful(edited) {
                manager.store.update(edited, actionName: { if case .moving = finished { return "Move" } else { return "Reshape" } }())
            } else {
                renderSelection(manager.selected)  // shrunk to nothing: keep the original
            }
        }
        refreshCursor(at: globalPoint(e))
    }

    override func flagsChanged(with e: NSEvent) {
        // Pressing or releasing ⇧ mid-drag re-snaps without needing to move the mouse.
        if let p = lastRawPoint, let interaction {
            let shift = e.modifierFlags.contains(.shift)
            switch interaction {
            case .drawing: applyDrag(p, shift: shift)
            case .reshaping(let original, let handle):
                showPreview(Geometry.reshaped(original, handle: handle, to: p, constrain: shift))
            default: break
            }
        }
        super.flagsChanged(with: e)
    }

    private func startDraft(at p: CGPoint) {
        guard let kind = manager.tool.kind else { return }
        draft = Annotation(kind: kind, start: p, end: p, color: manager.color, width: StrokeWidth.standard)
        anchor = p
        interaction = .drawing
        updateDraftLayer()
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
        updateDraftLayer()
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
        let shift = e.modifierFlags.contains(.shift)
        let step: CGFloat = shift ? 10 : 1

        switch e.keyCode {
        case 53:  // Esc: cancel the current drag, then deselect, then leave draw mode
            if interaction != nil { cancelInteraction() }
            else if manager.selectedID != nil { manager.selectedID = nil }
            else { manager.setDrawing(false) }
            return
        case 51, 117:  // Delete / forward delete
            manager.deleteSelection()
            return
        case 123 where manager.selectedID != nil: return manager.nudgeSelection(dx: -step, dy: 0)
        case 124 where manager.selectedID != nil: return manager.nudgeSelection(dx: step, dy: 0)
        case 126 where manager.selectedID != nil: return manager.nudgeSelection(dx: 0, dy: step)
        case 125 where manager.selectedID != nil: return manager.nudgeSelection(dx: 0, dy: -step)
        default: break
        }

        let mods = e.modifierFlags.intersection([.command, .control, .option])
        guard mods.isEmpty, let c = e.charactersIgnoringModifiers?.lowercased().first else {
            return super.keyDown(with: e)
        }
        if let tool = Tool.allCases.first(where: { $0.key == c }) {
            manager.tool = tool
        } else if let n = c.wholeNumberValue, (1...RGBA.palette.count).contains(n) {
            manager.pickColor(RGBA.palette[n - 1])
        } else {
            super.keyDown(with: e)
        }
    }

    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        guard isDrawing else { return super.performKeyEquivalent(with: e) }
        let mods = e.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if mods.contains(.command), !mods.contains(.control), !mods.contains(.option),
           e.charactersIgnoringModifiers?.lowercased() == "z" {
            cancelInteraction()
            if mods.contains(.shift) { manager.redo() } else { manager.undo() }
            return true
        }
        return super.performKeyEquivalent(with: e)
    }
}
