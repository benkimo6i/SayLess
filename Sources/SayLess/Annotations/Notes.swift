import Foundation

/// Notes are the text on the board (labels and standalone text). Copy Notes puts them on the clipboard:
/// marker captions as numbered steps, everything else as bullets in the order it was written.
enum Notes {
    static func isNote(_ a: Annotation) -> Bool {
        !(a.label ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Gives every new note the next `noteOrder` and clears it from marks that no longer have text,
    /// so a label that's removed and written again counts as new. Boards saved before notes existed
    /// get their numbers in drawing order.
    static func normalized(_ list: [Annotation]) -> [Annotation] {
        var next = (list.compactMap { isNote($0) ? $0.noteOrder : nil }.max() ?? 0) + 1
        return list.map { a in
            var b = a
            if !isNote(a) {
                b.noteOrder = nil
            } else if a.noteOrder == nil {
                b.noteOrder = next
                next += 1
            }
            return b
        }
    }

    /// Notes in number order (ties, which shouldn't happen, fall back to drawing order).
    static func ordered(_ list: [Annotation]) -> [Annotation] {
        list.enumerated()
            .filter { isNote($0.element) }
            .sorted { ($0.element.noteOrder ?? .max, $0.offset) < ($1.element.noteOrder ?? .max, $1.offset) }
            .map(\.element)
    }

    /// The clipboard text, one line per note with a note's own line breaks joined. Captioned markers come first,
    /// under the number on their dot ("1. Click Settings"), so the list matches the screenshot even with gaps.
    /// Every other note follows as a bullet ("- Button is too wide") in the order it was written.
    static func clipboardText(_ list: [Annotation]) -> String {
        let notes = ordered(list)
        let steps = notes.filter { $0.kind == .marker && $0.number != nil }
        let sorted = steps.enumerated().sorted { ($0.element.number!, $0.offset) < ($1.element.number!, $1.offset) }
        let numbered = sorted.map { "\($0.element.number!). \(oneLine($0.element.label ?? ""))" }
        let stepIDs = Set(steps.map(\.id))
        let bullets = notes.filter { !stepIDs.contains($0.id) }.map { "- \(oneLine($0.label ?? ""))" }
        return (numbered + bullets).joined(separator: "\n")
    }

    static func oneLine(_ s: String) -> String {
        s.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
