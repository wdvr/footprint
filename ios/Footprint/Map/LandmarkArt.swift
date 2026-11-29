import MapKit
import SwiftUI

/// Cartoon 2.5D landmark: an outlined front silhouette extruded up and to the right in a darker
/// shade, standing on a soft ground shadow. Drawn on a 100×100 grid.
struct LandmarkArt: View {
    let style: Landmark.Style

    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 100, y: size.height / 100)
            LandmarkDrawing.draw(style, in: &context)
        }
        .accessibilityHidden(true)
    }
}

enum LandmarkDrawing {

    private static let ink = Color(red: 0.23, green: 0.16, blue: 0.13)

    private static func palette(_ style: Landmark.Style) -> (front: Color, side: Color) {
        switch style {
        case .latticeTower: (Color(red: 0.76, green: 0.52, blue: 0.34), Color(red: 0.50, green: 0.32, blue: 0.19))
        case .statue: (Color(red: 0.52, green: 0.80, blue: 0.67), Color(red: 0.31, green: 0.58, blue: 0.47))
        case .pyramid, .peak, .wall, .arena, .gate, .island: (Color(red: 0.93, green: 0.79, blue: 0.50), Color(red: 0.72, green: 0.57, blue: 0.30))
        case .bridge: (Color(red: 0.91, green: 0.36, blue: 0.22), Color(red: 0.64, green: 0.22, blue: 0.12))
        case .pagoda: (Color(red: 0.88, green: 0.30, blue: 0.27), Color(red: 0.60, green: 0.16, blue: 0.15))
        case .spire, .atomium: (Color(red: 0.80, green: 0.85, blue: 0.92), Color(red: 0.52, green: 0.58, blue: 0.68))
        case .windmill: (Color(red: 0.97, green: 0.62, blue: 0.30), Color(red: 0.72, green: 0.40, blue: 0.16))
        case .clockTower, .dome, .temple, .sails: (Color(red: 0.97, green: 0.95, blue: 0.90), Color(red: 0.78, green: 0.74, blue: 0.67))
        case .falls: (Color(red: 0.80, green: 0.72, blue: 0.62), Color(red: 0.58, green: 0.50, blue: 0.42))
        case .tree: (Color(red: 0.42, green: 0.68, blue: 0.38), Color(red: 0.28, green: 0.50, blue: 0.26))
        case .water: (Color(red: 0.45, green: 0.72, blue: 0.95), Color(red: 0.30, green: 0.55, blue: 0.80))
        case .cave: (Color(red: 0.62, green: 0.58, blue: 0.55), Color(red: 0.44, green: 0.41, blue: 0.39))
        case .mesa: (Color(red: 0.85, green: 0.48, blue: 0.32), Color(red: 0.62, green: 0.32, blue: 0.19))
        case .dune: (Color(red: 0.96, green: 0.84, blue: 0.58), Color(red: 0.80, green: 0.66, blue: 0.40))
        }
    }

    static func draw(_ style: Landmark.Style, in context: inout GraphicsContext) {
        context.fill(Path(ellipseIn: CGRect(x: 14, y: 87, width: 76, height: 10)), with: .color(.black.opacity(0.22)))
        let (front, side) = palette(style)
        let body = silhouette(style)
        context.fill(body.offsetBy(dx: 5, dy: -3), with: .color(side), style: FillStyle(eoFill: true))
        context.stroke(body.offsetBy(dx: 5, dy: -3), with: .color(ink), style: StrokeStyle(lineWidth: 2.5, lineJoin: .round))
        context.fill(body, with: .color(front), style: FillStyle(eoFill: true))
        context.stroke(body, with: .color(ink), style: StrokeStyle(lineWidth: 2.5, lineJoin: .round))
        details(style, in: &context)
    }

    private static func polygon(_ points: [(CGFloat, CGFloat)]) -> Path {
        var path = Path()
        path.addLines(points.map { CGPoint(x: $0.0, y: $0.1) })
        path.closeSubpath()
        return path
    }

    private static func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> Path {
        Path(CGRect(x: x, y: y, width: w, height: h))
    }

