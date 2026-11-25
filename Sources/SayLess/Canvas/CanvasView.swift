import AppKit
import QuartzCore

/// Renders every annotation as its own lightweight layer and handles drawing, editing, erasing and typing labels.
/// Only changed annotations are rebuilt, so idle cost is ~zero and drawing touches one layer.
///
/// Editing rule: **click** an annotation to select it, **drag** to draw. Dragging a selected annotation
/// moves it; dragging one of its handles reshapes it. Double-click (or Return) to type its label.
final class CanvasView: NSView, NSTextViewDelegate {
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
    private var rendered: [UUID: (annotation: Annotation, layer: AnnotationLayer)] = [:]
    private let draftLayer = AnnotationLayer()     // new annotation, or the live preview of an edit
    private let selectionBoxLayer = CAShapeLayer()
    private let handlesLayer = CAShapeLayer()
    private let border = CALayer()
    private var draft: Annotation?
    private var preview: Annotation?               // edited copy shown while moving/reshaping
    private var anchor: CGPoint?                   // where a new drag began: an arrow's tip, or a shape's first corner
    private var lastRawPoint: CGPoint?
    private var freehand: [CGPoint] = []           // raw points of the pen/highlighter stroke being drawn
    private var erasing: Set<UUID> = []            // whole marks the eraser has touched (removed on mouse up)
    private var cutStrokes: [UUID: [Annotation]] = [:]  // marks rubbed out in part: what's left of each
    private var pieceLayers: [UUID: [AnnotationLayer]] = [:]
    private var lastErasePoint: CGPoint?
    private static let eraserRadius: CGFloat = 8

    // Label editing: a text view inside a pill, laid over where the label will render.
    private var editing: (target: Annotation, isNew: Bool)?
    private let editorPill = NSView()
    private let editorText = NSTextView()

    private var manager: CanvasManager { .shared }
    private var origin: CGPoint { window?.frame.origin ?? .zero }
    private var scale: CGFloat { window?.backingScaleFactor ?? 2 }

    /// A new text's click point sits on the middle of its first line's left edge.
    private static var textClickOffset: CGFloat { LabelGeometry.pillSize(" ").height / 2 }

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
        selectionBoxLayer.shadowColor = NSColor.black.cgColor
        selectionBoxLayer.shadowOpacity = 0.6
        selectionBoxLayer.shadowRadius = 1
        selectionBoxLayer.shadowOffset = .zero
        handlesLayer.fillColor = NSColor.white.cgColor
        handlesLayer.strokeColor = NSColor.controlAccentColor.cgColor
        handlesLayer.lineWidth = 2
        handlesLayer.shadowColor = NSColor.black.cgColor
        handlesLayer.shadowOpacity = 0.4
        handlesLayer.shadowRadius = 1.5
        handlesLayer.shadowOffset = .zero

        for l in [border, draftLayer, selectionBoxLayer, handlesLayer] { layer?.addSublayer(l) }
        buildEditor()
        NotificationCenter.default.addObserver(self, selector: #selector(stateChanged),
                                               name: .sayLessStateChanged, object: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        withoutAnimation { border.frame = bounds }
    }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    @objc private func stateChanged() {
        if editing != nil { layoutEditor() }  // e.g. a color was picked while typing
    }

    // MARK: - Rendering

