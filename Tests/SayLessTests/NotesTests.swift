import CoreGraphics
import Foundation
import Testing
@testable import SayLess

private func mark(_ kind: AnnotationKind = .rectangle, _ label: String? = nil, x: CGFloat = 0) -> Annotation {
    var a = Annotation(kind: kind, start: CGPoint(x: x, y: 0), end: CGPoint(x: x + 50, y: 50), color: .red,
                       width: StrokeWidth.for(kind))
    a.label = label
    return a
}

private func order(_ store: AnnotationStore) -> [UUID] { Notes.ordered(store.annotations).map(\.id) }

private func labeled(_ store: AnnotationStore, _ a: Annotation, _ text: String?) {
    var b = store.annotation(a.id)!
    b.label = text
    store.update(b, actionName: "Label")
}

@Test func notesAreListedInTheOrderTheyWereWritten() {
    let store = AnnotationStore(fileURL: nil)
    let first = mark(x: 0), second = mark(x: 100), third = mark(.text, "Standalone", x: 200)
    [first, second, third].forEach { store.add($0) }   // the text note is written first
    labeled(store, second, "Second mark, labeled next")
    labeled(store, first, "First mark, labeled last")
    #expect(Notes.clipboardText(store.annotations) == """
    - Standalone
    - Second mark, labeled next
    - First mark, labeled last
    """)
}

@Test func movingANoteKeepsItsPlace() {
    let store = AnnotationStore(fileURL: nil)
    let a = mark(.arrow, "A"), b = mark(.arrow, "B", x: 300)
    [a, b].forEach { store.add($0) }
    store.update(Geometry.moved(store.annotation(a.id)!, dx: 900, dy: -400), actionName: "Move")
    #expect(order(store) == [a.id, b.id])
}

@Test func removingANoteClosesTheGapAndRewritingItGoesLast() {
    let store = AnnotationStore(fileURL: nil)
    let a = mark(.rectangle, "A"), b = mark(.rectangle, "B"), c = mark(.rectangle, "C")
    [a, b, c].forEach { store.add($0) }
    labeled(store, a, nil)
    #expect(order(store) == [b.id, c.id])
    labeled(store, a, "A again")
    #expect(order(store) == [b.id, c.id, a.id])
    store.undo()
    store.undo()
    #expect(order(store) == [a.id, b.id, c.id])
}

@Test func copiesAreListedLast() {
    // What CanvasManager.addCopy does (a copy drops its noteOrder), without touching the app's real board.
    let store = AnnotationStore(fileURL: nil)
    let original = mark(.rectangle, "Original")
    store.add(original)
    store.add(mark(.rectangle, "Later"))
    var copy = Geometry.moved(store.annotation(original.id)!, dx: 16, dy: -16)
    copy.id = UUID()
    copy.noteOrder = nil
    store.add(copy)
    #expect(Notes.clipboardText(store.annotations) == "- Original\n- Later\n- Original")
}

@Test func eachNoteIsOneLine() {
    #expect(Notes.oneLine("  Fix the\npadding\n\n  here ") == "Fix the padding here")
    let list = Notes.normalized([mark(.text, "Line one\nline two"), mark(.rectangle, "   "), mark()])
    #expect(Notes.clipboardText(list) == "- Line one line two")   // blank and missing labels aren't notes
}

@Test func boardsSavedBeforeNotesListInDrawingOrder() throws {
    // A board from 4e74e25: labels but no noteOrder.
    let json = #"{"version":1,"annotations":[\#((0..<3).map { i in #"{"id":"\#(UUID().uuidString)","kind":"rectangle","start":[\#(i * 10),0],"end":[50,50],"color":{"r":1,"g":0,"b":0,"a":1},"width":4,"label":"Old \#(i)"}"# }.joined(separator: ","))]}"#
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("sayless-notes-\(UUID().uuidString).json")
    defer { try? FileManager.default.removeItem(at: url) }
    try Data(json.utf8).write(to: url)
    let store = AnnotationStore(fileURL: url)
    #expect(Notes.clipboardText(store.annotations) == "- Old 0\n- Old 1\n- Old 2")
}

@Test func labelsOnScreenStayPlain() {
    // The numbers are only in the copied list; a note's pill is just its text.
    #expect(LabelGeometry.labelRect(for: mark(.rectangle, "Fix this"))!.size == LabelGeometry.pillSize("Fix this"))
}

private func marker(_ n: Int, _ label: String?, x: CGFloat = 0) -> Annotation {
    var a = mark(.marker, label, x: x)
    a.number = n
    return a
}

@Test func markerCaptionsAreNumberedStepsAndTheRestAreBulletsAfter() {
    let store = AnnotationStore(fileURL: nil)
    store.add(mark(.arrow, "Button is too wide"))          // written first, but not a step
    store.add(marker(3, "Toggle Dark Mode"))
    store.add(marker(2, nil))                               // no caption: skipped, so the list jumps 1 → 3
    store.add(mark(.text, "Wrong font here"))
    store.add(marker(1, "Click Settings"))
    #expect(Notes.clipboardText(store.annotations) == """
    1. Click Settings
    3. Toggle Dark Mode
    - Button is too wide
    - Wrong font here
    """)
}