    private static func silhouette(_ style: Landmark.Style) -> Path {
        switch style {
        case .latticeTower:
            return polygon([(18, 90), (34, 90), (43, 72), (57, 72), (66, 90), (82, 90), (62, 54), (55, 22), (51, 4),
                            (49, 4), (45, 22), (38, 54)])
        case .clockTower:
            var path = rect(39, 30, 22, 60)
            path.addPath(polygon([(37, 30), (50, 6), (63, 30)]))
            return path
        case .statue:
            var path = rect(35, 70, 30, 20)
            path.addPath(polygon([(43, 70), (45, 36), (55, 36), (57, 70)]))
            path.addEllipse(in: CGRect(x: 44, y: 24, width: 12, height: 12))
            path.addPath(rect(54, 10, 5, 22))
            return path
        case .pyramid:
            return polygon([(12, 90), (50, 18), (88, 90)])
        case .dome:
            var path = rect(24, 60, 52, 30)
            path.move(to: CGPoint(x: 28, y: 60))
            path.addCurve(to: CGPoint(x: 50, y: 18), control1: CGPoint(x: 22, y: 40), control2: CGPoint(x: 40, y: 26))
            path.addCurve(to: CGPoint(x: 72, y: 60), control1: CGPoint(x: 60, y: 26), control2: CGPoint(x: 78, y: 40))
            path.closeSubpath()
            path.addPath(rect(14, 38, 7, 52))
            path.addPath(rect(79, 38, 7, 52))
            return path
        case .pagoda:
            var path = Path()
            for (i, width) in [CGFloat(64), 50, 36].enumerated() {
                let top = 90 - CGFloat(i + 1) * 22
                path.addPath(rect(50 - width / 2 + 6, top + 8, width - 12, 14))
                path.addPath(polygon([(50 - width / 2 - 4, top + 8), (50 - width / 2 + 6, top), (50 + width / 2 - 6, top),
                                      (50 + width / 2 + 4, top + 8)]))
            }
            path.addPath(rect(48, 10, 4, 14))
            return path
        case .sails:
            var path = rect(8, 80, 84, 10)
            for (x, h) in [(CGFloat(16), CGFloat(40)), (40, 52), (62, 38)] {
                path.move(to: CGPoint(x: x, y: 80))
                path.addQuadCurve(to: CGPoint(x: x + 22, y: 80 - h), control: CGPoint(x: x + 2, y: 80 - h * 0.7))
                path.addLine(to: CGPoint(x: x + 22, y: 80))
                path.closeSubpath()
            }
            return path
        case .arena:
            var path = Path()
            path.move(to: CGPoint(x: 12, y: 90))
            path.addLine(to: CGPoint(x: 12, y: 46))
            path.addQuadCurve(to: CGPoint(x: 88, y: 46), control: CGPoint(x: 50, y: 34))
            path.addLine(to: CGPoint(x: 88, y: 90))
            path.closeSubpath()
            return path
        case .gate:
            var path = rect(18, 28, 64, 62)
            path.addRoundedRect(in: CGRect(x: 38, y: 52, width: 24, height: 38), cornerSize: CGSize(width: 12, height: 12))
            return path
        case .peak:
            return polygon([(6, 90), (38, 34), (50, 22), (62, 34), (94, 90)])
        case .wall:
            var points: [(CGFloat, CGFloat)] = [(6, 90), (6, 52)]
            var x: CGFloat = 6
            while x < 94 {
                points += [(x, 46), (x + 6, 46), (x + 6, 52), (min(x + 11, 94), 52)]
                x += 11
            }
            points += [(94, 52), (94, 90)]
            var path = polygon(points)
            path.addPath(rect(42, 30, 16, 22))
            return path
        case .bridge:
            var path = rect(24, 18, 9, 72)
            path.addPath(rect(67, 18, 9, 72))
            path.addPath(rect(4, 60, 92, 8))
            return path
        case .temple:
            var path = polygon([(14, 34), (50, 14), (86, 34)])
            path.addPath(rect(16, 34, 68, 8))
            for i in 0..<5 { path.addPath(rect(20 + CGFloat(i) * 13, 42, 7, 40)) }
            path.addPath(rect(12, 82, 76, 8))
            return path
        case .windmill:
            var path = polygon([(38, 90), (43, 42), (57, 42), (62, 90)])
            path.addPath(polygon([(41, 42), (50, 30), (59, 42)]))
            return path
        case .spire:
            var path = polygon([(43, 90), (47, 34), (49, 4), (51, 4), (53, 34), (57, 90)])
            path.addEllipse(in: CGRect(x: 41, y: 30, width: 18, height: 10))
            return path
        case .atomium:
            var path = Path()
            for (x, y) in atomiumNodes { path.addEllipse(in: CGRect(x: x - 8, y: y - 8, width: 16, height: 16)) }
            return path
        case .falls:
            // Two rock shoulders; the water sheet between them is a detail.
            var path = rect(6, 26, 34, 64)
            path.addPath(rect(60, 26, 34, 64))
            path.addPath(rect(6, 20, 88, 10))
            return path
        case .tree:
            var path = polygon([(50, 6), (63, 40), (57, 40), (69, 72), (31, 72), (43, 40), (37, 40)])
            path.addPath(rect(46, 72, 8, 18))
            path.addPath(polygon([(24, 34), (33, 58), (29, 58), (37, 80), (11, 80), (21, 58), (17, 58)]))
            path.addPath(rect(21, 80, 6, 10))
            path.addPath(polygon([(76, 34), (85, 58), (81, 58), (89, 80), (63, 80), (71, 58), (67, 58)]))
            path.addPath(rect(73, 80, 6, 10))
            return path
        case .water:
            var path = polygon([(28, 60), (47, 34), (66, 60)])
            path.addPath(Path(roundedRect: CGRect(x: 8, y: 58, width: 84, height: 30), cornerSize: CGSize(width: 14, height: 14)))
            return path
        case .island:
            var path = polygon([(16, 76), (50, 46), (84, 76)])
            path.addPath(Path(roundedRect: CGRect(x: 6, y: 74, width: 88, height: 15), cornerSize: CGSize(width: 7, height: 7)))
            return path
        case .cave:
            // Rock dome with an arched mouth (darkened in details).
            var path = polygon([(10, 90), (14, 46), (30, 22), (70, 22), (86, 46), (90, 90)])
            path.addPath(Path(roundedRect: CGRect(x: 38, y: 52, width: 24, height: 38), cornerSize: CGSize(width: 12, height: 12)))
            return path
        case .mesa:
            var path = polygon([(16, 90), (23, 42), (77, 42), (84, 90)])
            path.addPath(rect(19, 32, 62, 12))
            return path
        case .dune:
            var path = Path()
            path.move(to: CGPoint(x: 4, y: 90))
            path.addQuadCurve(to: CGPoint(x: 96, y: 90), control: CGPoint(x: 40, y: 22))
            path.closeSubpath()
            return path
        }
    }