    func render(_ list: [Annotation]) {
        withoutAnimation {
            var keep = Set<UUID>()
            for a in list {
                keep.insert(a.id)
                let l: AnnotationLayer
                if let r = rendered[a.id] {
                    l = r.layer
                    if r.annotation != a { style(l, a) }
                } else {
                    l = AnnotationLayer()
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
        if editing != nil { layoutEditor() }
    }

    private func opacity(for id: UUID) -> Float {
        if preview?.id == id || cutStrokes[id] != nil { return 0 }   // a preview copy or the cut pieces stand in for it
        return erasing.contains(id) ? 0.25 : 1
    }

    /// Handles for arrows, lines and shapes; a dashed box for everything else (and around ellipses).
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
            handlesLayer.contentsScale = scale

            let box: CGRect?
            switch a.kind {
            case .ellipse: box = Geometry.rect(a)
            case .arrow, .line, .rectangle: box = nil
            case .pen, .highlighter, .text, .marker: box = Geometry.extent(a).insetBy(dx: -4, dy: -4)
            }
            selectionBoxLayer.path = box.map { CGPath(rect: $0.offsetBy(dx: -o.x, dy: -o.y), transform: nil) }
            selectionBoxLayer.contentsScale = scale
        }
    }

    private func style(_ l: AnnotationLayer, _ a: Annotation) {
        l.update(a, origin: origin, frame: bounds, scale: scale,
                 hideLabel: editing.map { !$0.isNew && $0.target.id == a.id } ?? false)
    }

    private func restyle(_ id: UUID) {
        guard let r = rendered[id] else { return }
        withoutAnimation { style(r.layer, r.annotation) }
    }

    private func updateDraftLayer() {
        withoutAnimation {
            if let a = draft ?? preview {
                style(draftLayer, a)
                draftLayer.isHidden = false
            } else {
                draftLayer.isHidden = true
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
        freehand = []
        endPreview()
        resetErase()
        renderSelection(manager.isDrawing ? manager.selected : nil)
    }

    private func withoutAnimation(_ body: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        body()
        CATransaction.commit()
    }

    // MARK: - Label editing

    private func buildEditor() {
        editorPill.wantsLayer = true
        editorPill.layer?.cornerRadius = LabelGeometry.cornerRadius
        editorPill.layer?.borderColor = NSColor.white.withAlphaComponent(0.9).cgColor
        editorPill.layer?.borderWidth = 1
        editorPill.isHidden = true

        let t = editorText
        t.delegate = self
        t.isRichText = false
        t.importsGraphics = false
        t.allowsUndo = true
        // Otherwise focusing the editor pushes its text color into the shared color panel, which fires the
        // toolbar's "color picked" action and recolors the mark being labeled.
        t.usesFontPanel = false
        t.drawsBackground = false
        t.font = TextLayout.font
        t.textContainerInset = .zero
        t.textContainer?.lineFragmentPadding = 0
        t.textContainer?.widthTracksTextView = false
        t.textContainer?.containerSize = NSSize(width: TextLayout.maxWidth + 1, height: .greatestFiniteMagnitude)
        t.isHorizontallyResizable = false
        t.isVerticallyResizable = false
        // No red squiggles or auto-replacements ending up in a screenshot.
        t.isContinuousSpellCheckingEnabled = false
        t.isGrammarCheckingEnabled = false
        t.isAutomaticSpellingCorrectionEnabled = false
        t.isAutomaticTextReplacementEnabled = false
        t.isAutomaticQuoteSubstitutionEnabled = false
        t.isAutomaticDashSubstitutionEnabled = false
        editorPill.addSubview(t)
        addSubview(editorPill)
    }

    /// Starts typing the label of `a` (or the text of a new/existing text annotation).
    private func beginEditing(_ a: Annotation, isNew: Bool) {
        manager.finishEditingEverywhere()
        cancelInteraction()
        editing = (a, isNew)
        if !isNew {
            manager.selectedID = a.id
            restyle(a.id)  // hide the rendered label; the editor takes its place
        }
        editorText.string = a.label ?? ""
        editorText.undoManager?.removeAllActions()
        layoutEditor()
        editorPill.isHidden = false
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(editorText)
        editorText.setSelectedRange(NSRange(location: (editorText.string as NSString).length, length: 0))
    }

    /// The annotation being labeled, as it is now (it may have been recolored while typing).
    private func editingTarget() -> Annotation? {
        guard let e = editing else { return nil }
        if e.isNew {
            var t = e.target
            t.color = manager.color
            return t
        }
        return manager.store.annotation(e.target.id)
    }

    private func layoutEditor() {
        guard editing != nil else { return }
        guard let target = editingTarget() else { finishEditing(commit: false); return }  // undone or erased meanwhile
        var text = editorText.string
        if text.isEmpty || text.hasSuffix("\n") { text += " " }  // room for the caret on an empty last line
        let size = LabelGeometry.pillSize(text)
        let r = LabelGeometry.labelRect(for: target, size: CGSize(width: size.width + 2, height: size.height))
            .offsetBy(dx: -origin.x, dy: -origin.y)
        editorPill.frame = r.integral
        editorPill.layer?.backgroundColor = target.color.cgColor
        let ink = target.color.contrasting.nsColor
        editorText.textColor = ink
        editorText.insertionPointColor = ink
        editorText.typingAttributes = [.font: TextLayout.font, .foregroundColor: ink]
        editorText.frame = NSRect(x: LabelGeometry.padX, y: LabelGeometry.padY,
                                  width: editorPill.bounds.width - LabelGeometry.padX * 2 + 2,
                                  height: editorPill.bounds.height - LabelGeometry.padY * 2)
    }

    /// Ends typing. Commits by default; an empty label removes the caption (or the text annotation).
    @discardableResult
    func finishEditing(commit: Bool = true) -> Bool {
        guard let e = editing else { return false }
        let target = editingTarget()
        let text = editorText.string.trimmingCharacters(in: .whitespacesAndNewlines)
        editing = nil
        editorPill.isHidden = true
        editorText.string = ""
        if window?.firstResponder === editorText { window?.makeFirstResponder(self) }
        if !e.isNew { restyle(e.target.id) }
        guard commit, var a = target else { return true }

        if e.isNew {
            guard !text.isEmpty else { return true }
            a.label = text
            manager.store.add(a)
        } else if a.kind == .text {
            if text.isEmpty {
                manager.store.remove(ids: [a.id])
            } else {
                a.label = text
                manager.store.update(a, actionName: "Edit Text")
            }
        } else {
            a.label = text.isEmpty ? nil : text
            manager.store.update(a, actionName: "Label")
        }
        return true
    }

    func textDidChange(_ notification: Notification) { layoutEditor() }

    func textView(_ textView: NSTextView, doCommandBy sel: Selector) -> Bool {
        switch sel {
        case #selector(NSResponder.insertNewline(_:)):
            // Return finishes; ⇧Return / ⌥Return start a new line.
            if NSApp.currentEvent?.modifierFlags.contains(.shift) == true {
                textView.insertNewlineIgnoringFieldEditor(nil)
            } else {
                finishEditing()
            }
            return true
        case #selector(NSResponder.cancelOperation(_:)), #selector(NSResponder.insertTab(_:)):
            finishEditing()  // Esc keeps what you typed, like clicking away
            return true
        default:
            return false
        }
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
        if editing != nil, editorPill.frame.contains(CGPoint(x: p.x - origin.x, y: p.y - origin.y)) {
            return NSCursor.iBeam.set()
        }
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
        return manager.tool == .text ? .iBeam : .crosshair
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
        if ShortcutSheet.shared.isVisible { ShortcutSheet.shared.close() }
        // Clicking away from the text being typed (on this display or another) just finishes it.
        if manager.finishEditingEverywhere() { return }
        let p = globalPoint(e)
        lastRawPoint = p

        if manager.tool == .eraser {
            interaction = .erasing
            erasing = []
            lastErasePoint = p
            eraseAt(p)
            return
        }
        if e.clickCount == 2, let hit = Geometry.topmost(at: p, in: manager.store.annotations) {
            beginEditing(hit, isNew: false)  // double-click: type a label (or edit the text)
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
            var result: [Annotation] = []
            for a in manager.store.annotations where !erasing.contains(a.id) {
                result += cutStrokes[a.id] ?? [a]
            }
            resetErase()
            manager.store.setAll(result, actionName: "Erase")  // one undo step for the whole swipe
        case .drawing:
            let new = draft
            draft = nil
            anchor = nil
            freehand = []
            updateDraftLayer()
            if let new, new.kind == .text {
                beginEditing(new, isNew: true)  // text: click (or drag) to place, then type
            } else if let new, Geometry.isMeaningful(new) {
                manager.store.add(new)
            }
        case .pendingSelect(let a, _):
            if manager.tool == .text, a.kind == .text {
                beginEditing(a, isNew: false)  // text tool: click existing text to edit it
            } else {
                manager.selectedID = a.id
            }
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
        var a = Annotation(kind: kind, start: p, end: p, color: manager.color, width: StrokeWidth.for(kind))
        switch kind {
        case .pen, .highlighter:
            freehand = [p]
            a.points = [p]
        case .marker:
            a.number = Geometry.nextMarkerNumber(in: manager.store.annotations)
        case .text:
            a.label = ""
            a.start.y += Self.textClickOffset
            a.end = a.start
        case .arrow, .line, .rectangle, .ellipse:
            break
        }
        draft = a
        anchor = p
        interaction = .drawing
        updateDraftLayer()
    }

    private func applyDrag(_ p: CGPoint, shift: Bool) {
        guard var d = draft, let anchor else { return }
        switch d.kind {
        case .arrow:
            // Click where the arrow should point; dragging away pulls out the tail.
            d.start = shift ? Geometry.constrained(.arrow, start: anchor, end: p) : p
            d.end = anchor
        case .line, .rectangle, .ellipse:
            d.start = anchor
            d.end = shift ? Geometry.constrained(d.kind, start: anchor, end: p) : p
        case .pen, .highlighter:
            if let last = freehand.last, hypot(p.x - last.x, p.y - last.y) >= 1.5 { freehand.append(p) }
            // ⇧ turns the stroke into a straight one (great for highlighting a line of text).
            let pts = shift ? [anchor, Geometry.constrained(d.kind, start: anchor, end: p)] : freehand
            d.points = pts
            d.start = pts.first ?? anchor
            d.end = pts.last ?? anchor
        case .marker:
            d.start = p  // drag to position it
            d.end = p
        case .text:
            d.start = CGPoint(x: p.x, y: p.y + Self.textClickOffset)
            d.end = d.start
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

    /// Lines, arrows, shapes and strokes are rubbed out where the eraser passes; text and markers are removed whole.
    /// Nothing is committed until mouse up, so the swipe is one undo step.
    private func eraseAt(_ p: CGPoint) {
        withoutAnimation {
            for a in manager.store.annotations where !erasing.contains(a.id) {
                if Geometry.erasesPartly(a.kind) {
                    var changed = false
                    let pieces = (cutStrokes[a.id] ?? [a]).flatMap { piece -> [Annotation] in
                        // A label left behind as text by an earlier cut in this swipe is removed whole, like any text.
                        if !Geometry.erasesPartly(piece.kind) {
                            guard Geometry.hits(p, piece) else { return [piece] }
                            changed = true
                            return []
                        }
                        guard let left = Geometry.erasing(piece, at: p, radius: Self.eraserRadius) else { return [piece] }
                        changed = true
                        return left
                    }
                    if changed { showPieces(pieces, of: a.id) }
                } else if Geometry.hits(p, a) {
                    erasing.insert(a.id)
                    rendered[a.id]?.layer.opacity = 0.25  // faded preview
                }
            }
        }
    }

    /// Shows what's left of a cut stroke in place of the original, at the same depth.
    private func showPieces(_ pieces: [Annotation], of id: UUID) {
        cutStrokes[id] = pieces
        pieceLayers[id]?.forEach { $0.removeFromSuperlayer() }
        guard let original = rendered[id]?.layer else { return }
        original.opacity = 0
        pieceLayers[id] = pieces.map { piece in
            let l = AnnotationLayer()
            style(l, piece)
            layer?.insertSublayer(l, above: original)
            return l
        }
    }

    private func resetErase() {
        withoutAnimation {
            pieceLayers.values.joined().forEach { $0.removeFromSuperlayer() }
            pieceLayers = [:]
            let touched = erasing.union(cutStrokes.keys)
            erasing = []
            cutStrokes = [:]
            for id in touched { rendered[id]?.layer.opacity = opacity(for: id) }
        }
        lastErasePoint = nil
    }

    // MARK: - Keyboard (only while SayLess is in draw mode and focused, so no clashes with other apps)

    override func keyDown(with e: NSEvent) {
        guard isDrawing else { return super.keyDown(with: e) }
        let shift = e.modifierFlags.contains(.shift)
        let step: CGFloat = shift ? 10 : 1

        switch e.keyCode {
        case 53:  // Esc: close the cheat sheet, cancel the current drag, then deselect, then leave draw mode
            if ShortcutSheet.shared.isVisible { ShortcutSheet.shared.close() }
            else if interaction != nil { cancelInteraction() }
            else if manager.selectedID != nil { manager.selectedID = nil }
            else { manager.setDrawing(false) }
            return
        case 36, 76:  // Return / Enter: label the selection
            if let sel = manager.selected { beginEditing(sel, isNew: false) }
            return
        case 51, 117:  // Delete / forward delete
            cancelInteraction()  // don't keep dragging a mark that's gone
            manager.deleteSelection()
            return
        case 123 where manager.selectedID != nil: return manager.nudgeSelection(dx: -step, dy: 0)
        case 124 where manager.selectedID != nil: return manager.nudgeSelection(dx: step, dy: 0)
        case 126 where manager.selectedID != nil: return manager.nudgeSelection(dx: 0, dy: step)
        case 125 where manager.selectedID != nil: return manager.nudgeSelection(dx: 0, dy: -step)
        default: break
        }

        if e.characters == "?" { return ShortcutSheet.shared.toggle() }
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
        // While typing, ⌘Z / ⌘A / ⌘C… belong to the text.
        guard isDrawing, editing == nil else { return super.performKeyEquivalent(with: e) }
        let mods = e.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if mods.contains(.command), !mods.contains(.control), !mods.contains(.option),
           e.charactersIgnoringModifiers?.lowercased() == "z" {
            cancelInteraction()
            if mods.contains(.shift) { manager.redo() } else { manager.undo() }
            return true
        }
        // ⇧⌘C copies every note (it doesn't change the board, so a stroke or swipe in progress carries on).
        if mods.subtracting([.numericPad, .function, .capsLock]) == [.command, .shift],
           e.charactersIgnoringModifiers?.lowercased() == "c" {
            AppController.shared.copyNotes()
            return true
        }
        // ⌘C / ⌘V / ⌘D copy, paste and duplicate marks (when there's something to copy or paste).
        if mods.subtracting([.numericPad, .function, .capsLock]) == .command, interaction == nil {
            switch e.charactersIgnoringModifiers?.lowercased() {
            case "c": if manager.copySelection() { return true }
            case "v": if manager.paste() { return true }
            case "d": if manager.duplicateSelection() { return true }
            default: break
            }
        }
        return super.performKeyEquivalent(with: e)
    }
}
