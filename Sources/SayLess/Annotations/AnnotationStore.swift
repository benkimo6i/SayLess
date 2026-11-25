import Foundation

/// The single source of truth for annotations: undo/redo and autosave to disk.
/// Annotations survive quitting and relaunching; only `clear()` removes them (and that can be undone).
final class AnnotationStore {
    private(set) var annotations: [Annotation] = []
    let undoManager: UndoManager = {
        let u = UndoManager()
        u.groupsByEvent = false  // explicit groups: one undo step per action, and works without a run loop (tests)
        u.levelsOfUndo = 200
        return u
    }()

    private let fileURL: URL?
    private var observers: [() -> Void] = []
    private var pendingSave: DispatchWorkItem?

    static var defaultURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SayLess", isDirectory: true)
            .appendingPathComponent("annotations.json")
    }

    /// `fileURL: nil` keeps everything in memory (used by tests).
    init(fileURL: URL?) {
        self.fileURL = fileURL
        load()
    }

    var canUndo: Bool { undoManager.canUndo }
    var canRedo: Bool { undoManager.canRedo }

    func observe(_ handler: @escaping () -> Void) { observers.append(handler) }

    // MARK: - Edits (each is one undo step)

    func add(_ a: Annotation) { add(a, actionName: "Draw") }

    func add(_ a: Annotation, actionName: String) {
        replace(with: annotations + [a], actionName: actionName)
    }

    /// Replaces the annotation with the same id (move, reshape, recolor).
    func update(_ a: Annotation, actionName: String = "Edit") {
        guard let i = annotations.firstIndex(where: { $0.id == a.id }), annotations[i] != a else { return }
        var new = annotations
        new[i] = a
        replace(with: new, actionName: actionName)
    }

    func annotation(_ id: UUID?) -> Annotation? {
        guard let id else { return nil }
        return annotations.first { $0.id == id }
    }

    func remove(ids: Set<UUID>) {
        let kept = annotations.filter { !ids.contains($0.id) }
        guard kept.count != annotations.count else { return }
        replace(with: kept, actionName: "Erase")
    }

    /// Replaces every annotation at once, as one undo step (e.g. an eraser swipe that cut some strokes).
    func setAll(_ new: [Annotation], actionName: String) {
        guard new != annotations else { return }
        replace(with: new, actionName: actionName)
    }

    func clear() {
        guard !annotations.isEmpty else { return }
        replace(with: [], actionName: "Clear")
    }

    func undo() { if undoManager.canUndo { undoManager.undo() } }
    func redo() { if undoManager.canRedo { undoManager.redo() } }

    private func replace(with new: [Annotation], actionName: String) {
        let old = annotations
        let new = Notes.normalized(new)
        let grouping = !undoManager.isUndoing && !undoManager.isRedoing
        if grouping { undoManager.beginUndoGrouping() }
        undoManager.registerUndo(withTarget: self) { $0.replace(with: old, actionName: actionName) }
        undoManager.setActionName(actionName)
        if grouping { undoManager.endUndoGrouping() }
        annotations = new
        observers.forEach { $0() }
        scheduleSave()
    }

    // MARK: - Persistence

    private struct SavedBoard: Codable {
        var version = 1
        var annotations: [Annotation]
    }

    private func load() {
        guard let fileURL, let data = try? Data(contentsOf: fileURL) else { return }
        do {
            annotations = Notes.normalized(try JSONDecoder().decode(SavedBoard.self, from: data).annotations)
        } catch {
            // Corrupt, or written by a newer SayLess: keep it aside instead of overwriting it on the next save.
            let stamp = Int(Date().timeIntervalSince1970)
            let aside = fileURL.deletingLastPathComponent().appendingPathComponent("annotations.unreadable-\(stamp).json")
            try? FileManager.default.moveItem(at: fileURL, to: aside)
            NSLog("SayLess: could not read annotations (\(error)); moved them to \(aside.path)")
        }
    }

    private func scheduleSave() {
        guard fileURL != nil else { return }
        pendingSave?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.saveNow() }
        pendingSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    func saveNow() {
        pendingSave?.cancel()
        pendingSave = nil
        guard let fileURL else { return }
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(SavedBoard(annotations: annotations))
            try data.write(to: fileURL, options: .atomic)
        } catch {
            NSLog("SayLess: could not save annotations: \(error)")
        }
    }
}