    private static let atomiumNodes: [(CGFloat, CGFloat)] = [
        (50, 14), (26, 32), (74, 32), (50, 48), (26, 64), (74, 64), (50, 80),
    ]

    private static func details(_ style: Landmark.Style, in context: inout GraphicsContext) {
        let line = StrokeStyle(lineWidth: 2, lineCap: .round)
        switch style {
        case .latticeTower:
            for y in [CGFloat(54), 34] {
                var p = Path(); p.move(to: CGPoint(x: 38 + (54 - y) * 0.12, y: y)); p.addLine(to: CGPoint(x: 62 - (54 - y) * 0.12, y: y))
                context.stroke(p, with: .color(ink), style: line)
            }
        case .clockTower:
            context.fill(Path(ellipseIn: CGRect(x: 43, y: 35, width: 14, height: 14)), with: .color(.white))
            context.stroke(Path(ellipseIn: CGRect(x: 43, y: 35, width: 14, height: 14)), with: .color(ink), style: line)
        case .statue:
            context.fill(Path(ellipseIn: CGRect(x: 52, y: 3, width: 9, height: 9)), with: .color(.yellow))
        case .peak:
            context.fill(polygon([(38, 34), (50, 22), (62, 34), (56, 40), (50, 34), (44, 40)]), with: .color(.white))
        case .arena:
            for row in 0..<2 {
                for i in 0..<5 {
                    let r = CGRect(x: 18 + CGFloat(i) * 14, y: 56 + CGFloat(row) * 16, width: 8, height: 11)
                    context.fill(Path(roundedRect: r, cornerRadius: 4), with: .color(ink.opacity(0.55)))
                }
            }
        case .bridge:
            var cable = Path()
            cable.move(to: CGPoint(x: 4, y: 40)); cable.addQuadCurve(to: CGPoint(x: 28, y: 20), control: CGPoint(x: 18, y: 36))
            cable.move(to: CGPoint(x: 28, y: 20)); cable.addQuadCurve(to: CGPoint(x: 72, y: 20), control: CGPoint(x: 50, y: 66))
            cable.move(to: CGPoint(x: 72, y: 20)); cable.addQuadCurve(to: CGPoint(x: 96, y: 40), control: CGPoint(x: 82, y: 36))
            context.stroke(cable, with: .color(ink), style: line)
        case .windmill:
            var sails = Path()
            for angle in stride(from: CGFloat.pi / 4, to: 2 * .pi, by: .pi / 2) {
                sails.move(to: CGPoint(x: 50, y: 42))
                sails.addLine(to: CGPoint(x: 50 + cos(angle) * 34, y: 42 + sin(angle) * 34))
            }
            context.stroke(sails, with: .color(ink), style: StrokeStyle(lineWidth: 5, lineCap: .round))
            context.stroke(sails, with: .color(.white), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
        case .atomium:
            var tubes = Path()
            for (a, b) in [(0, 1), (0, 2), (1, 3), (2, 3), (3, 4), (3, 5), (4, 6), (5, 6), (0, 3), (3, 6)] {
                tubes.move(to: CGPoint(x: atomiumNodes[a].0, y: atomiumNodes[a].1))
                tubes.addLine(to: CGPoint(x: atomiumNodes[b].0, y: atomiumNodes[b].1))
            }
            context.stroke(tubes, with: .color(ink), style: StrokeStyle(lineWidth: 3))
            for (x, y) in atomiumNodes {
                context.fill(Path(ellipseIn: CGRect(x: x - 3, y: y - 5, width: 5, height: 5)), with: .color(.white.opacity(0.9)))
            }
        case .falls:
            context.fill(rect(40, 26, 20, 64), with: .color(Color(red: 0.62, green: 0.83, blue: 0.97)))
            for x in [CGFloat(46), 54] {
                var p = Path(); p.move(to: CGPoint(x: x, y: 32)); p.addLine(to: CGPoint(x: x, y: 82))
                context.stroke(p, with: .color(.white.opacity(0.85)), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
            }
        case .water:
            context.fill(polygon([(28, 60), (47, 34), (66, 60)]), with: .color(Color(red: 0.42, green: 0.68, blue: 0.38)))
            for (x, y) in [(CGFloat(24), CGFloat(72)), (58, 80)] {
                var p = Path()
                p.move(to: CGPoint(x: x, y: y))
                p.addQuadCurve(to: CGPoint(x: x + 18, y: y), control: CGPoint(x: x + 9, y: y - 6))
                context.stroke(p, with: .color(.white.opacity(0.9)), style: line)
            }
        case .island:
            context.fill(Path(roundedRect: CGRect(x: 6, y: 74, width: 88, height: 15), cornerSize: CGSize(width: 7, height: 7)),
                         with: .color(Color(red: 0.45, green: 0.72, blue: 0.95)))
            var palm = Path()
            palm.move(to: CGPoint(x: 50, y: 48))
            palm.addQuadCurve(to: CGPoint(x: 57, y: 28), control: CGPoint(x: 50, y: 36))
            for dx in [CGFloat(-13), -4, 6, 14] {
                palm.move(to: CGPoint(x: 57, y: 28))
                palm.addQuadCurve(to: CGPoint(x: 57 + dx, y: 36), control: CGPoint(x: 57 + dx * 0.6, y: 24))
            }
            context.stroke(palm, with: .color(Color(red: 0.28, green: 0.50, blue: 0.26)), style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
        case .cave:
            context.fill(Path(roundedRect: CGRect(x: 38, y: 52, width: 24, height: 38), cornerSize: CGSize(width: 12, height: 12)),
                         with: .color(ink))
        case .mesa:
            for (y, inset) in [(CGFloat(56), CGFloat(26)), (70, 21)] {
                var p = Path(); p.move(to: CGPoint(x: inset, y: y)); p.addLine(to: CGPoint(x: 100 - inset, y: y))
                context.stroke(p, with: .color(ink.opacity(0.45)), style: StrokeStyle(lineWidth: 2.5))
            }
        case .dune:
            context.fill(Path(ellipseIn: CGRect(x: 64, y: 8, width: 17, height: 17)), with: .color(.yellow))
        default:
            break
        }
    }
}

/// Map pin for a landmark during timeline playback.
final class LandmarkAnnotation: NSObject, MKAnnotation {
    let landmark: Landmark
    /// True when the landmark stands as a minimal dot marker instead of its
    /// pictorial glyph (fix round 2, Nov 29 2026: at wide zooms only
    /// representative landmarks earn a glyph; every other earned landmark
    /// stays on the map as a dot, so icons neither repeat as wallpaper nor
    /// disappear). Flips in place as the zoom changes.
    var isDot = false
    /// The glyph's edge length in points at the current framing, set by
    /// the map coordinator from the region span (see
    /// `LandmarkDisplaySelector.glyphSize`): full size close in, smaller
    /// at wide zooms, where a fixed 56 pt glyph covered whole states
    /// (owner, Nov 29 2026). Dots render at the same size so a pin's
    /// ground anchor never jumps when its form or size flips.
    var glyphSize: CGFloat = 56
    /// Arrival choreography (playback round 3): how long after the view
    /// is added its pop-in starts, assigned by the map coordinator so a
    /// stop's landmarks stagger in behind its flag.
    var popInDelay: TimeInterval = 0
    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: landmark.coordinate.latitude, longitude: landmark.coordinate.longitude)
    }
    var title: String? { landmark.name }

    init(_ landmark: Landmark) {
        self.landmark = landmark
    }
}

final class LandmarkAnnotationView: MKAnnotationView {
    static let reuseIdentifier = "LandmarkAnnotation"
    static let size = CGSize(width: 56, height: 56)
    private static var images: [String: UIImage] = [:]

