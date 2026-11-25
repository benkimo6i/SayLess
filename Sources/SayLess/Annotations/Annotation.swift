import CoreGraphics
import Foundation

/// The kinds of marks that can be drawn on the screen.
enum AnnotationKind: String, Codable, CaseIterable {
    case arrow, line, rectangle, ellipse
    case pen, highlighter   // freehand: uses `points`
    case text               // a standalone label: `label` at `start` (its top-left corner)
    case marker             // a numbered dot: `number` centered on `start`

    var isFreehand: Bool { self == .pen || self == .highlighter }
}

/// A Codable sRGB color.
struct RGBA: Codable, Equatable, Hashable {
    var r: Double
    var g: Double
    var b: Double
    var a: Double = 1

    var cgColor: CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }

    static let red    = RGBA(r: 1.00, g: 0.23, b: 0.19)
    static let yellow = RGBA(r: 1.00, g: 0.80, b: 0.00)
    static let blue   = RGBA(r: 0.00, g: 0.48, b: 1.00)

    /// Text drawn on top of this color: white, or near-black on light colors like yellow.
    var contrasting: RGBA {
        let luminance = 0.2126 * r + 0.7152 * g + 0.0722 * b
        return luminance > 0.6 ? RGBA(r: 0.1, g: 0.1, b: 0.1) : RGBA(r: 1, g: 1, b: 1)
    }

    /// Toolbar palette, in order (keys 1–3 in draw mode). Distinct, colorblind-friendly and easy to name
    /// when describing a screenshot ("the blue box"). Anything else comes from the custom color picker.
    static let palette: [RGBA] = [.red, .yellow, .blue]
    static let names = ["Red", "Yellow", "Blue"]
}

/// One mark on the screen. Points are in global screen coordinates (bottom-left origin),
/// so an annotation stays put regardless of which display's canvas draws it.
struct Annotation: Codable, Equatable, Identifiable {
    var id = UUID()
    var kind: AnnotationKind
    var start: CGPoint
    var end: CGPoint
    var color: RGBA
    var width: CGFloat
    /// The text of a `.text` annotation, or an optional caption attached to any other kind.
    var label: String? = nil
    /// Freehand strokes only.
    var points: [CGPoint]? = nil
    /// Markers only.
    var number: Int? = nil
    /// When this mark's text was first written, relative to the others: sets its note number (see `Notes`).
    var noteOrder: Int? = nil
}

/// Tools available in draw mode.
enum Tool: String, CaseIterable {
    case arrow, line, rectangle, ellipse, pen, highlighter, text, marker, eraser

    /// The annotation this tool creates (nil for the eraser).
    var kind: AnnotationKind? { AnnotationKind(rawValue: rawValue) }

    var key: Character {
        switch self {
        case .arrow: "a"
        case .line: "l"
        case .rectangle: "r"
        case .ellipse: "o"
        case .pen: "p"
        case .highlighter: "h"
        case .text: "t"
        case .marker: "n"
        case .eraser: "e"
        }
    }

    var title: String {
        switch self {
        case .arrow: "Arrow"
        case .line: "Line"
        case .rectangle: "Rectangle"
        case .ellipse: "Ellipse"
        case .pen: "Pen"
        case .highlighter: "Highlighter"
        case .text: "Text"
        case .marker: "Numbered marker"
        case .eraser: "Eraser"
        }
    }

    /// Toolbar tooltip.
    var hint: String {
        let base = "\(title) (\(String(key).uppercased()))"
        switch self {
        case .pen, .highlighter: return base + ". Hold ⇧ for a straight stroke"
        case .text: return base + ". Click, type, Return. Double-click any mark to label it"
        case .marker: return base + ". Click to drop the next number"
        case .eraser: return base + ". Rubs out lines, shapes and strokes; removes text and markers whole"
        default: return base
        }
    }

    var symbol: String {
        switch self {
        case .arrow: "arrow.up.right"
        case .line: "line.diagonal"
        case .rectangle: "rectangle"
        case .ellipse: "circle"
        case .pen: "scribble"
        case .highlighter: "highlighter"
        case .text: "textformat"
        case .marker: "1.circle"
        case .eraser: "eraser"
        }
    }
}

/// One line thickness for everything: clear in screenshots and still readable after AI tools downscale them.
/// (Each annotation still stores its width, so this can become adjustable again without breaking saved boards.)
enum StrokeWidth {
    static let standard: CGFloat = 4
    static let highlighter: CGFloat = 20

    static func `for`(_ kind: AnnotationKind) -> CGFloat {
        kind == .highlighter ? highlighter : standard
    }
}
