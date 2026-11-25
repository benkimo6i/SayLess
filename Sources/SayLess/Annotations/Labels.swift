import AppKit
import CoreText

/// Text for labels, standalone text and marker numbers, turned into glyph outlines so it renders
/// crisply in a plain shape layer (same pipeline as every other annotation).
enum TextLayout {
    static let fontSize: CGFloat = 15
    static let maxWidth: CGFloat = 320          // longer labels wrap
    static let font = NSFont.systemFont(ofSize: fontSize, weight: .semibold)
    /// One line, as CoreText measures it (so empty and one-line labels are the same height).
    static let lineHeight: CGFloat = {
        let framesetter = CTFramesetterCreateWithAttributedString(NSAttributedString(string: "Xg", attributes: [.font: font]))
        return ceil(CTFramesetterSuggestFrameSizeWithConstraints(
            framesetter, CFRange(), nil, CGSize(width: 1000, height: 1000), nil).height)
    }()

    struct Laid {
        let path: CGPath    // glyph outlines, origin at the text block's bottom-left
        let size: CGSize
    }

    private static var cache: [String: Laid] = [:]
    private static let lock = NSLock()

    static func layout(_ text: String) -> Laid {
        lock.lock()
        defer { lock.unlock() }
        if let hit = cache[text] { return hit }
        let laid = makeLayout(text)
        if cache.count > 200 { cache.removeAll() }
        cache[text] = laid
        return laid
    }

    private static func makeLayout(_ text: String) -> Laid {
        guard !text.isEmpty else { return Laid(path: CGMutablePath(), size: CGSize(width: 0, height: lineHeight)) }
        let attributed = NSAttributedString(string: text, attributes: [.font: font])
        let framesetter = CTFramesetterCreateWithAttributedString(attributed)
        let fit = CTFramesetterSuggestFrameSizeWithConstraints(
            framesetter, CFRange(), nil, CGSize(width: maxWidth, height: .greatestFiniteMagnitude), nil)
        let size = CGSize(width: ceil(fit.width), height: max(lineHeight, ceil(fit.height)))
        // A hair of extra width so the frame never wraps differently from the measurement.
        let frame = CTFramesetterCreateFrame(
            framesetter, CFRange(), CGPath(rect: CGRect(x: 0, y: 0, width: size.width + 1, height: size.height), transform: nil), nil)

        let lines = CTFrameGetLines(frame) as! [CTLine]
        var origins = [CGPoint](repeating: .zero, count: lines.count)
        CTFrameGetLineOrigins(frame, CFRange(), &origins)

        let path = CGMutablePath()
        for (line, origin) in zip(lines, origins) {
            for run in CTLineGetGlyphRuns(line) as! [CTRun] {
                let attrs = CTRunGetAttributes(run) as NSDictionary
                let runFont = attrs[kCTFontAttributeName as String].map { $0 as! CTFont } ?? (font as CTFont)
                let n = CTRunGetGlyphCount(run)
                var glyphs = [CGGlyph](repeating: 0, count: n)
                var positions = [CGPoint](repeating: .zero, count: n)
                CTRunGetGlyphs(run, CFRange(), &glyphs)
                CTRunGetPositions(run, CFRange(), &positions)
                for i in 0..<n {
                    var t = CGAffineTransform(translationX: origin.x + positions[i].x, y: origin.y + positions[i].y)
                    if let g = CTFontCreatePathForGlyph(runFont, glyphs[i], &t) { path.addPath(g) }
                }
            }
        }
        return Laid(path: path, size: size)
    }
}

/// Where labels and markers sit, in global screen coordinates.
enum LabelGeometry {
    static let padX: CGFloat = 8
    static let padY: CGFloat = 4
    static let gap: CGFloat = 6          // between a shape and its label
    static let cornerRadius: CGFloat = 6
    static let markerRadius: CGFloat = 14

    /// The pill holding `text`, sized to fit it.
    static func pillSize(_ text: String) -> CGSize {
        let s = TextLayout.layout(text).size
        return CGSize(width: max(s.width, 6) + padX * 2, height: s.height + padY * 2)
    }