    override var annotation: MKAnnotation? {
        didSet { configure() }
    }

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        frame = CGRect(origin: .zero, size: Self.size)
        // The art's base, not its middle, sits on the coordinate.
        centerOffset = CGPoint(x: 0, y: -Self.size.height * 0.42)
        canShowCallout = true
        displayPriority = .required
        collisionMode = .none
        configure()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func configure() {
        guard let annotation = annotation as? LandmarkAnnotation else { return }
        // The view takes the framing's glyph size (see
        // `LandmarkAnnotation.glyphSize`); the ground anchor scales with
        // it, so the pin's base stays on its coordinate at every zoom.
        let glyphSize = annotation.glyphSize
        frame.size = CGSize(width: glyphSize, height: glyphSize)
        centerOffset = CGPoint(x: 0, y: -glyphSize * 0.42)
        image = annotation.isDot ? Self.dotImage(size: glyphSize)
            : Self.image(for: annotation.landmark.style, size: glyphSize)
        accessibilityLabel = annotation.landmark.name
    }

    /// Re-render after the coordinator flipped this pin between its glyph
    /// and dot forms (a zoom change crossing a display gate), or changed
    /// its glyph size (a zoom change crossing a size band).
    func applyDisplayMode() { configure() }

    /// The minimal marker for a non-representative earned landmark: a small
    /// ink dot with a white ring, drawn at the same ground anchor as the
    /// glyphs (the coordinate sits at the glyph base, (28, 51.5) in the
    /// original 56x56 canvas; the geometry scales with the canvas), so a
    /// pin never jumps when its form flips.
    static func dotImage(size: CGFloat = 56) -> UIImage? {
        if let cached = dotImageCache[size] { return cached }
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: size, height: size))
        let image = renderer.image { context in
            let cg = context.cgContext
            let diameter = size * 13 / 56
            let rect = CGRect(x: size / 2 - diameter / 2, y: size * 51.5 / 56 - diameter / 2,
                              width: diameter, height: diameter)
            cg.setFillColor(UIColor(red: 0.23, green: 0.16, blue: 0.13, alpha: 1).cgColor)
            cg.fillEllipse(in: rect)
            cg.setStrokeColor(UIColor.white.cgColor)
            cg.setLineWidth(size * 2 / 56)
            cg.strokeEllipse(in: rect.insetBy(dx: size / 56, dy: size / 56))
        }
        dotImageCache[size] = image
        return image
    }
    private static var dotImageCache: [CGFloat: UIImage] = [:]

    static func image(for style: Landmark.Style, size: CGFloat = 56) -> UIImage? {
        let key = "\(style)@\(Int(size))"
        if let cached = images[key] { return cached }
        let renderer = ImageRenderer(content: LandmarkArt(style: style).frame(width: size, height: size))
        renderer.scale = 3
        let image = renderer.uiImage
        images[key] = image
        return image
    }

    /// Cartoon pop-in when a landmark first appears. Dots do not pop: they
    /// are quiet background markers, and dozens springing at once reads as
    /// noise (and costs animation time on the playback frame budget).
    /// `delay` staggers a stop's landmarks in behind its flag (playback
    /// round 3 arrival choreography).
    func popIn(delay: TimeInterval = 0) {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        guard (annotation as? LandmarkAnnotation)?.isDot == false else { return }
        transform = CGAffineTransform(scaleX: 0.05, y: 0.05).translatedBy(x: 0, y: 40)
        UIView.animate(withDuration: 0.55, delay: delay, usingSpringWithDamping: 0.5, initialSpringVelocity: 0.8) {
            self.transform = .identity
        }
    }
}

