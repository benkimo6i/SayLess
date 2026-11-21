import AppKit

extension Notification.Name {
    /// Posted whenever anything the toolbar or menu shows may have changed.
    static let sayLessStateChanged = Notification.Name("SayLessStateChanged")
}

/// Owns the drawing state (mode, tool, color, width), the annotation store,
/// and one canvas window per display, created only while there's something to show.
final class CanvasManager {
    static let shared = CanvasManager()

    let store = AnnotationStore(fileURL: AnnotationStore.defaultURL)
    private(set) var isDrawing = false
    private(set) var annotationsVisible = true
    private var canvases: [CanvasWindow] = []
    private let defaults = UserDefaults.standard

    var tool: Tool {
        didSet {
            defaults.set(tool.rawValue, forKey: "draw.tool")
            for c in canvases { c.invalidateCursorRects(for: c.canvasView) }
            notify()
        }
    }

    /// Starts as red on every launch; any palette or custom color can be picked per annotation.
    var color: RGBA = .red { didSet { notify() } }

    var width: CGFloat {
        didSet {
            defaults.set(Double(width), forKey: "draw.width")
            notify()
        }
    }

    private init() {
        tool = Tool(rawValue: defaults.string(forKey: "draw.tool") ?? "") ?? .arrow
        let savedWidth = defaults.double(forKey: "draw.width")
        width = savedWidth > 0 ? CGFloat(savedWidth) : StrokeWidth.standard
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
            canvases.forEach { $0.canvasView.cancelInteraction() }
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

    func stepWidth(_ delta: Int) {
        let options = StrokeWidth.options
        let i = options.firstIndex(of: width) ?? options.firstIndex(of: StrokeWidth.standard)!
        width = options[max(0, min(options.count - 1, i + delta))]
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
        for c in canvases {
            c.ignoresMouseEvents = !isDrawing
            c.canvasView.isDrawing = isDrawing
            c.canvasView.render(store.annotations)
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
        syncCanvases()
        notify()
    }

    private func notify() {
        NotificationCenter.default.post(name: .sayLessStateChanged, object: nil)
    }
}
