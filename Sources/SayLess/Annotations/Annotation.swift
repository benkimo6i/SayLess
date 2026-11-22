import CoreGraphics
import Foundation

/// The kinds of marks that can be drawn on the screen.
enum AnnotationKind: String, Codable, CaseIterable {
    case arrow, line, rectangle, ellipse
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
}

/// Tools available in draw mode.
enum Tool: String, CaseIterable {
    case arrow, line, rectangle, ellipse, eraser

    /// The annotation this tool creates (nil for the eraser).
    var kind: AnnotationKind? { AnnotationKind(rawValue: rawValue) }

    var key: Character {
        switch self {
        case .arrow: "a"
        case .line: "l"
        case .rectangle: "r"
        case .ellipse: "o"
        case .eraser: "e"
        }
    }

    var title: String {
        switch self {
        case .arrow: "Arrow"
        case .line: "Line"
        case .rectangle: "Rectangle"
        case .ellipse: "Ellipse"
        case .eraser: "Eraser"
        }
    }

    var symbol: String {
        switch self {
        case .arrow: "arrow.up.right"
        case .line: "line.diagonal"
        case .rectangle: "rectangle"
        case .ellipse: "circle"
        case .eraser: "eraser"
        }
    }
}

/// One line thickness for everything: clear in screenshots and still readable after AI tools downscale them.
/// (Each annotation still stores its width, so this can become adjustable again without breaking saved boards.)
enum StrokeWidth {
    static let standard: CGFloat = 4
}