/// The entry flag's artwork: the flag itself flying from a short pole
/// planted on the entry's location, with the entry's month/year captioned
/// under it. Just the flag, no banner or backing behind it (owner ruling
/// 2026-11-28: the white bowed banner read as a white border around the
/// flag). The flag glyph's own waving shape carries the 2.5D read.
///
/// The stack is leading-aligned and the caption is fixed-size, so the
/// artwork's ideal size grows with the caption: the rendered image sizes
/// to its content and the date can never ellipsize (fix round 2, Nov 29
/// 2026: the old fixed 44 pt canvas truncated "04/2017" to "04/2...").
/// The pole's foot sits at (6.5, 34) in artwork coordinates whatever the
/// caption width, which is what the annotation view anchors on.
struct EntryFlagArt: View {
    let flag: String
    let dateLabel: String
    /// Whether the date caption shows. Zoomed far out the map drops only
    /// the label (owner ruling, Nov 29 2026); the flag itself always stays.
    var showsLabel = true

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ZStack(alignment: .topLeading) {
                // The flag, flying right from the pole.
                Text(flag)
                    .font(.system(size: 19))
                    .frame(width: 30, height: 20)
                    .offset(x: 7, y: 1)
                // The pole, planted at the bottom of the group.
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(Color(white: 0.22))
                    .frame(width: 3, height: 34)
                    .offset(x: 5, y: 0)
                    .shadow(color: .black.opacity(0.3), radius: 1.5, x: 1, y: 1)
            }
            .frame(width: 40, height: 34)

