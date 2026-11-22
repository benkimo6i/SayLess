import CoreGraphics

/// Pure geometry for annotations: shift-constraints, outline paths and hit-testing.
enum Geometry {
    // MARK: - Constraints

    /// Shift-drag behavior: lines/arrows snap to 45° angles, rectangles/ellipses become squares/circles.
    static func constrained(_ kind: AnnotationKind, start: CGPoint, end: CGPoint) -> CGPoint {
        let dx = end.x - start.x, dy = end.y - start.y
        switch kind {
        case .arrow, .line:
            let len = hypot(dx, dy)
            guard len > 0 else { return end }
            let step = CGFloat.pi / 4
            let angle = (atan2(dy, dx) / step).rounded() * step
            return CGPoint(x: start.x + cos(angle) * len, y: start.y + sin(angle) * len)
        case .rectangle, .ellipse:
            let side = max(abs(dx), abs(dy))
            return CGPoint(x: start.x + (dx < 0 ? -side : side), y: start.y + (dy < 0 ? -side : side))
        }
    }

    static func rect(_ a: Annotation) -> CGRect {
        rect(a.start, a.end)
    }

    static func rect(_ p: CGPoint, _ q: CGPoint) -> CGRect {
        CGRect(x: min(p.x, q.x), y: min(p.y, q.y), width: abs(q.x - p.x), height: abs(q.y - p.y))
    }

    /// Ignore accidental clicks that would create an invisible annotation.
    static func isMeaningful(_ a: Annotation) -> Bool {
        switch a.kind {
        case .arrow, .line: return hypot(a.end.x - a.start.x, a.end.y - a.start.y) >= 4
        case .rectangle, .ellipse: let r = rect(a); return max(r.width, r.height) >= 4
        }
    }

    // MARK: - Paths

