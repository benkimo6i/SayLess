import CoreGraphics
import Foundation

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
        case .pen, .highlighter:
            return constrained(.line, start: start, end: end)  // ⇧ draws a straight stroke
        case .text, .marker:
            return end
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
        case .pen, .highlighter: let r = bounds(of: a.points ?? []); return max(r.width, r.height) >= 3
        case .text: return !(a.label ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .marker: return true
        }
    }

    static func bounds(of points: [CGPoint]) -> CGRect {
        guard let f = points.first else { return .null }
        return points.reduce(CGRect(origin: f, size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) }
    }

    /// The area an annotation covers (stroke, marker dot or text pill), not counting an attached label.
    static func extent(_ a: Annotation) -> CGRect {
        switch a.kind {
        case .arrow, .line, .rectangle, .ellipse:
            return rect(a).insetBy(dx: -a.width / 2, dy: -a.width / 2)
        case .pen, .highlighter:
            return bounds(of: a.points ?? [a.start, a.end]).insetBy(dx: -a.width / 2, dy: -a.width / 2)
        case .text:
            return LabelGeometry.labelRect(for: a) ?? CGRect(origin: a.start, size: .zero)
        case .marker:
            let r = LabelGeometry.markerRadius
            return CGRect(x: a.start.x - r, y: a.start.y - r, width: 2 * r, height: 2 * r)
        }
    }

    /// The next number for a marker: one more than the highest on the board.
    static func nextMarkerNumber(in list: [Annotation]) -> Int {
        (list.compactMap { $0.kind == .marker ? $0.number : nil }.max() ?? 0) + 1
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
        case .pen, .highlighter:
            return outline(freehandPath(a.points ?? [a.start, a.end], origin: o))
        case .text, .marker:
            return CGMutablePath()  // drawn from LabelGeometry
        }
    }

    /// A smoothed center line through freehand points (quadratic curves through the midpoints).
    static func freehandPath(_ pts: [CGPoint], origin o: CGPoint = .zero) -> CGPath {
        let p = CGMutablePath()
        let q = pts.map { CGPoint(x: $0.x - o.x, y: $0.y - o.y) }
        guard let first = q.first else { return p }
        p.move(to: first)
        guard q.count > 2 else {
            p.addLine(to: q.count == 2 ? q[1] : first)
            return p
        }
        for i in 1..<(q.count - 1) {
            let mid = CGPoint(x: (q[i].x + q[i + 1].x) / 2, y: (q[i].y + q[i + 1].y) / 2)
            p.addQuadCurve(to: mid, control: q[i])
        }
        p.addLine(to: q[q.count - 1])
        return p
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
        case .pen, .highlighter:
            let pts = a.points ?? [a.start, a.end]
            guard pts.count > 1 else { return hypot(p.x - a.start.x, p.y - a.start.y) }
            var best = CGFloat.greatestFiniteMagnitude
            for i in 1..<pts.count { best = min(best, segmentDistance(p, pts[i - 1], pts[i])) }
            return best
        case .text:
            return rectDistance(p, extent(a))
        case .marker:
            return max(0, hypot(p.x - a.start.x, p.y - a.start.y) - LabelGeometry.markerRadius)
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

    /// Distance from `p` to a filled rectangle (0 inside).
    static func rectDistance(_ p: CGPoint, _ r: CGRect) -> CGFloat {
        let dx = max(r.minX - p.x, 0, p.x - r.maxX)
        let dy = max(r.minY - p.y, 0, p.y - r.maxY)
        return hypot(dx, dy)
    }

    /// Near the stroke, inside a marker or text pill, or on an attached label.
    static func hits(_ p: CGPoint, _ a: Annotation, slop: CGFloat = 8) -> Bool {
        let reach: CGFloat = (a.kind == .text || a.kind == .marker) ? 3 : a.width / 2 + slop
        // Cheap bounding-box reject first: long freehand strokes have thousands of segments,
        // and this runs for every mark on every mouse move.
        let near = rectDistance(p, extent(a)) <= reach
        if near, distance(from: p, to: a) <= reach { return true }
        if a.kind != .text, let label = LabelGeometry.labelRect(for: a) { return rectDistance(p, label) <= 3 }
        return false
    }

    /// The topmost annotation under `p`, if any.
    static func topmost(at p: CGPoint, in list: [Annotation]) -> Annotation? {
        list.last { hits(p, $0) }
    }

    // MARK: - Editing

    /// Drag handles: an arrow/line's tail and tip, or a shape's four corners (counter-clockwise from bottom-left).
    static func handles(_ a: Annotation) -> [CGPoint] {
        switch a.kind {
        case .pen, .highlighter, .text, .marker:
            return []  // move only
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
        case .pen, .highlighter, .text, .marker:
            break
        }
        return b
    }

    // MARK: - Partial erase

    /// `pts` with extra points added so no two neighbors are more than `spacing` apart
    /// (a ⇧-straight stroke is just two points, and fast strokes can have long gaps).
    static func densified(_ pts: [CGPoint], spacing: CGFloat = 2) -> [CGPoint] {
        guard let first = pts.first else { return [] }
        var out = [first]
        for (a, b) in zip(pts, pts.dropFirst()) {
            let n = Int((hypot(b.x - a.x, b.y - a.y) / spacing).rounded(.up))
            for i in stride(from: 1, through: max(n, 1), by: 1) {
                let t = CGFloat(i) / CGFloat(max(n, 1))
                out.append(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
            }
        }
        return out
    }

    /// Marks the eraser rubs out partly (where it passes) instead of removing whole: everything drawn as a line.
    static func erasesPartly(_ kind: AnnotationKind) -> Bool {
        kind != .text && kind != .marker
    }

    /// The center line of a rectangle or ellipse as a closed loop of points (first point repeated at the end).
    static func outlinePoints(_ a: Annotation) -> [CGPoint] {
        let r = rect(a)
        switch a.kind {
        case .rectangle:
            return [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY),
                    CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.minX, y: r.minY)]
        case .ellipse:
            let rx = r.width / 2, ry = r.height / 2
            let n = max(32, Int((CGFloat.pi * (rx + ry) / 3).rounded(.up)))  // a point every ~3pt
            return (0...n).map { i in
                let t = CGFloat(i) / CGFloat(n) * 2 * .pi
                return CGPoint(x: r.midX + rx * cos(t), y: r.midY + ry * sin(t))
            }
        default:
            return a.points ?? [a.start, a.end]
        }
    }

    /// Cheap check that the eraser at `p` can't reach the mark's line: skips densifying a big shape's outline
    /// for every eraser sample inside it. (The ellipse shrunk by `reach` lies inside its inner offset curve.)
    private static func clearlyMisses(_ p: CGPoint, _ a: Annotation, reach: CGFloat) -> Bool {
        if rectDistance(p, extent(a)) > reach { return true }
        switch a.kind {
        case .line, .arrow, .rectangle: return distance(from: p, to: a) > reach + 1
        case .ellipse:
            let r = rect(a)
            let rx = r.width / 2 - reach, ry = r.height / 2 - reach
            guard rx > 0, ry > 0 else { return false }
            let dx = (p.x - r.midX) / rx, dy = (p.y - r.midY) / ry
            return dx * dx + dy * dy < 1
        default: return false
        }
    }

    /// A mark with the part within `radius` of `p` rubbed out: nil if untouched (or not partly erasable),
    /// otherwise what's left (empty when nothing is). The first piece keeps the mark's id.
    /// Lines stay lines and the piece still reaching an arrow's tip keeps the head; a cut rectangle or
    /// ellipse becomes pen strokes along its outline, which look the same.
    /// The label never moves: it stays on the piece that still holds the end it's anchored to (an arrow's
    /// tail, a line's or stroke's last point), or else becomes a standalone text note where it was.
    /// Rubbing over the label pill removes just the label.
    static func erasing(_ a: Annotation, at p: CGPoint, radius: CGFloat) -> [Annotation]? {
        guard erasesPartly(a.kind) else { return nil }
        let reach = radius + a.width / 2
        let labelRect = LabelGeometry.labelRect(for: a)
        let labelHit = labelRect.map { rectDistance(p, $0) <= radius } ?? false
        let lineMissed = clearlyMisses(p, a, reach: reach)
        if lineMissed && !labelHit { return nil }

        let closed = a.kind == .rectangle || a.kind == .ellipse
        let pts = densified(outlinePoints(a))
        let cut = lineMissed ? pts.map { _ in false } : pts.map { hypot($0.x - p.x, $0.y - p.y) <= reach }
        guard cut.contains(true) || labelHit else { return nil }
        let label = labelHit ? nil : a.label

        var runs: [[CGPoint]] = [[]]
        for (q, gone) in zip(pts, cut) {
            if gone { if !runs[runs.count - 1].isEmpty { runs.append([]) } } else { runs[runs.count - 1].append(q) }
        }
        if runs.last?.isEmpty == true { runs.removeLast() }
        // A loop cut once is one piece: the run after the cut continues into the run before it.
        if closed, runs.count > 1, !cut.first!, !cut.last! {
            runs[0] = runs.removeLast() + runs[0].dropFirst()  // the loop's first and last points are the same
        }
        let kept = runs.filter { $0.count >= 3 }  // shorter crumbs (< ~4pt) would just be specks
        if !cut.contains(true) {  // only the label was rubbed out
            var b = a
            b.label = nil
            return [b]
        }
        // The end the label hangs off: an arrow's tail, otherwise the last point (none for shapes).
        let labelEnd: CGPoint? = closed ? nil : a.kind == .arrow ? pts.first! : pts.last!
        var labelPlaced = label == nil
        var pieces = kept.enumerated().map { i, run -> Annotation in
            var b = a
            if i > 0 { b.id = UUID() }
            b.label = nil
            b.start = run.first!
            b.end = run.last!
            switch a.kind {
            case .line, .arrow:
                b.points = nil
                if a.kind == .arrow, run.last! != pts.last! {
                    // Only the piece that still ends at the tip keeps the arrowhead. The tail piece becomes a line
                    // drawn towards the tail, so a line's label (past its end) lands where the arrow's was.
                    b.kind = .line
                    swap(&b.start, &b.end)
                }
            default:
                if closed { b.kind = .pen }
                b.points = run
            }
            if !labelPlaced, let end = labelEnd, run.contains(end) {
                b.label = label
                labelPlaced = true
            }
            return b
        }
        if !labelPlaced, !pieces.isEmpty, let r = labelRect {
            // Its anchor is gone (or it's a shape's label): keep the note right where it was.
            var note = Annotation(kind: .text, start: CGPoint(x: r.minX, y: r.maxY), end: CGPoint(x: r.minX, y: r.maxY),
                                  color: a.color, width: a.width, label: label)
            note.noteOrder = a.noteOrder
            pieces.append(note)
        }
        return pieces
    }

    static func moved(_ a: Annotation, dx: CGFloat, dy: CGFloat) -> Annotation {
        var b = a
        b.start = CGPoint(x: a.start.x + dx, y: a.start.y + dy)
        b.end = CGPoint(x: a.end.x + dx, y: a.end.y + dy)
        b.points = a.points?.map { CGPoint(x: $0.x + dx, y: $0.y + dy) }
        return b
    }
}