            // The caption: the entry's month and year, under the flag.
            if showsLabel {
                Text(dateLabel)
                    .font(.system(size: 9, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(Color.black.opacity(0.55), in: Capsule())
            }
        }
    }
}

/// Whether an entry flag shows its date label at a given map span. Pure,
/// so the owner's zoom rule is testable without a map: labels show at all
/// normal zooms and drop only when zoomed far out (past the selector's
/// country-only span); the flag itself never drops.
enum EntryFlagPresentation {
    static func showsDateLabel(latitudeDelta: Double) -> Bool {
        latitudeDelta <= LandmarkDisplaySelector.countryOnlySpan
    }
}

/// Map flag for one timeline entry during playback.
final class EntryFlagAnnotation: NSObject, MKAnnotation {
    var flag: EntryFlag
    /// Whether the date caption currently renders (a function of the map's
    /// zoom, driven by the coordinator; see `EntryFlagPresentation`).
    var showsLabel = true
    /// Arrival choreography (playback round 3): the flag pops first when
    /// its stop lands; see `LandmarkAnnotation.popInDelay`.
    var popInDelay: TimeInterval = 0
    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: flag.coordinate.latitude, longitude: flag.coordinate.longitude)
    }
    var title: String? { "\(flag.countryCode) \(flag.dateLabel)" }

    init(_ flag: EntryFlag) {
        self.flag = flag
    }
}

