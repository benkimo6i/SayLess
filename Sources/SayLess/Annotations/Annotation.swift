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
    static let orange = RGBA(r: 1.00, g: 0.58, b: 0.00)
    static let yellow = RGBA(r: 1.00, g: 0.80, b: 0.00)
    static let green  = RGBA(r: 0.20, g: 0.78, b: 0.35)
    static let blue   = RGBA(r: 0.00, g: 0.48, b: 1.00)
    static let white  = RGBA(r: 1.00, g: 1.00, b: 1.00)

    /// Toolbar palette, in order (keys 1–6 in draw mode).
    static let palette: [RGBA] = [.red, .orange, .yellow, .green, .blue, .white]
    static let names = ["Red", "Orange", "Yellow", "Green", "Blue", "White"]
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

enum StrokeWidth {
    static let options: [CGFloat] = [3, 5, 8]
    static let standard: CGFloat = 5
}
