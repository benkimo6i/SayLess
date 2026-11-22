import CoreGraphics
import Foundation
import Testing
@testable import SayLess

private func make(_ kind: AnnotationKind, _ s: CGPoint, _ e: CGPoint, width: CGFloat = 5) -> Annotation {
    Annotation(kind: kind, start: s, end: e, color: .red, width: width)
}

// MARK: - Constraints

@Test func shiftSnapsLinesTo45Degrees() {
    let e = Geometry.constrained(.line, start: .zero, end: CGPoint(x: 100, y: 10))
    #expect(abs(e.y) < 0.001)
    #expect(abs(e.x - hypot(100, 10)) < 0.001)

    let diag = Geometry.constrained(.arrow, start: .zero, end: CGPoint(x: 50, y: 40))
    #expect(abs(diag.x - diag.y) < 0.001)
}

@Test func shiftMakesSquaresKeepingDragDirection() {
    #expect(Geometry.constrained(.rectangle, start: .zero, end: CGPoint(x: -30, y: 50)) == CGPoint(x: -50, y: 50))
    #expect(Geometry.constrained(.ellipse, start: CGPoint(x: 10, y: 10), end: CGPoint(x: 40, y: -5)) == CGPoint(x: 40, y: -20))
}

@Test func tinyClicksAreIgnored() {
    #expect(!Geometry.isMeaningful(make(.arrow, .zero, CGPoint(x: 2, y: 2))))
    #expect(Geometry.isMeaningful(make(.arrow, .zero, CGPoint(x: 20, y: 0))))
    #expect(!Geometry.isMeaningful(make(.rectangle, .zero, CGPoint(x: 3, y: 3))))
    #expect(Geometry.isMeaningful(make(.ellipse, .zero, CGPoint(x: 30, y: 2))))
}

// MARK: - Paths

@Test func arrowTipLandsOnEndPoint() {
    let a = make(.arrow, CGPoint(x: 100, y: 100), CGPoint(x: 300, y: 100))
    let box = Geometry.path(for: a).boundingBoxOfPath
    #expect(abs(box.maxX - 300) < 3)  // rounded head corners may extend a hair past the tip
    #expect(box.minX < 100)           // round cap at the tail
}

@Test func pathsAreOffsetIntoCanvasCoordinates() {
    let a = make(.rectangle, CGPoint(x: 2000, y: 100), CGPoint(x: 2100, y: 200))
    let local = Geometry.path(for: a, origin: CGPoint(x: 1920, y: 0)).boundingBoxOfPath
    #expect(abs(local.midX - 130) < 0.5)
    #expect(abs(local.midY - 150) < 0.5)
}

// MARK: - Hit-testing (eraser)

@Test func eraserHitsLinesNearTheStroke() {
    let line = make(.line, .zero, CGPoint(x: 100, y: 0))
    #expect(Geometry.hits(CGPoint(x: 50, y: 6), line))
    #expect(!Geometry.hits(CGPoint(x: 50, y: 30), line))
    #expect(!Geometry.hits(CGPoint(x: 140, y: 0), line))
}

@Test func eraserHitsShapeOutlinesNotTheirInsides() {
    let rect = make(.rectangle, .zero, CGPoint(x: 200, y: 100))
    #expect(Geometry.hits(CGPoint(x: 100, y: 2), rect))
    #expect(!Geometry.hits(CGPoint(x: 100, y: 50), rect))

    let ellipse = make(.ellipse, .zero, CGPoint(x: 200, y: 100))
    #expect(Geometry.hits(CGPoint(x: 200, y: 50), ellipse))  // right edge
    #expect(Geometry.hits(CGPoint(x: 100, y: 99), ellipse))  // top edge
    #expect(!Geometry.hits(CGPoint(x: 100, y: 50), ellipse)) // center
    #expect(!Geometry.hits(CGPoint(x: 250, y: 50), ellipse)) // outside
}

// MARK: - Store: undo / redo / clear / persistence

@Test func undoRedoAndClear() {
    let store = AnnotationStore(fileURL: nil)
    let a = make(.arrow, .zero, CGPoint(x: 50, y: 0))
    let b = make(.ellipse, .zero, CGPoint(x: 50, y: 50))
    store.add(a)
    store.add(b)
    store.clear()
    #expect(store.annotations.isEmpty)

    store.undo()  // undo clear
    #expect(store.annotations == [a, b])
    store.undo()  // undo adding b
    #expect(store.annotations == [a])
    store.redo()
    #expect(store.annotations == [a, b])
    #expect(store.canRedo)  // the clear can still be redone
}

