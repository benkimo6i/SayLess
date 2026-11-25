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

private func shape(_ kind: AnnotationKind, _ end: CGPoint = CGPoint(x: 100, y: 0), label: String? = nil) -> Annotation {
    Annotation(kind: kind, start: .zero, end: end, color: .red, width: 4, label: label)
}

@Test func erasingTheMiddleOfALineLeavesTwoLines() throws {
    let pieces = try #require(Geometry.erasing(shape(.line, label: "x"), at: CGPoint(x: 50, y: 0), radius: 8))
    #expect(pieces.map(\.kind) == [.line, .line])
    #expect(pieces.allSatisfy { $0.points == nil })
    #expect(pieces[0].start == .zero && pieces[0].end.x < 40)
    #expect(pieces[1].start.x > 60 && pieces[1].end == CGPoint(x: 100, y: 0))
    #expect(pieces[1].label == "x")
}

@Test func onlyThePieceReachingTheTipKeepsTheArrowhead() throws {
    let middle = try #require(Geometry.erasing(shape(.arrow), at: CGPoint(x: 50, y: 0), radius: 8))
    #expect(middle.map(\.kind) == [.line, .arrow])
    let tip = try #require(Geometry.erasing(shape(.arrow), at: CGPoint(x: 100, y: 0), radius: 8))
    #expect(tip.map(\.kind) == [.line])
}

@Test func cuttingARectangleOnceLeavesOneOpenOutline() throws {
    let r = shape(.rectangle, CGPoint(x: 200, y: 100), label: "box")
    let pieces = try #require(Geometry.erasing(r, at: CGPoint(x: 100, y: 0), radius: 8))  // bottom edge
    #expect(pieces.count == 2)
    #expect(pieces[0].kind == .pen && pieces[0].id == r.id && pieces[0].label == nil)
    // The label stays exactly where it was, as a standalone note.
    #expect(pieces[1].kind == .text && pieces[1].label == "box")
    #expect(LabelGeometry.labelRect(for: pieces[1]) == LabelGeometry.labelRect(for: r))
    let pts = try #require(pieces[0].points)
    #expect(pts.first!.x > 100 && pts.last!.x < 100)   // runs from right of the gap, round, to left of it
    #expect(Geometry.distance(from: CGPoint(x: 200, y: 50), to: pieces[0]) < 1)    // right edge still there
    #expect(Geometry.distance(from: CGPoint(x: 100, y: 0), to: pieces[0]) > 8)     // the gap
    // Cutting at the loop's starting corner works the same.
    #expect(try #require(Geometry.erasing(r, at: .zero, radius: 8)).filter { $0.kind == .pen }.count == 1)
}

@Test func cuttingAnEllipseTwiceLeavesTwoArcs() throws {
    let e = shape(.ellipse, CGPoint(x: 200, y: 100))
    let once = try #require(Geometry.erasing(e, at: CGPoint(x: 200, y: 50), radius: 8))   // right edge
    let twice = once.flatMap { Geometry.erasing($0, at: CGPoint(x: 0, y: 50), radius: 8) ?? [$0] }  // left edge
    #expect(twice.count == 2 && twice.allSatisfy { $0.kind == .pen })
    #expect(Geometry.erasing(e, at: CGPoint(x: 100, y: 50), radius: 8) == nil)  // the middle is empty
}

@Test func textAndMarkersAreNotPartlyErased() {
    var text = shape(.text, label: "hello")
    text.end = text.start
    #expect(Geometry.erasing(text, at: CGPoint(x: 5, y: 5), radius: 8) == nil)
    #expect(Geometry.erasing(shape(.marker), at: .zero, radius: 8) == nil)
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

@Test func anArrowsLabelStaysAtItsTail() throws {
    let arrow = shape(.arrow, CGPoint(x: 200, y: 0), label: "Click here")
    let before = LabelGeometry.labelRect(for: arrow)
    let middle = try #require(Geometry.erasing(arrow, at: CGPoint(x: 100, y: 0), radius: 8))
    #expect(middle.map(\.kind) == [.line, .arrow])
    #expect(middle[0].label == "Click here" && middle[1].label == nil)
    #expect(LabelGeometry.labelRect(for: middle[0]) == before)
    // Rubbing out the tail itself leaves the label behind as text, in place.
    let tail = try #require(Geometry.erasing(arrow, at: CGPoint(x: 10, y: 0), radius: 8))  // reaches the tail, not the pill
    #expect(tail.map(\.kind) == [.arrow, .text])
    #expect(LabelGeometry.labelRect(for: tail[1]) == before)
}

@Test func rubbingOverALabelRemovesJustTheLabel() throws {
    let box = shape(.rectangle, CGPoint(x: 200, y: 100), label: "Step 1")
    let pill = try #require(LabelGeometry.labelRect(for: box))
    let left = try #require(Geometry.erasing(box, at: CGPoint(x: pill.midX, y: pill.midY), radius: 8))
    #expect(left.count == 1 && left[0].kind == .rectangle && left[0].label == nil)
}

@Test func erasingInsideABigShapeSkipsTheOutline() {
    let box = shape(.rectangle, CGPoint(x: 2000, y: 1200))
    let ellipse = shape(.ellipse, CGPoint(x: 2000, y: 1200))
    #expect(Geometry.erasing(box, at: CGPoint(x: 1000, y: 600), radius: 8) == nil)
    #expect(Geometry.erasing(ellipse, at: CGPoint(x: 1000, y: 600), radius: 8) == nil)
    #expect(Geometry.erasing(ellipse, at: CGPoint(x: 1000, y: 1195), radius: 8) != nil)  // near the top edge
}
