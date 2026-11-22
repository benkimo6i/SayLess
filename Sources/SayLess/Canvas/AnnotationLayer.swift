import AppKit
import QuartzCore

/// Draws one annotation: its stroke, plus a filled badge (label pill or marker dot) with glyphs on top.
final class AnnotationLayer: CALayer {
    private let stroke = CAShapeLayer()
    private let badge = CAShapeLayer()
    private let glyphs = CAShapeLayer()

    override init() {
        super.init()
        for l in [stroke, badge, glyphs] {
            l.strokeColor = nil
            addSublayer(l)
        }
        for l in [stroke, badge] {
            // A soft dark halo keeps every color readable on any background.
            l.shadowColor = NSColor.black.cgColor
            l.shadowOpacity = 0.35
            l.shadowRadius = 1.5
            l.shadowOffset = .zero
        }
        badge.shadowOpacity = 0.4
        badge.shadowRadius = 2
    }

    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { fatalError() }

    /// `hideLabel` hides the caption while it's being edited in a text view on top.
    func update(_ a: Annotation, origin o: CGPoint, frame: CGRect, scale: CGFloat, hideLabel: Bool = false) {
        self.frame = frame
        for l in [stroke, badge, glyphs] {
            l.frame = bounds
            l.contentsScale = scale
        }
        let color = a.color.cgColor
        let ink = a.color.contrasting.cgColor

        // Main stroke
        switch a.kind {
        case .pen, .highlighter:
            // Stroked (not outlined) so long scribbles stay cheap to redraw while drawing.
            let p = Geometry.freehandPath(a.points ?? [a.start, a.end], origin: o)
            stroke.path = p
            stroke.fillColor = nil
            stroke.strokeColor = color
            stroke.lineWidth = a.width
            stroke.lineCap = .round
            stroke.lineJoin = .round
            stroke.shadowPath = nil
            if a.kind == .highlighter {
                stroke.opacity = 0.4       // one layer, so overlaps don't darken
                stroke.shadowOpacity = 0
            } else {
                stroke.opacity = 1
                stroke.shadowOpacity = 0.35
            }
        case .text, .marker:
            stroke.path = nil
            stroke.shadowPath = nil
        case .arrow, .line, .rectangle, .ellipse:
            let p = Geometry.path(for: a, origin: o)
            stroke.path = p
            stroke.shadowPath = p
            stroke.fillColor = color
            stroke.strokeColor = nil
            stroke.opacity = 1
            stroke.shadowOpacity = 0.35
        }

        // Badge + glyphs: a marker's numbered dot, or a label pill (standalone text is just a pill).
        if a.kind == .marker {
            let m = LabelGeometry.markerPaths(for: a, origin: o)
            set(badge: m.dot, glyphs: m.glyphs, color: color, ink: ink, ring: true)
            if !hideLabel, let l = LabelGeometry.labelPaths(for: a, origin: o) {
                // Marker plus caption: draw both in the same badge layer.
                let both = CGMutablePath()
                both.addPath(m.dot)
                both.addPath(l.pill)
                let text = CGMutablePath()
                text.addPath(m.glyphs)
                text.addPath(l.glyphs)
                set(badge: both, glyphs: text, color: color, ink: ink, ring: true)
            }
        } else if !hideLabel, let l = LabelGeometry.labelPaths(for: a, origin: o) {
            set(badge: l.pill, glyphs: l.glyphs, color: color, ink: ink, ring: false)
        } else {
            set(badge: nil, glyphs: nil, color: color, ink: ink, ring: false)
        }
    }

    private func set(badge path: CGPath?, glyphs text: CGPath?, color: CGColor, ink: CGColor, ring: Bool) {
        badge.path = path
        badge.shadowPath = path
        badge.fillColor = color
        // A thin white ring makes markers pop on dark and colorful backgrounds alike.
        badge.strokeColor = ring ? NSColor.white.cgColor : nil
        badge.lineWidth = ring ? 2 : 0
        glyphs.path = text
        glyphs.fillColor = ink
    }
}