    /// The pill for an annotation's label (nil when it has none). `text` overrides the stored label,
    /// e.g. while it's being typed.
    static func labelRect(for a: Annotation, text: String? = nil) -> CGRect? {
        guard let t = text ?? a.label else { return nil }
        if a.kind != .text && text == nil && t.isEmpty { return nil }
        return labelRect(for: a, size: pillSize(t))
    }

    static func labelRect(for a: Annotation, size: CGSize) -> CGRect {
        let w = size.width, h = size.height
        switch a.kind {
        case .text:
            // `start` is the top-left corner (screen coordinates grow upwards).
            return CGRect(x: a.start.x, y: a.start.y - h, width: w, height: h)
        case .marker:
            return CGRect(x: a.start.x + markerRadius + gap, y: a.start.y - h / 2, width: w, height: h)
        case .arrow, .line:
            // Just past the end the drag finished on: an arrow's tail, a line's second point.
            let (from, to) = a.kind == .arrow ? (a.end, a.start) : (a.start, a.end)
            return rect(beyond: to, awayFrom: from, size: size)
        case .pen, .highlighter:
            let pts = a.points ?? [a.start, a.end]
            let last = pts.last ?? a.end
            let prior = pts.dropLast().last { hypot($0.x - last.x, $0.y - last.y) > 12 } ?? pts.first ?? a.start
            return rect(beyond: last, awayFrom: prior, size: size, extra: a.width / 2)
        case .rectangle:
            let r = Geometry.rect(a)
            return CGRect(x: r.minX, y: r.maxY + gap, width: w, height: h)
        case .ellipse:
            let r = Geometry.rect(a)
            return CGRect(x: r.midX - w / 2, y: r.maxY + gap, width: w, height: h)
        }
    }

    /// A box just past `p`, on the side the direction from `from` to `p` points to (one of eight).
    /// The edge or corner nearest `p` stays put, so the pill grows away from the mark as text is typed
    /// and sits the same small gap from it whatever its size.
    private static func rect(beyond p: CGPoint, awayFrom from: CGPoint, size: CGSize, extra: CGFloat = 0) -> CGRect {
        var ux = p.x - from.x, uy = p.y - from.y
        let len = hypot(ux, uy)
        if len < 0.5 { ux = 1; uy = 0 } else { ux /= len; uy /= len }
        let d = gap + extra
        let side: CGFloat = 0.38  // sin 22.5°: splits directions into eight sectors
        let x = ux > side ? p.x + d : ux < -side ? p.x - d - size.width : p.x - size.width / 2
        let y = uy > side ? p.y + d : uy < -side ? p.y - d - size.height : p.y - size.height / 2
        return CGRect(x: x, y: y, width: size.width, height: size.height)
    }

    /// Pill background plus the glyphs placed inside it, in canvas coordinates.
    static func labelPaths(for a: Annotation, origin o: CGPoint) -> (pill: CGPath, glyphs: CGPath)? {
        guard let r = labelRect(for: a)?.offsetBy(dx: -o.x, dy: -o.y), let text = a.label else { return nil }
        let laid = TextLayout.layout(text)
        let pill = CGPath(roundedRect: r, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)
        var t = CGAffineTransform(translationX: r.minX + padX, y: r.minY + padY)
        return (pill, laid.path.copy(using: &t) ?? laid.path)
    }

    /// A marker's dot and its number, in canvas coordinates.
    static func markerPaths(for a: Annotation, origin o: CGPoint) -> (dot: CGPath, glyphs: CGPath) {
        let c = CGPoint(x: a.start.x - o.x, y: a.start.y - o.y)
        let r = markerRadius
        let dot = CGPath(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r), transform: nil)
        let digits = TextLayout.layout(String(a.number ?? 1)).path
        let box = digits.boundingBoxOfPath
        var t = CGAffineTransform(translationX: c.x - box.midX, y: c.y - box.midY)
        return (dot, digits.copy(using: &t) ?? digits)
    }
}
