import CoreGraphics
import Foundation
import Testing
@testable import SayLess

private func make(_ kind: AnnotationKind, _ s: CGPoint, _ e: CGPoint, label: String? = nil) -> Annotation {
    Annotation(kind: kind, start: s, end: e, color: .red, width: StrokeWidth.for(kind), label: label)
}

// MARK: - Saved boards

@Test func boardsSavedBeforeLabelsStillLoad() throws {
    // Phase 1/2 files have no label, points or number keys.
    let json = #"[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","kind":"arrow","start":[1,2],"end":[3,4],"color":{"r":1,"g":0,"b":0,"a":1},"width":4}]"#
    let list = try JSONDecoder().decode([Annotation].self, from: Data(json.utf8))
    #expect(list.count == 1)
    #expect(list[0].label == nil && list[0].points == nil && list[0].number == nil)
}

@Test func labelsTextMarkersAndStrokesSurviveRelaunch() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let url = dir.appendingPathComponent("annotations.json")
    defer { try? FileManager.default.removeItem(at: dir) }

    var marker = make(.marker, CGPoint(x: 50, y: 50), CGPoint(x: 50, y: 50), label: "Start here")
    marker.number = 3
    var pen = make(.pen, .zero, CGPoint(x: 20, y: 5))
    pen.points = [.zero, CGPoint(x: 10, y: 8), CGPoint(x: 20, y: 5)]
    let list = [make(.rectangle, .zero, CGPoint(x: 80, y: 40), label: "Bug"),
                make(.text, CGPoint(x: 300, y: 300), CGPoint(x: 300, y: 300), label: "Two\nlines"),
                marker, pen]
    let first = AnnotationStore(fileURL: url)
    list.forEach(first.add)
    first.saveNow()
    #expect(AnnotationStore(fileURL: url).annotations == first.annotations)
    #expect(first.annotations.compactMap(\.noteOrder) == [1, 2, 3])  // the labels got note numbers
}

// MARK: - Text layout

@Test func longTextWrapsAndEmptyTextKeepsOneLine() {
    let one = TextLayout.layout("Hi")
    #expect(one.size.height == TextLayout.lineHeight)
    let long = TextLayout.layout(String(repeating: "this label is long ", count: 10))
    #expect(long.size.width <= TextLayout.maxWidth)
    #expect(long.size.height > one.size.height * 2)
    #expect(TextLayout.layout("").size.height == TextLayout.lineHeight)
    #expect(!TextLayout.layout("Hi").path.isEmpty)
}

// MARK: - Label placement

@Test func arrowLabelSitsPastTheTail() {
    // Tip at (300,100), tail at (100,100): the label goes left of the tail, vertically centered on it.
    let a = make(.arrow, CGPoint(x: 100, y: 100), CGPoint(x: 300, y: 100), label: "Why?")
    let r = LabelGeometry.labelRect(for: a)!
    #expect(abs(r.maxX - (100 - LabelGeometry.gap)) < 0.5)
    #expect(abs(r.midY - 100) < 0.5)
}

@Test func shapeLabelSitsAboveTheTopLeftCorner() {
    let rect = make(.rectangle, CGPoint(x: 10, y: 10), CGPoint(x: 210, y: 110), label: "Header")
    let r = LabelGeometry.labelRect(for: rect)!
    #expect(r.minX == 10)
    #expect(r.minY == 110 + LabelGeometry.gap)
    #expect(LabelGeometry.labelRect(for: make(.rectangle, .zero, CGPoint(x: 5, y: 5))) == nil)  // no label
}

@Test func textPillHangsFromItsStartPoint() {
    let t = make(.text, CGPoint(x: 100, y: 500), CGPoint(x: 100, y: 500), label: "Note")
    let r = LabelGeometry.labelRect(for: t)!
    #expect(r.minX == 100 && r.maxY == 500)
    #expect(Geometry.hits(CGPoint(x: r.midX, y: r.midY), t))
    #expect(!Geometry.hits(CGPoint(x: r.maxX + 20, y: r.midY), t))
}

@Test func clickingALabelSelectsItsShape() {
    let rect = make(.rectangle, .zero, CGPoint(x: 200, y: 100), label: "Header")
    let label = LabelGeometry.labelRect(for: rect)!
    #expect(Geometry.topmost(at: CGPoint(x: label.midX, y: label.midY), in: [rect])?.id == rect.id)
}

// MARK: - Markers

@Test func markersCountUpFromTheHighestNumber() {
    var list: [Annotation] = []
    #expect(Geometry.nextMarkerNumber(in: list) == 1)
    var m = make(.marker, .zero, .zero)
    m.number = 4
    list.append(m)
    list.append(make(.arrow, .zero, CGPoint(x: 9, y: 9)))
    #expect(Geometry.nextMarkerNumber(in: list) == 5)
    #expect(Geometry.hits(CGPoint(x: 5, y: 5), m))
    #expect(!Geometry.hits(CGPoint(x: 40, y: 0), m))
}

// MARK: - Freehand

@Test func freehandStrokesHitMoveAndIgnoreDots() {
    var pen = make(.pen, .zero, CGPoint(x: 100, y: 0))
    pen.points = [.zero, CGPoint(x: 50, y: 20), CGPoint(x: 100, y: 0)]
    #expect(Geometry.hits(CGPoint(x: 50, y: 24), pen))
    #expect(!Geometry.hits(CGPoint(x: 50, y: -20), pen))

    let moved = Geometry.moved(pen, dx: 10, dy: 10)
    #expect(moved.points == [CGPoint(x: 10, y: 10), CGPoint(x: 60, y: 30), CGPoint(x: 110, y: 10)])

    var dot = make(.highlighter, .zero, .zero)
    dot.points = [.zero, CGPoint(x: 1, y: 1)]
    #expect(!Geometry.isMeaningful(dot))
    #expect(Geometry.handles(pen).isEmpty)
}

@Test func shiftMakesHighlighterStraight() {
    let e = Geometry.constrained(.highlighter, start: .zero, end: CGPoint(x: 200, y: 12))
    #expect(abs(e.y) < 0.001)
}

@Test func arrowLabelsHugTheTailAndGrowAwayFromIt() throws {
    // A diagonal arrow pointing down-right: its tail is at (0,0), so the label sits up and to the left.
    var a = make(.arrow, .zero, CGPoint(x: 100, y: -100))
    a.label = "Hi"
    let short = try #require(LabelGeometry.labelRect(for: a))
    a.label = "A much longer label typed out"
    let long = try #require(LabelGeometry.labelRect(for: a))
    #expect(short.maxX == long.maxX && short.minY == long.minY)   // the corner by the tail doesn't move
    #expect(Geometry.rectDistance(.zero, long) < 12)              // and stays close however wide it gets
    // Pointing straight right: the pill is beside the tail, centered on it.
    var flat = make(.arrow, .zero, CGPoint(x: -100, y: 0))
    flat.label = "Here"
    let r = try #require(LabelGeometry.labelRect(for: flat))
    #expect(r.minX > 0 && r.minX < 12 && abs(r.midY) < 0.5)
}