@Test func eraseIsOneUndoStep() {
    let store = AnnotationStore(fileURL: nil)
    let a = make(.line, .zero, CGPoint(x: 50, y: 0))
    let b = make(.line, CGPoint(x: 0, y: 10), CGPoint(x: 50, y: 10))
    let c = make(.line, CGPoint(x: 0, y: 20), CGPoint(x: 50, y: 20))
    [a, b, c].forEach(store.add)
    store.remove(ids: [a.id, c.id])
    #expect(store.annotations == [b])
    store.undo()
    #expect(store.annotations == [a, b, c])
}

@Test func annotationsSurviveRelaunch() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let url = dir.appendingPathComponent("annotations.json")
    defer { try? FileManager.default.removeItem(at: dir) }

    let first = AnnotationStore(fileURL: url)
    let a = Annotation(kind: .arrow, start: CGPoint(x: 10, y: 20), end: CGPoint(x: 300, y: 400),
                       color: RGBA(r: 0.1, g: 0.2, b: 0.3, a: 0.9), width: 8)
    first.add(a)
    first.saveNow()

    let relaunched = AnnotationStore(fileURL: url)
    #expect(relaunched.annotations == [a])
}

// MARK: - Editing

@Test func draggingAnArrowTipKeepsTheTailFixed() {
    let a = make(.arrow, CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0))
    #expect(Geometry.handleIndex(at: CGPoint(x: 98, y: 3), for: a) == 1)  // grabbed the tip
    let b = Geometry.reshaped(a, handle: 1, to: CGPoint(x: 100, y: 60), constrain: false)
    #expect(b.start == a.start)
    #expect(b.end == CGPoint(x: 100, y: 60))

    let snapped = Geometry.reshaped(a, handle: 1, to: CGPoint(x: 100, y: 10), constrain: true)
    #expect(abs(snapped.end.y) < 0.001)  // ⇧ snaps back to horizontal
}

@Test func draggingAShapeCornerKeepsTheOppositeCornerFixed() {
    let r = make(.rectangle, CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 50))
    // Handles go counter-clockwise from bottom-left; grab the top-right one (index 2).
    #expect(Geometry.handleIndex(at: CGPoint(x: 101, y: 49), for: r) == 2)
    let b = Geometry.reshaped(r, handle: 2, to: CGPoint(x: 150, y: 80), constrain: false)
    #expect(Geometry.rect(b) == CGRect(x: 0, y: 0, width: 150, height: 80))
    // Dragging past the fixed corner flips the shape instead of breaking it.
    let flipped = Geometry.reshaped(r, handle: 2, to: CGPoint(x: -40, y: -20), constrain: false)
    #expect(Geometry.rect(flipped) == CGRect(x: -40, y: -20, width: 40, height: 20))
}

@Test func clickPicksTheTopmostAnnotation() {
    let below = make(.line, CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0))
    let above = make(.line, CGPoint(x: 50, y: -50), CGPoint(x: 50, y: 50))
    #expect(Geometry.topmost(at: CGPoint(x: 50, y: 0), in: [below, above])?.id == above.id)
    #expect(Geometry.topmost(at: CGPoint(x: 10, y: 0), in: [below, above])?.id == below.id)
    #expect(Geometry.topmost(at: CGPoint(x: 10, y: 40), in: [below, above]) == nil)
}

@Test func moveAndRecolorAreUndoable() {
    let store = AnnotationStore(fileURL: nil)
    let a = make(.ellipse, .zero, CGPoint(x: 40, y: 40))
    store.add(a)

    let moved = Geometry.moved(a, dx: 10, dy: -5)
    store.update(moved)
    var recolored = moved
    recolored.color = .blue
    store.update(recolored)
    #expect(store.annotations == [recolored])

    store.undo()
    #expect(store.annotations == [moved])
    store.undo()
    #expect(store.annotations == [a])

    store.update(a)  // no change: shouldn't add an undo step
    store.undo()
    #expect(store.annotations.isEmpty)
}