    /// A filled outline of the annotation (fill it with the annotation's color), offset by `origin`
    /// so it can be drawn in a canvas whose bottom-left corner sits at `origin` in screen space.
    static func path(for a: Annotation, origin o: CGPoint = .zero) -> CGPath {
        let s = CGPoint(x: a.start.x - o.x, y: a.start.y - o.y)
        let e = CGPoint(x: a.end.x - o.x, y: a.end.y - o.y)
        let w = max(1, a.width)
        func outline(_ p: CGPath) -> CGPath {
            p.copy(strokingWithWidth: w, lineCap: .round, lineJoin: .round, miterLimit: 10)
        }
        switch a.kind {
        case .line:
            let p = CGMutablePath()
            p.move(to: s)
            p.addLine(to: e)
            return outline(p)
        case .arrow:
            return arrowPath(from: s, to: e, width: w)
        case .rectangle:
            let r = rect(s, e)
            let radius = min(4, r.width / 2, r.height / 2)
            return outline(CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil))
        case .ellipse:
            return outline(CGPath(ellipseIn: rect(s, e), transform: nil))
        }
    }

    /// Shaft plus a slightly rounded triangular head whose tip lands exactly on `e`.
    static func arrowPath(from s: CGPoint, to e: CGPoint, width w: CGFloat) -> CGPath {
        let dx = e.x - s.x, dy = e.y - s.y
        let len = hypot(dx, dy)
        guard len > 0.5 else { return CGMutablePath() }
        let ux = dx / len, uy = dy / len
        let headLen = min(max(14, w * 3.2), len * 0.6)
        let half = headLen * 0.55
        let base = CGPoint(x: e.x - ux * headLen, y: e.y - uy * headLen)

        // The shaft stops inside the head so its round cap never pokes past the tip.
        let shaft = CGMutablePath()
        shaft.move(to: s)
        shaft.addLine(to: CGPoint(x: base.x + ux * headLen * 0.3, y: base.y + uy * headLen * 0.3))
        let head = CGMutablePath()
        head.move(to: e)
        head.addLine(to: CGPoint(x: base.x - uy * half, y: base.y + ux * half))
        head.addLine(to: CGPoint(x: base.x + uy * half, y: base.y - ux * half))
        head.closeSubpath()

        let shaftOutline = shaft.copy(strokingWithWidth: w, lineCap: .round, lineJoin: .round, miterLimit: 10)
        let roundedHead = head.copy(strokingWithWidth: max(1, w * 0.5), lineCap: .round, lineJoin: .round, miterLimit: 10)
        return shaftOutline.union(head).union(roundedHead)
    }

    // MARK: - Hit-testing

    static func segmentDistance(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x, dy = b.y - a.y
        let lengthSquared = dx * dx + dy * dy
        guard lengthSquared > 0 else { return hypot(p.x - a.x, p.y - a.y) }
        let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / lengthSquared))
        return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
    }

    /// Distance from `p` to the visible stroke's center line (shapes are outlines, so their interior is "far").
    static func distance(from p: CGPoint, to a: Annotation) -> CGFloat {
        switch a.kind {
        case .arrow, .line:
            return segmentDistance(p, a.start, a.end)
        case .rectangle:
            let r = rect(a)
            let c = [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY),
                     CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY)]
            return (0..<4).map { segmentDistance(p, c[$0], c[($0 + 1) % 4]) }.min()!
        case .ellipse:
            let r = rect(a)
            let rx = r.width / 2, ry = r.height / 2
            if rx < 1 || ry < 1 {
                return segmentDistance(p, CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY))
            }
            let dx = p.x - r.midX, dy = p.y - r.midY
            let k = ((dx / rx) * (dx / rx) + (dy / ry) * (dy / ry)).squareRoot()
            if k < 1e-6 { return min(rx, ry) }
            // Radial distance to the ellipse along the ray from its center: a good approximation for erasing.
            return abs(hypot(dx, dy) * (1 - 1 / k))
        }
    }

    static func hits(_ p: CGPoint, _ a: Annotation, slop: CGFloat = 8) -> Bool {
        distance(from: p, to: a) <= a.width / 2 + slop
    }

    /// The topmost annotation under `p`, if any.
    static func topmost(at p: CGPoint, in list: [Annotation]) -> Annotation? {
        list.last { hits(p, $0) }
    }

    // MARK: - Editing

    /// Drag handles: an arrow/line's tail and tip, or a shape's four corners (counter-clockwise from bottom-left).
    static func handles(_ a: Annotation) -> [CGPoint] {
        switch a.kind {
        case .arrow, .line:
            return [a.start, a.end]
        case .rectangle, .ellipse:
            let r = rect(a)
            return [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY),
                    CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY)]
        }
    }

    /// The handle under `p` (closest one within `radius`).
    static func handleIndex(at p: CGPoint, for a: Annotation, radius: CGFloat = 10) -> Int? {
        let hs = handles(a)
        let d = hs.map { hypot($0.x - p.x, $0.y - p.y) }
        guard let i = d.indices.min(by: { d[$0] < d[$1] }), d[i] <= radius else { return nil }
        return i
    }

    /// `a` with handle `i` dragged to `p`. The opposite end/corner stays fixed; `constrain` applies the ⇧ snapping.
    static func reshaped(_ a: Annotation, handle i: Int, to p: CGPoint, constrain: Bool) -> Annotation {
        var b = a
        switch a.kind {
        case .arrow, .line:
            let fixed = i == 0 ? a.end : a.start
            let q = constrain ? constrained(a.kind, start: fixed, end: p) : p
            if i == 0 { b.start = q } else { b.end = q }
        case .rectangle, .ellipse:
            let fixed = handles(a)[(i + 2) % 4]
            b.start = fixed
            b.end = constrain ? constrained(a.kind, start: fixed, end: p) : p
        }
        return b
    }

    static func moved(_ a: Annotation, dx: CGFloat, dy: CGFloat) -> Annotation {
        var b = a
        b.start = CGPoint(x: a.start.x + dx, y: a.start.y + dy)
        b.end = CGPoint(x: a.end.x + dx, y: a.end.y + dy)
        return b
    }
}
