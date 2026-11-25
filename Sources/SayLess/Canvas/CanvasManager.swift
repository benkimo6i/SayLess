import AppKit

extension Notification.Name {
    /// Posted whenever anything the toolbar or menu shows may have changed.
    static let sayLessStateChanged = Notification.Name("SayLessStateChanged")
}

/// Owns the drawing state (mode, tool, color, selection), the annotation store,
/// and one canvas window per display, created only while there's something to show.
final class CanvasManager {
    static let shared = CanvasManager()

    let store = AnnotationStore(fileURL: AnnotationStore.defaultURL)
    private(set) var isDrawing = false
    private(set) var annotationsVisible = true
    private var canvases: [CanvasWindow] = []
    private let defaults = UserDefaults.standard

    var tool: Tool {
        willSet { finishEditingEverywhere() }
        didSet {
            defaults.set(tool.rawValue, forKey: "draw.tool")
            if tool == .eraser { selectedID = nil }
            canvases.forEach { $0.canvasView.refreshCursor() }
            notify()
        }
    }

    /// Color for the next annotation. Starts as the default color (Settings) on every launch.
    private(set) var color: RGBA = Settings.defaultColor

    func resetColorToDefault() {
        color = Settings.defaultColor
        notify()
    }

    /// The annotation being edited (draw mode only). Selection handles never show outside draw mode,
    /// so they can't end up in a screenshot.
    var selectedID: UUID? {
        didSet {
            guard selectedID != oldValue else { return }
            syncCanvases()
            notify()
        }
    }

    var selected: Annotation? { store.annotation(selectedID) }

    /// What the toolbar highlights: the selected annotation's color, or the color for the next one.
    var effectiveColor: RGBA { selected?.color ?? color }

    private init() {
        // Remember the last drawing tool, but never start a session holding the eraser.
        let savedTool = Tool(rawValue: defaults.string(forKey: "draw.tool") ?? "") ?? .arrow
        tool = savedTool == .eraser ? .arrow : savedTool
        store.observe { [weak self] in self?.storeChanged() }
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.rebuildCanvases() }
    }

    /// Shows saved annotations from the last session.
    func start() { syncCanvases() }

    // MARK: - Modes

    func toggleDrawing() { setDrawing(!isDrawing) }

    func setDrawing(_ on: Bool) {
        guard on != isDrawing else { return }
        isDrawing = on
        if on {
            annotationsVisible = true
        } else {
            finishEditingEverywhere()  // keep whatever was being typed
            selectedID = nil
            canvases.forEach { $0.canvasView.cancelInteraction() }
            NSCursor.arrow.set()
        }
        syncCanvases()
        if on {
            NSApp.activate()
            let mouse = NSEvent.mouseLocation
            (canvases.first { $0.frame.contains(mouse) } ?? canvases.first)?.makeKeyAndOrderFront(nil)
        } else if NSApp.isActive {
            NSApp.deactivate()  // hand focus back to the app you were annotating
        }
        notify()
    }

    func setAnnotationsVisible(_ visible: Bool) {
        guard visible != annotationsVisible else { return }
        annotationsVisible = visible
        if !visible { setDrawing(false) }
        syncCanvases()
        notify()
    }

    // MARK: - Editing

    /// Recolors the selection if there is one; otherwise sets the color for the next annotation.
    func pickColor(_ c: RGBA) {
        if var a = selected {
            a.color = c
            store.update(a, actionName: "Recolor")
        } else {
            color = c
            notify()
        }
    }

    func deleteSelection() {
        guard let id = selectedID else { return }
        store.remove(ids: [id])
    }

    func nudgeSelection(dx: CGFloat, dy: CGFloat) {
        guard let a = selected else { return }
        store.update(Geometry.moved(a, dx: dx, dy: dy), actionName: "Move")
    }

    // MARK: - Copy, paste, duplicate (SayLess's own clipboard, so the system one is left alone)

    private var copied: Annotation?
    private var pasteCount = 0
    static let pasteOffset: CGFloat = 16

    /// Returns false when nothing is selected.
    func copySelection() -> Bool {
        guard let a = selected else { return false }
        copied = a
        pasteCount = 0
        return true
    }

    /// Pastes a copy of the copied mark, a step further down-right each time. False if nothing was copied.
    func paste() -> Bool {
        guard let a = copied else { return false }
        pasteCount += 1
        addCopy(of: a, offset: Self.pasteOffset * CGFloat(pasteCount), actionName: "Paste")
        return true
    }

    /// Duplicates the selection just down-right of it. False when nothing is selected.
    func duplicateSelection() -> Bool {
        guard let a = selected else { return false }
        addCopy(of: a, offset: Self.pasteOffset, actionName: "Duplicate")
        return true
    }

    private func addCopy(of a: Annotation, offset d: CGFloat, actionName: String) {
        var b = Geometry.moved(a, dx: d, dy: -d)
        b.id = UUID()
        b.noteOrder = nil  // a copy is written now, so it's numbered last
        if b.kind == .marker { b.number = Geometry.nextMarkerNumber(in: store.annotations) }
        store.add(b, actionName: actionName)
        selectedID = b.id
    }

    /// Finishes typing a label on any display. Returns true if something was being typed.
    @discardableResult
    func finishEditingEverywhere() -> Bool {
        canvases.reduce(false) { was, c in c.canvasView.finishEditing() || was }
    }

    /// Copies every note, one per line: marker captions as numbered steps, then the rest as bullets. Returns how many.
    @discardableResult
    func copyNotes() -> Int {
        finishEditingEverywhere()  // include whatever is being typed
        let notes = Notes.ordered(store.annotations)
        guard !notes.isEmpty else { return 0 }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(Notes.clipboardText(store.annotations), forType: .string)
        return notes.count
    }

    func undo() { store.undo() }
    func redo() { store.redo() }
    func clear() { store.clear() }

    // MARK: - Canvases

    private var needsCanvases: Bool {
        isDrawing || (annotationsVisible && !store.annotations.isEmpty)
    }

    private func syncCanvases() {
        guard needsCanvases else {
            canvases.forEach { $0.close() }
            canvases = []
            return
        }
        if canvases.isEmpty { canvases = NSScreen.screens.map(CanvasWindow.init(screen:)) }
        let selection = isDrawing ? selected : nil
        for c in canvases {
            c.ignoresMouseEvents = !isDrawing
            c.canvasView.isDrawing = isDrawing
            c.canvasView.render(store.annotations)
            c.canvasView.renderSelection(selection)
            c.orderFrontRegardless()
        }
    }

    /// Displays were added, removed or rearranged.
    private func rebuildCanvases() {
        canvases.forEach { $0.close() }
        canvases = []
        syncCanvases()
        if isDrawing {
            let mouse = NSEvent.mouseLocation
            (canvases.first { $0.frame.contains(mouse) } ?? canvases.first)?.makeKeyAndOrderFront(nil)
        }
    }

    private func storeChanged() {
        if selectedID != nil, selected == nil { selectedID = nil }  // erased, cleared or undone away
        syncCanvases()
        notify()
    }

    private func notify() {
        NotificationCenter.default.post(name: .sayLessStateChanged, object: nil)
    }
}
