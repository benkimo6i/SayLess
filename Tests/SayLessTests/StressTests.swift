import CoreGraphics
import Foundation
import Testing
@testable import SayLess

// Stress and edge-case tests: big boards, long undo chains, persistence round trips, degenerate shapes.

private func make(_ kind: AnnotationKind, _ s: CGPoint, _ e: CGPoint) -> Annotation {
    Annotation(kind: kind, start: s, end: e, color: .red, width: StrokeWidth.for(kind))
}

/// A wiggly pen stroke with `n` points.
private func scribble(_ n: Int, at y: CGFloat = 0) -> Annotation {
    let pts = (0..<n).map { i in CGPoint(x: CGFloat(i) * 2, y: y + sin(CGFloat(i) / 5) * 20) }
    var a = make(.pen, pts.first!, pts.last!)
    a.points = pts
    return a
}

private func tempURL() -> URL {
    FileManager.default.temporaryDirectory
        .appendingPathComponent("sayless-test-\(UUID().uuidString)", isDirectory: true)
        .appendingPathComponent("annotations.json")
}

// MARK: - Big boards

@Test func manyMarksAddUndoAndRedo() {
    let store = AnnotationStore(fileURL: nil)
    for i in 0..<150 { store.add(make(.rectangle, CGPoint(x: i, y: i), CGPoint(x: i + 50, y: i + 50))) }
    #expect(store.annotations.count == 150)
    for _ in 0..<150 { store.undo() }
    #expect(store.annotations.isEmpty)
    #expect(!store.canUndo)
    for _ in 0..<150 { store.redo() }
    #expect(store.annotations.count == 150)
}

@Test func undoHistoryIsCappedButStaysConsistent() {
    let store = AnnotationStore(fileURL: nil)
    for i in 0..<260 { store.add(make(.line, CGPoint(x: i, y: 0), CGPoint(x: i, y: 40))) }
    var undone = 0
    while store.canUndo { store.undo(); undone += 1 }
    #expect(undone == 200)                       // levelsOfUndo
    #expect(store.annotations.count == 60)       // the oldest 60 can't be undone, but nothing is lost
    while store.canRedo { store.redo() }
    #expect(store.annotations.count == 260)
}

@Test func hitTestingABusyBoardIsFast() {
    // 200 long scribbles (1,000 points each) under the cursor: mouseMoved runs this every event.
    let list = (0..<200).map { scribble(1000, at: CGFloat($0) * 3) }
    let clock = ContinuousClock()
    let elapsed = clock.measure {
        for x in stride(from: 0, to: 2000, by: 100) { _ = Geometry.topmost(at: CGPoint(x: x, y: 5000), in: list) }
    }
    // 20 misses (the worst case: every segment is checked) should stay well under a frame each.
    #expect(elapsed < .milliseconds(20 * 16))
}

@Test func erasingAcrossAHugeStrokeLeavesSanePieces() {
    let a = scribble(5000)
    var pieces = [a]
    for x in stride(from: 100, to: 9000, by: 400) {
        pieces = pieces.flatMap { Geometry.erasing($0, at: CGPoint(x: CGFloat(x), y: 0), radius: 8) ?? [$0] }
    }
    #expect(pieces.count > 10)
    #expect(Set(pieces.map(\.id)).count == pieces.count)   // every piece is a separate mark
    #expect(pieces.allSatisfy { ($0.points?.count ?? 0) >= 3 })
}

// MARK: - Persistence

@Test func boardSurvivesARelaunch() throws {
    let url = tempURL()
    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

    let store = AnnotationStore(fileURL: url)
    var labeled = make(.arrow, CGPoint(x: 10, y: 10), CGPoint(x: 200, y: 80))
    labeled.label = "Fix this 👀\nsecond line — עברית"
    var marker = make(.marker, CGPoint(x: 400, y: 400), CGPoint(x: 400, y: 400))
    marker.number = 7
    for a in [labeled, marker, scribble(500)] { store.add(a) }
    store.saveNow()

    let reloaded = AnnotationStore(fileURL: url)
    #expect(reloaded.annotations == store.annotations)
}

@Test func unreadableBoardIsKeptAsideNotOverwritten() throws {
    let url = tempURL()
    let dir = url.deletingLastPathComponent()
    defer { try? FileManager.default.removeItem(at: dir) }
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try Data("{ not json".utf8).write(to: url)

    let store = AnnotationStore(fileURL: url)
    #expect(store.annotations.isEmpty)
    store.add(make(.line, .zero, CGPoint(x: 50, y: 0)))
    store.saveNow()

    let backups = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.hasPrefix("annotations.unreadable") }
    #expect(backups.count == 1)
}

// MARK: - Degenerate input

@Test func degenerateShapesDontProduceNaNs() {
    let p = CGPoint(x: 100, y: 100)
    for kind in AnnotationKind.allCases {
        var a = make(kind, p, p)
        if kind.isFreehand { a.points = [p] }
        if kind == .marker { a.number = 1 }
        if kind == .text { a.label = "x" }
        let d = Geometry.distance(from: CGPoint(x: 120, y: 90), to: a)
        #expect(d.isFinite, "distance to a zero-size \(kind)")
        let box = Geometry.path(for: a).boundingBoxOfPath
        #expect(box.isNull || (box.minX.isFinite && box.width.isFinite), "path of a zero-size \(kind)")
        _ = Geometry.reshaped(a, handle: 0, to: CGPoint(x: 150, y: 150), constrain: true)
    }
}

@Test func emptyAndWhitespaceLabelsAreDropped() {
    var a = make(.text, .zero, .zero)
    a.label = "   \n  "
    #expect(!Geometry.isMeaningful(a))
}

@Test func veryLongLabelsWrapAndStayBounded() {
    let text = String(repeating: "word ", count: 2000)
    let size = LabelGeometry.pillSize(text)
    #expect(size.width <= TextLayout.maxWidth + LabelGeometry.padX * 2 + 1)
    #expect(size.height > 100)
    let oneLongWord = String(repeating: "x", count: 5000)
    #expect(LabelGeometry.pillSize(oneLongWord).width <= TextLayout.maxWidth + LabelGeometry.padX * 2 + 1)
}

@Test func markerNumbersKeepCountingAfterDeletes() {
    var list: [Annotation] = []
    for _ in 0..<99 {
        var m = make(.marker, .zero, .zero)
        m.number = Geometry.nextMarkerNumber(in: list)
        list.append(m)
    }
    list.removeFirst(50)
    #expect(Geometry.nextMarkerNumber(in: list) == 100)
    let wide = LabelGeometry.markerPaths(for: list.last!, origin: .zero)
    #expect(wide.glyphs.boundingBoxOfPath.width > 0)
}
