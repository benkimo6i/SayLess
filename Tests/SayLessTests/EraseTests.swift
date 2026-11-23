import CoreGraphics
import Foundation
import Testing
@testable import SayLess

/// A straight pen stroke from (0,0) to (100,0), stored as just its two ends like a ⇧ stroke.
private func straightPen(label: String? = nil) -> Annotation {
    var a = Annotation(kind: .pen, start: .zero, end: CGPoint(x: 100, y: 0), color: .red, width: StrokeWidth.for(.pen), label: label)
    a.points = [.zero, CGPoint(x: 100, y: 0)]
    return a
}

@Test func densifyFillsLongGaps() {
    let pts = Geometry.densified([.zero, CGPoint(x: 10, y: 0)], spacing: 2)
    #expect(pts.count == 6)
    #expect(pts.last == CGPoint(x: 10, y: 0))
}

@Test func erasingTheMiddleSplitsAStrokeInTwo() throws {
    let a = straightPen(label: "here")
    let pieces = try #require(Geometry.erasing(a, at: CGPoint(x: 50, y: 0), radius: 8))
    #expect(pieces.count == 2)
    #expect(pieces[0].id == a.id)              // the first piece keeps the original id
    #expect(pieces[1].id != a.id)
    #expect(pieces[0].end.x < 40 && pieces[1].start.x > 60)
    #expect(pieces[0].label == nil && pieces[1].label == "here")  // the label stays at the stroke's end
}

@Test func erasingAnEndShortensTheStroke() throws {
    let pieces = try #require(Geometry.erasing(straightPen(), at: CGPoint(x: 100, y: 0), radius: 8))
    #expect(pieces.count == 1)
    #expect(pieces[0].start == .zero && pieces[0].end.x < 90)
}

@Test func erasingFarAwayLeavesTheStrokeAlone() {
    #expect(Geometry.erasing(straightPen(), at: CGPoint(x: 50, y: 40), radius: 8) == nil)
}

@Test func erasingAShortStrokeRemovesItAndLeavesNoCrumbs() throws {
    var a = straightPen()
    a.points = [.zero, CGPoint(x: 12, y: 0)]
    #expect(try #require(Geometry.erasing(a, at: CGPoint(x: 6, y: 0), radius: 8)).isEmpty)
}

@Test func onlyFreehandStrokesArePartlyErased() {
    let arrow = Annotation(kind: .arrow, start: .zero, end: CGPoint(x: 100, y: 0), color: .red, width: 4)
    #expect(Geometry.erasing(arrow, at: CGPoint(x: 50, y: 0), radius: 8) == nil)
}

@Test func aSwipeIsOneUndoStep() {
    let store = AnnotationStore(fileURL: nil)
    let a = straightPen()
    store.add(a)
    let pieces = Geometry.erasing(a, at: CGPoint(x: 50, y: 0), radius: 8)!
    store.setAll(pieces, actionName: "Erase")
    #expect(store.annotations.count == 2)
    store.undo()
    #expect(store.annotations == [a])
}