final class EntryFlagAnnotationView: MKAnnotationView {
    static let reuseIdentifier = "EntryFlag"
    /// Nominal size before the first configure sizes the view to its image.
    static let size = CGSize(width: 44, height: 56)
    private static var images: [String: UIImage] = [:]

    override var annotation: MKAnnotation? {
        didSet { configure() }
    }

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        frame = CGRect(origin: .zero, size: Self.size)
        canShowCallout = false
        displayPriority = .defaultHigh
        collisionMode = .none
        configure()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func configure() {
        guard let annotation = annotation as? EntryFlagAnnotation else { return }
        let flag = annotation.flag
        image = Self.image(for: flag, showsLabel: annotation.showsLabel)
        if let image {
            // The view takes the image's size (the artwork sizes to its
            // content), and the pole's foot, not the view's middle, sits on
            // the coordinate: the pole base is at (6.5, 34) in the artwork,
            // the caption hangs below it.
            frame.size = image.size
            centerOffset = CGPoint(x: image.size.width / 2 - 6.5, y: image.size.height / 2 - 34)
        }
        accessibilityLabel = "Visited \(flag.countryCode), \(flag.dateLabel)"
    }

    /// Re-render after the coordinator flipped the date label's visibility
    /// (the zoom crossed the far-out threshold in either direction).
    func applyLabelVisibility() { configure() }

    static func image(for flag: EntryFlag, showsLabel: Bool = true) -> UIImage? {
        // The caption differs per entry, so the cache key carries it, and
        // the label mode, too.
        let key = "\(flag.countryCode)|\(flag.dateLabel)|\(showsLabel ? "label" : "bare")"
        if let cached = images[key] { return cached }
        // No fixed frame: the renderer takes the artwork's ideal size, so
        // the canvas fits the full caption by construction.
        let renderer = ImageRenderer(content: EntryFlagArt(
            flag: flag.flag, dateLabel: flag.dateLabel, showsLabel: showsLabel))
        renderer.scale = 3
        let image = renderer.uiImage
        images[key] = image
        return image
    }

    /// The same springy pop-in landmarks use when they first appear;
    /// `delay` is the arrival choreography's flag beat (playback round 3).
    func popIn(delay: TimeInterval = 0) {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        transform = CGAffineTransform(scaleX: 0.05, y: 0.05).translatedBy(x: 0, y: 40)
        UIView.animate(withDuration: 0.55, delay: delay, usingSpringWithDamping: 0.5, initialSpringVelocity: 0.8) {
            self.transform = .identity
        }
    }
}

/// The moving tip of the journey line.
final class JourneyHeadAnnotation: NSObject, MKAnnotation {
    @objc dynamic var coordinate: CLLocationCoordinate2D

    init(_ coordinate: CLLocationCoordinate2D) {
        self.coordinate = coordinate
    }
}

#Preview {
    ScrollView {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(80)), count: 4)) {
            ForEach(Landmark.Style.allCases, id: \.self) { style in
                LandmarkArt(style: style).frame(width: 80, height: 80)
            }
        }
    }
}
