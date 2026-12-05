import MapKit
import SwiftUI
import UIKit

/// Playful bubble-style annotation view for photo pins
class PhotoBubbleAnnotationView: MKAnnotationView {
    private let bubbleView = UIView()
    private let iconView = UIImageView()
    private let badgeView = UIView()
    private let badgeLabel = UILabel()
    private var gradientLayer: CAGradientLayer?

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        setupView()
    }

    required init?(coder aDecoder: NSCoder) {
        super.init(coder: aDecoder)
        setupView()
    }

    private func setupView() {
        canShowCallout = false
        frame = CGRect(x: 0, y: 0, width: 44, height: 52)
        centerOffset = CGPoint(x: 0, y: -26)
        displayPriority = .defaultHigh

        // Main bubble - circular with playful gradient
        let bubbleSize: CGFloat = 44
        bubbleView.frame = CGRect(x: 0, y: 0, width: bubbleSize, height: bubbleSize)
        bubbleView.layer.cornerRadius = bubbleSize / 2
        bubbleView.clipsToBounds = true
        addSubview(bubbleView)

        // Gradient background
        let gradient = CAGradientLayer()
        gradient.frame = bubbleView.bounds
        gradient.cornerRadius = bubbleSize / 2
        gradient.startPoint = CGPoint(x: 0, y: 0)
        gradient.endPoint = CGPoint(x: 1, y: 1)
        bubbleView.layer.addSublayer(gradient)
        gradientLayer = gradient

        // White inner ring for depth
        let innerRing = UIView(frame: bubbleView.bounds.insetBy(dx: 2, dy: 2))
        innerRing.backgroundColor = .clear
        innerRing.layer.cornerRadius = (bubbleSize - 4) / 2
        innerRing.layer.borderWidth = 2
        innerRing.layer.borderColor = UIColor.white.withAlphaComponent(0.5).cgColor
        bubbleView.addSubview(innerRing)

        // Photo icon in center
        let iconSize: CGFloat = 22
        iconView.frame = CGRect(
            x: (bubbleSize - iconSize) / 2,
            y: (bubbleSize - iconSize) / 2,
            width: iconSize,
            height: iconSize
        )
        iconView.contentMode = .scaleAspectFit
        iconView.tintColor = .white
        bubbleView.addSubview(iconView)

        // Badge for count - positioned at bottom right
        let badgeSize: CGFloat = 20
        badgeView.frame = CGRect(
            x: bubbleSize - badgeSize + 4,
            y: bubbleSize - badgeSize + 4,
            width: badgeSize,
            height: badgeSize
        )
        badgeView.backgroundColor = .white
        badgeView.layer.cornerRadius = badgeSize / 2
        badgeView.layer.shadowColor = UIColor.black.cgColor
        badgeView.layer.shadowOffset = CGSize(width: 0, height: 1)
        badgeView.layer.shadowRadius = 2
        badgeView.layer.shadowOpacity = 0.3
        addSubview(badgeView)

        // Badge label
        badgeLabel.frame = badgeView.bounds
        badgeLabel.font = .systemFont(ofSize: 10, weight: .bold)
        badgeLabel.textAlignment = .center
        badgeLabel.adjustsFontSizeToFitWidth = true
        badgeLabel.minimumScaleFactor = 0.6
        badgeView.addSubview(badgeLabel)

        // Soft shadow under bubble
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOffset = CGSize(width: 0, height: 3)
        layer.shadowRadius = 6
        layer.shadowOpacity = 0.2
    }

    func configure(photoCount: Int, isCluster: Bool) {
        // Format count
        let countText: String
        if photoCount >= 10000 {
            countText = "\(photoCount / 1000)k"
        } else if photoCount >= 1000 {
            countText = String(format: "%.1fk", Double(photoCount) / 1000.0)
        } else {
            countText = "\(photoCount)"
        }

        // Set icon
        let config = UIImage.SymbolConfiguration(weight: .medium)
        let iconName = isCluster ? "photo.stack.fill" : "camera.fill"
        iconView.image = UIImage(systemName: iconName, withConfiguration: config)

        // Fun gradient colors based on count
        let colors: [CGColor]
        let badgeColor: UIColor

        if photoCount >= 1000 {
            // Hot pink to orange gradient
            colors = [
                UIColor(red: 1.0, green: 0.4, blue: 0.6, alpha: 1.0).cgColor,
                UIColor(red: 1.0, green: 0.6, blue: 0.3, alpha: 1.0).cgColor
            ]
            badgeColor = UIColor(red: 1.0, green: 0.4, blue: 0.5, alpha: 1.0)
        } else if photoCount >= 100 {
            // Purple to pink gradient
            colors = [
                UIColor(red: 0.6, green: 0.4, blue: 1.0, alpha: 1.0).cgColor,
                UIColor(red: 1.0, green: 0.5, blue: 0.8, alpha: 1.0).cgColor
            ]
            badgeColor = UIColor(red: 0.7, green: 0.4, blue: 0.9, alpha: 1.0)
        } else if photoCount >= 10 {
            // Teal to green gradient
            colors = [
                UIColor(red: 0.2, green: 0.8, blue: 0.8, alpha: 1.0).cgColor,
                UIColor(red: 0.4, green: 0.9, blue: 0.6, alpha: 1.0).cgColor
            ]
            badgeColor = UIColor(red: 0.2, green: 0.7, blue: 0.7, alpha: 1.0)
        } else {
            // Sky blue to light purple gradient
            colors = [
                UIColor(red: 0.4, green: 0.7, blue: 1.0, alpha: 1.0).cgColor,
                UIColor(red: 0.7, green: 0.6, blue: 1.0, alpha: 1.0).cgColor
            ]
            badgeColor = UIColor(red: 0.5, green: 0.6, blue: 0.95, alpha: 1.0)
        }

        gradientLayer?.colors = colors
        badgeLabel.text = countText
        badgeLabel.textColor = badgeColor

        // Adjust badge size for larger numbers
        let textWidth = countText.size(withAttributes: [.font: badgeLabel.font!]).width
        let newBadgeWidth = max(20, textWidth + 8)
        badgeView.frame = CGRect(
            x: 44 - newBadgeWidth + 4,
            y: 44 - 20 + 4,
            width: newBadgeWidth,
            height: 20
        )
        badgeView.layer.cornerRadius = 10
        badgeLabel.frame = badgeView.bounds
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        badgeLabel.text = nil
        iconView.image = nil
    }
}

/// Helper to normalize country codes between boundary data and app data
/// Some boundary data uses different codes (e.g., CN-TW for Taiwan vs TW in app)
private func normalizedCountryCode(_ boundaryCode: String) -> String {
    // Map boundary codes to app codes
    let boundaryToAppMapping = [
        "CN-TW": "TW",  // Taiwan
    ]
    return boundaryToAppMapping[boundaryCode] ?? boundaryCode
}

/// Custom annotation for photo locations
class PhotoPinAnnotation: NSObject, MKAnnotation {
    dynamic var coordinate: CLLocationCoordinate2D
    let photoCount: Int
    let countryCode: String?
    let regionName: String?
    let photoAssetIDs: [String]
    let gridKey: String

    init(photoLocation: PhotoLocation) {
        self.coordinate = photoLocation.coordinate
        self.photoCount = photoLocation.photoCount
        self.countryCode = photoLocation.countryCode
        self.regionName = photoLocation.regionName
        self.photoAssetIDs = photoLocation.photoAssetIDs
        self.gridKey = photoLocation.gridKey
        super.init()
    }

    var title: String? {
        if photoCount == 1 {
            return "1 photo"
        } else {
            return "\(photoCount) photos"
        }
    }

    var subtitle: String? {
        regionName
    }
}

/// A visited or passed-through gazetteer city on the map's city layer.
struct CityMapPin: Hashable {
    let city: City
    let isTransit: Bool
}

class CityPinAnnotation: NSObject, MKAnnotation {
    let pin: CityMapPin
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: pin.city.latitude, longitude: pin.city.longitude) }
    var title: String? { pin.city.name }
    var subtitle: String? {
        if pin.city.isNationalCapital { return "Capital" }
        if pin.city.isSubdivisionCapital { return "State capital" }
        return pin.isTransit ? "Passed through" : nil
    }

    init(pin: CityMapPin) {
        self.pin = pin
        super.init()
    }
}

/// City-radius shading drawn under a city pin, one per match area.
final class CityCircleOverlay: MKCircle {
    var isTransit = false
}

/// The points of the journey's current leg, as a pure value the map update and the
/// tests share: the great-circle arc from the trail's last point to the CURRENT head
/// position, subdivided so a plain renderer draws the same curve a geodesic polyline
/// would. The last point is exactly the tip, every frame: the drawn line ends where
/// the head is, not at the last revealed stop.
enum JourneyLegGeometry {
    static let subdivisions = 16

    static func points(trail: [GeoPoint], tip: GeoPoint?) -> [GeoPoint] {
        points(trail: trail, tip: tip, subdivisions: subdivisions)
    }

    /// The same arc with its resolution priced by the leg's length against the
    /// visible span: a segment should span a small, roughly constant share of the
    /// screen, so a world-crossing leg at world zoom needs few points (the arc is
    /// nearly straight on screen) while a short hop under a tight camera gets the
    /// full curve. Rebuilding a fixed dense arc every frame at far zoom was pure
    /// waste; this keeps the per-frame cost proportional to what is visible.
    static func points(trail: [GeoPoint], tip: GeoPoint?, latitudeDelta: Double) -> [GeoPoint] {
        guard let tip, let last = trail.last, tip != last else { return [] }
        return points(trail: trail, tip: tip,
                      subdivisions: subdivisions(legDegrees: last.angularDistanceDegrees(to: tip),
                                                 spanDegrees: latitudeDelta))
    }

    static func points(trail: [GeoPoint], tip: GeoPoint?, subdivisions count: Int) -> [GeoPoint] {
        guard let tip, let last = trail.last, tip != last else { return [] }
        return (0...count).map {
            last.interpolated(to: tip, fraction: Double($0) / Double(count))
        }
    }

    /// Segments for a leg of `legDegrees` seen across a `spanDegrees` window: about
    /// one segment per twentieth of the window, clamped so tiny hops stay cheap
    /// and huge legs stay bounded.
    static func subdivisions(legDegrees: Double, spanDegrees: Double) -> Int {
        guard spanDegrees > 0, legDegrees > 0 else { return subdivisions }
        // The epsilon keeps a leg whose computed angle lands a hair above an
        // exact segment boundary from jumping a whole segment.
        return min(48, max(4, Int(ceil(20 * legDegrees / spanDegrees - 1e-9))))
    }
}

/// The settled trail's drawn points: each leg of the journey replaced by its
/// great-circle arc, with the arc resolution priced by the leg's length (about a
/// point every 1.5 degrees, capped per leg). The trail used to be an
/// `MKGeodesicPolyline`, leaving both the interpolation and the rasterization to
/// MapKit's tile pipeline; pre-interpolating keeps the point count, and therefore
/// the redraw cost when the trail grows, bounded and known.
///
/// Two guarantees the map update relies on, both pinned by tests:
/// - Every stop is a vertex of the output (each leg ends exactly on its stop).
/// - Append stability: the points for a prefix of the journey are a prefix of
///   the points for the whole journey, because each leg's arc depends only on
///   the leg itself. A new stop therefore only APPENDS points; nothing already
///   drawn ever moves or disappears.
/// Round 3 broke both past ~45 stops of a long journey: once the raw count
/// crossed a global 900-point budget, the whole path was resampled by index
/// stride at every new stop, so most stops stopped being vertices (374 of 420
/// in the round-4 fixture), every earlier point moved, and the overlay was
/// invalidated across its whole extent at every settle, so on the device the
/// lines effectively stopped appearing. The per-leg cap stays (it bounds each
/// leg's cost); the global resample is gone, so the total grows linearly with
/// the number of legs, a few points per leg in practice.
enum JourneyTrailGeometry {
    static let maxPointsPerLeg = 24

    static func points(for trail: [GeoPoint]) -> [GeoPoint] {
        guard let first = trail.first else { return [] }
        var result = [first]
        for (a, b) in zip(trail, trail.dropFirst()) where a != b {
            let degrees = a.angularDistanceDegrees(to: b)
            let segments = min(maxPointsPerLeg, max(1, Int(ceil(degrees / 1.5))))
            for i in 1...segments {
                result.append(a.interpolated(to: b, fraction: Double(i) / Double(segments)))
            }
        }
        return result
    }
}

/// The journey's current leg as ONE persistent overlay whose points the coordinator
/// mutates in place. FOLLOW-UP (build 2806, "lines missing / lagging"): the pre-fix
/// design rebuilt a brand-new leg polyline overlay on EVERY frame (the tip moves
/// every frame, so the overlay was removed and re-added every ~33 ms). MapKit
/// rasterizes overlays asynchronously, so an overlay torn down within a frame or
/// two routinely never appeared at all, and the only line segment near the head was
/// exactly the one being churned: mid-leg frames showed no line near the head, and
/// the visible line ended at the last settled stop, one leg behind the playhead.
/// This overlay is added once per leg, updated in place, and removed only when the
/// leg completes (its points then join the settled trail).
class JourneyLegOverlay: NSObject, MKOverlay {
    private(set) var points: [CLLocationCoordinate2D] = []

    /// The extent MapKit registered for this overlay when the coordinator
    /// last added it to the map. MapKit builds the overlay's tile coverage
    /// from `boundingMapRect` at add time and does not extend that
    /// coverage when the points grow in place, so the reported rect is
    /// pinned to this registered extent, and the coordinator re-registers
    /// the overlay (remove + add, under a freshly padded extent) whenever
    /// the points escape it. Without the pin, everything a long-lived
    /// overlay grows into beyond its first extent is never rasterized, at
    /// any zoom (round 5: the settled trail's legs past its first leg
    /// never drew, so the line looked disconnected).
    var registeredExtent: MKMapRect?

    var coordinate: CLLocationCoordinate2D {
        points.last ?? CLLocationCoordinate2D(latitude: 0, longitude: 0)
    }

    var boundingMapRect: MKMapRect {
        registeredExtent ?? pointsExtent
    }

    /// The tight extent of the current points.
    var pointsExtent: MKMapRect {
        guard let first = points.first else { return .null }
        var rect = MKMapRect(origin: MKMapPoint(first), size: MKMapSize(width: 0, height: 0))
        for point in points.dropFirst() {
            rect = rect.union(MKMapRect(origin: MKMapPoint(point), size: MKMapSize(width: 0, height: 0)))
        }
        return rect
    }

    /// Replaces the leg's points; returns the map rect the renderer must redraw
    /// (the union of the old and new extents, so no stale segment survives).
    func update(points newPoints: [CLLocationCoordinate2D]) -> MKMapRect {
        let old = pointsExtent
        points = newPoints
        return old.isNull ? pointsExtent : old.union(pointsExtent)
    }

    /// Replaces the points of a path that only grows by appending (the settled
    /// trail: `JourneyTrailGeometry` is append-stable). When the new points
    /// extend the old ones, only the grown tail can have changed, so the dirty
    /// rect covers just the segment from the previous last point onward, and
    /// MapKit re-rasterizes a few tiles instead of the whole journey extent at
    /// every stop. Any other change (a rewind, a seek, a different path) falls
    /// back to the union of the old and new extents.
    func updateGrowing(points newPoints: [CLLocationCoordinate2D]) -> MKMapRect {
        let oldPoints = points
        guard newPoints.count > oldPoints.count,
              let anchor = oldPoints.last,
              zip(newPoints, oldPoints).allSatisfy({ pair in
                  pair.0.latitude == pair.1.latitude && pair.0.longitude == pair.1.longitude
              })
        else { return update(points: newPoints) }
        var rect = MKMapRect(origin: MKMapPoint(anchor), size: MKMapSize(width: 0, height: 0))
        for point in newPoints.dropFirst(oldPoints.count - 1) {
            rect = rect.union(MKMapRect(origin: MKMapPoint(point), size: MKMapSize(width: 0, height: 0)))
        }
        points = newPoints
        return rect
    }
}

/// Draws a `JourneyLegOverlay`'s CURRENT points at the one constant journey line
/// width, in screen points at any zoom (`lineWidth / zoomScale`).
final class JourneyLegRenderer: MKOverlayRenderer {
    override func draw(_ mapRect: MKMapRect, zoomScale: MKZoomScale, in context: CGContext) {
        guard let leg = overlay as? JourneyLegOverlay, leg.points.count >= 2 else { return }
        let path = CGMutablePath()
        for (index, coordinate) in leg.points.enumerated() {
            let point = point(for: MKMapPoint(coordinate))
            if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        context.addPath(path)
        context.setStrokeColor(UIColor.systemOrange.cgColor)
        context.setLineWidth(JourneyLineStyle.width(forZoomScale: zoomScale) / zoomScale)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.strokePath()
    }
}

/// The settled trail as a persistent overlay, sharing the leg overlay's
/// mutate-in-place machinery: when a new stop settles, only the grown end of the
/// trail changes, and the renderer redraws just the dirty rect instead of
/// re-rasterizing a world-spanning overlay.
final class JourneyTrailOverlay: JourneyLegOverlay {}

/// Draws the trail's CURRENT points with the pink-to-orange-to-yellow gradient
/// along the path, at the same zoom-mapped width as the leg. This replaces
/// `MKGradientPolylineRenderer`, whose stroke is rasterized into MapKit's zoom
/// tiles: while the follow camera zooms, stale tiles are scaled rather than
/// redrawn, so the width the line had when the camera was in close persisted,
/// magnified, when it pulled far out (owner report, Nov 28 2026: lines "remain
/// thick from zooming in and not resizing"). A custom renderer computes its
/// width from the live zoom scale on every draw, so it cannot drift.
final class JourneyTrailRenderer: MKOverlayRenderer {
    #if DEBUG
    /// Diagnostic hook (round 5): every draw call's rect, zoom scale and the
    /// point count it drew, so tests can verify MapKit actually asked for
    /// tiles covering the whole trail with the CURRENT points. The owner's
    /// disconnect reports are invisible to geometry tests: the points are
    /// provably continuous, so the only place a leg can vanish is between
    /// the overlay's points and the tiles MapKit chooses to (re)draw.
    nonisolated(unsafe) static var drawCalls: [(rect: MKMapRect, zoomScale: MKZoomScale, pointCount: Int)] = []
    #endif
    private static let gradientColors: [UIColor] = [.systemPink, .systemOrange, .systemYellow]
    private static let gradientLocations: [CGFloat] = [0, 0.6, 1]

    /// The user's trail persistence choice (a playback setting, default keep).
    /// Changing it only changes alphas; the coordinator invalidates the trail
    /// when it flips so the new mode applies to the whole path at once.
    var trailMode: AppSettings.PlaybackTrailMode = .keep

    override func draw(_ mapRect: MKMapRect, zoomScale: MKZoomScale, in context: CGContext) {
        guard let trail = overlay as? JourneyTrailOverlay, trail.points.count >= 2 else { return }
        #if DEBUG
        Self.drawCalls.append((rect: mapRect, zoomScale: zoomScale, pointCount: trail.points.count))
        #endif
        let pts = trail.points.map { point(for: MKMapPoint($0)) }
        context.setLineWidth(JourneyLineStyle.width(forZoomScale: zoomScale) / zoomScale)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        for i in 1..<pts.count {
            let t = CGFloat(i) / CGFloat(pts.count - 1)
            context.setStrokeColor(Self.color(at: t)
                .withAlphaComponent(Self.alpha(forPathFraction: t, mode: trailMode)).cgColor)
            context.beginPath()
            context.move(to: pts[i - 1])
            context.addLine(to: pts[i])
            context.strokePath()
        }
    }

    /// Alpha of the trail at path fraction `t` (0 = the journey's start,
    /// 1 = its head). Keep mode is full strength everywhere. Fade mode lets
    /// older legs recede toward `fadeFloor` as the journey grows, but they
    /// never vanish, and the newest part of the trail is always full strength.
    /// The moving leg is a separate overlay and is never faded.
    static let fadeFloor: CGFloat = 0.15

    static func alpha(forPathFraction t: CGFloat, mode: AppSettings.PlaybackTrailMode) -> CGFloat {
        switch mode {
        case .keep: return 1
        case .fade: return fadeFloor + (1 - fadeFloor) * pow(t, 1.5)
        }
    }

    /// The gradient color at path fraction `t` (0 = journey start, 1 = the head).
    static func color(at t: CGFloat) -> UIColor {
        let stops = zip(gradientLocations, gradientColors).map { ($0, $1) }
        guard t > 0 else { return gradientColors[0] }
        guard t < 1 else { return gradientColors[gradientColors.count - 1] }
        for i in 1..<stops.count where t <= stops[i].0 {
            let (t0, c0) = stops[i - 1]
            let (t1, c1) = stops[i]
            let f = (t - t0) / (t1 - t0)
            var r0: CGFloat = 0, g0: CGFloat = 0, b0: CGFloat = 0, a0: CGFloat = 0
            var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
            c0.getRed(&r0, green: &g0, blue: &b0, alpha: &a0)
            c1.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
            return UIColor(red: r0 + (r1 - r0) * f, green: g0 + (g1 - g0) * f,
                           blue: b0 + (b1 - b0) * f, alpha: a0 + (a1 - a0) * f)
        }
        return gradientColors[gradientColors.count - 1]
    }
}

/// The journey line's style: one width mapping shared by the settled trail and
/// the moving leg, so the two can never drift apart. The width is in SCREEN
/// points and tracks the map's scale: full weight (`lineWidth`) when zoomed in,
/// a hairline (`farWidth`) at world view, log-linear between. (The pre-#145
/// design rebuilt one world-spanning geodesic overlay every frame; MapKit
/// rasterized it from coarse tiles, which is why the line showed as thick
/// red/orange bands or not at all. #145 split trail and leg into stable
/// overlays; the leg got a custom renderer in the 2806 follow-up, and this
/// mapping keeps both lines proportional at every zoom.)
enum JourneyLineStyle {
    static let lineWidth: CGFloat = 4
    static let farWidth: CGFloat = 1.75
    /// Zoom scales (screen points per map point) bracketing the mapping: at or
    /// above the close scale the line is full width, at or below the far scale
    /// it is `farWidth`. A world view sits near 2e-6; playback's tightest
    /// framing (a 10-degree span) near 1e-4.
    static let closeZoomScale: CGFloat = 2e-4
    static let farZoomScale: CGFloat = 4e-6

    static func width(forZoomScale zoomScale: MKZoomScale) -> CGFloat {
        let z = CGFloat(zoomScale)
        guard z.isFinite, z > 0 else { return lineWidth }
        if z >= closeZoomScale { return lineWidth }
        if z <= farZoomScale { return farWidth }
        let t = (log(z) - log(farZoomScale)) / (log(closeZoomScale) - log(farZoomScale))
        return farWidth + (lineWidth - farWidth) * t
    }
}

/// Which of the earned, revealed landmarks stand on the map at a given framing,
/// and in which form. Pure, so the density rules are testable without a map:
/// - Every earned landmark inside the visible region (plus a small margin)
///   stands on the map in SOME form (fix round 2, Nov 29 2026, owner: icons
///   must not disappear at normal zooms). What the zoom decides is only the
///   FORM: a pictorial glyph for the landmarks that earn one here, a
///   minimal dot for the rest.
/// - Tier gate by span for glyphs: past `countryOnlySpan` degrees only
///   country-tier glyphs; past `subdivisionSpan`, country + subdivision;
///   closer in, all tiers. Landmarks past their gate stand as dots.
/// - At most one glyph per city: landmarks that carry a city share its slot
///   (the highest-priority one represents it); landmarks without a city
///   (national parks, areal sights) are each their own place (owner,
///   Nov 28 2026: "one per city, not 20 in St. Petersburg"). The city's
///   other landmarks stand as dots.
/// - Representatives are glyph-eligible at EVERY gate and seated first: a
///   capital city's representative (so a capital is never crowded out) and,
///   in the big countries of `subdivisionSpreadCountries`, one
///   representative per subdivision (so the US spreads across states
///   instead of showing one country landmark). Before fix round 2 the
///   promotion stopped at the widest gate, which is why Mount Rushmore,
///   South Dakota's representative, vanished from the full-US view.
/// - Priority otherwise is tier first (country before subdivision before
///   city), then CATALOG ORDER; a greedy spacing pass drops any icon that
///   would land within the icon's own footprint of an accepted one, and the
///   total is capped at `maxShown`, so icons never pile up.
/// - Priority deliberately does NOT involve the view center (feedback round,
///   Nov 28 2026: "icons flip back and forth"). It used to break ties by
///   nearest-the-center, so as the follow camera glided, the representative
///   chosen for a city or subdivision swapped back and forth and the spacing
///   pass re-seated the whole set every frame: icons visibly flipped and
///   re-popped. With a center-independent order, the selection for a given
///   landmark set and span is a pure function of the set: a place's
///   representative cannot change unless the set itself changes.
enum LandmarkDisplaySelector {
    static let countryOnlySpan = 30.0
    static let subdivisionSpan = 9.0
    static let maxShown = 40
    /// Glyph edge length in points for a framing span. Landmark icons
    /// used to be a fixed 56 pt at every zoom: a screen-fixed size spans
    /// more ground the further out the map is, so at the continental
    /// framing a handful of glyphs covered whole states (owner, Nov 29
    /// 2026: "still lots of mountains", the peak triangles huge over the
    /// Pacific Northwest, California and the Rockies). The wide gates
    /// shrink the glyph instead; the bands align with the tier gates
    /// above, so a size change and a selection change land together and
    /// the selection quantizer already forces a recompute at exactly
    /// these boundaries. Pure, so the bands are testable without a map.
    static func glyphSize(latitudeDelta: Double) -> CGFloat {
        if latitudeDelta > countryOnlySpan { return 30 }
        if latitudeDelta > subdivisionSpan { return 42 }
        return 56
    }
    /// Icon separation as fractions of the visible span, per axis. Landmark
    /// icons are 56 pt square: on a phone-sized map (about 400 x 850 pt),
    /// 0.15 of the width is ~60 pt and 0.075 of the height ~64 pt, so two
    /// standing icons can never overlap. The fractions are measured in screen
    /// space (longitude NOT compressed by latitude: the map's x axis is linear
    /// in longitude). Round 3 used a single 0.07 fraction in degree space,
    /// about 28 pt at any zoom, half an icon, so selected pairs still
    /// overlapped (round 4).
    static let spacingXFraction = 0.15
    static let spacingYFraction = 0.075
    /// Cap on dot markers per framing: generous (dots are cheap, quiet
    /// markers), but bounded so a fully-earned world cannot flood the map
    /// with annotations. Dots are seated by the standing priority.
    static let maxDots = 160

    /// The display decision for one framing: which landmarks stand as
    /// pictorial glyphs, and which as minimal dots. Every landmark in the
    /// region is in exactly one of the two lists.
    struct Selection: Equatable {
        var glyphs: [Landmark] = []
        var dots: [Landmark] = []
    }

    /// Countries large enough that one country landmark cannot stand for the
    /// whole place: at regional zooms their earned landmarks are represented
    /// per subdivision (one representative per state / province / region), so
    /// a US playback spreads icons across states instead of planting a single
    /// obelisk for the whole country (owner, Nov 28 2026).
    static let subdivisionSpreadCountries: Set<String> = ["US", "CA", "AU", "RU", "CN", "BR", "IN"]

    /// The glyph selection alone (the form most callers and tests want).
    static func select(_ landmarks: [Landmark], center: GeoPoint,
                       latitudeDelta: Double, longitudeDelta: Double,
                       promoted: Set<String> = []) -> [Landmark] {
        selection(landmarks, center: center, latitudeDelta: latitudeDelta, longitudeDelta: longitudeDelta,
                  promoted: promoted).glyphs
    }

    /// `promoted` landmarks (playback only, Dec 1 2026) stand as glyphs
    /// at any zoom and seat before everything else: they are the sights
    /// at the place the journey is currently visiting, and the playback
    /// camera's 10 degree floor would otherwise keep every city-tier
    /// sight a dot for the whole show.
    static func selection(_ landmarks: [Landmark], center: GeoPoint,
                          latitudeDelta: Double, longitudeDelta: Double,
                          promoted: Set<String> = []) -> Selection {
        guard latitudeDelta > 0, longitudeDelta > 0 else { return Selection() }
        let maxTier: Landmark.Tier = latitudeDelta > countryOnlySpan ? .country
            : (latitudeDelta > subdivisionSpan ? .subdivision : .city)
        let halfLat = latitudeDelta * 0.6
        let halfLon = longitudeDelta * 0.6
        let inRegion = landmarks.filter { landmark in
            abs(landmark.coordinate.latitude - center.latitude) <= halfLat
                && longitudeDistance(landmark.coordinate.longitude, center.longitude) <= halfLon
        }
        /// The standing priority: tier first (country before subdivision
        /// before city), then catalog order (position in the input, which the
        /// caller passes in catalog order). Stable across region changes by
        /// design; see the type doc for the flipping bug this fixes.
        let catalogOrder = Dictionary(uniqueKeysWithValues: landmarks.enumerated().map { ($0.element.id, $0.offset) })
        func priority(_ a: Landmark, _ b: Landmark) -> Bool {
            let aPromoted = promoted.contains(a.id), bPromoted = promoted.contains(b.id)
            if aPromoted != bPromoted { return aPromoted }
            if a.tier != b.tier { return a.tier < b.tier }
            return (catalogOrder[a.id] ?? 0) < (catalogOrder[b.id] ?? 0)
        }
        /// One display slot per city: landmarks that carry a city share its
        /// key; landmarks without one (national parks, areal sights) are each
        /// their own place and are never grouped together.
        func cityKey(_ landmark: Landmark) -> String {
            landmark.cityName.map { "\(landmark.countryCode)|\($0)" } ?? landmark.id
        }
        var cityReps: [String: Landmark] = [:]
        for landmark in inRegion {
            let key = cityKey(landmark)
            if let current = cityReps[key], !priority(landmark, current) { continue }
            cityReps[key] = landmark
        }
        var subdivisionReps: [String: Landmark] = [:]
        for landmark in inRegion where subdivisionSpreadCountries.contains(landmark.countryCode) {
            guard let sub = landmark.subdivisionCode else { continue }
            let key = "\(landmark.countryCode)|\(sub)"
            if let current = subdivisionReps[key], !priority(landmark, current) { continue }
            subdivisionReps[key] = landmark
        }
        // Representatives are glyph-eligible at EVERY tier gate (fix round
        // 2): a capital's representative is its country's face at any zoom,
        // and a big country's subdivision representative is its state's
        // face at any zoom. Before, the promotion stopped at the widest
        // gate, so at the full-US view every state representative (Mount
        // Rushmore among them) vanished and only country-tier icons stood.
        func eligible(_ landmark: Landmark) -> Bool {
            if promoted.contains(landmark.id) { return true }
            if landmark.tier <= maxTier { return true }
            if landmark.isCapitalCity, cityReps[cityKey(landmark)]?.id == landmark.id { return true }
            if let sub = landmark.subdivisionCode,
               subdivisionSpreadCountries.contains(landmark.countryCode),
               subdivisionReps["\(landmark.countryCode)|\(sub)"]?.id == landmark.id { return true }
            return false
        }
        let candidates = inRegion.filter(eligible)
        var accepted: [Landmark] = []
        var usedCities = Set<String>()
        func accept(_ landmark: Landmark) {
            guard accepted.count < maxShown, !accepted.contains(landmark) else { return }
            if landmark.cityName != nil, usedCities.contains(cityKey(landmark)) { return }
            let crowded = accepted.contains { other in
                abs(other.coordinate.latitude - landmark.coordinate.latitude) / latitudeDelta < spacingYFraction
                    && longitudeDistance(other.coordinate.longitude, landmark.coordinate.longitude) / longitudeDelta < spacingXFraction
            }
            guard !crowded else { return }
            accepted.append(landmark)
            if landmark.cityName != nil { usedCities.insert(cityKey(landmark)) }
        }
        // Pass 1: capital cities, so a capital is never crowded out by
        // non-capital landmarks through the cap or the spacing pass.
        for landmark in candidates.filter({ $0.isCapitalCity }).sorted(by: priority) {
            accept(landmark)
        }
        // Pass 2: big-country subdivision representatives, so the spread
        // is seated before any single landmark can monopolize the view.
        let repIDs = Set(subdivisionReps.values.map(\.id))
        for landmark in candidates.filter({ repIDs.contains($0.id) }).sorted(by: priority) {
            accept(landmark)
        }
        // Pass 3: everything else, by the standing priority.
        for landmark in candidates.sorted(by: priority) {
            accept(landmark)
        }
        // Everything earned in the region that did not earn a glyph stands
        // as a dot: icons persist at every zoom (owner, Nov 29 2026), and
        // the pictorial glyphs stop repeating as wallpaper because a
        // category's minor entries are dots, not more copies of the glyph.
        let glyphIDs = Set(accepted.map(\.id))
        let dots = inRegion
            .filter { !glyphIDs.contains($0.id) }
            .sorted(by: priority)
            .prefix(maxDots)
        return Selection(glyphs: accepted, dots: Array(dots))
    }

    private static func longitudeDistance(_ a: Double, _ b: Double) -> Double {
        let d = abs(a - b)
        return min(d, 360 - d)
    }
}

/// Whether a cached landmark selection must be recomputed for a new map
/// region. The coordinator re-runs `LandmarkDisplaySelector.select` only
/// when the answer is yes (feedback round, Nov 28 2026): during playback the
/// map updates every ~33 ms and the follow camera glides a fraction of a
/// degree per frame, so re-selecting every frame churned the annotation set
/// (icons swapping and re-popping: the owner's "icons flip back and forth")
/// and burned the frame budget on a full catalog pass. A cached selection
/// stands until the framing changes materially: a different tier gate, the
/// center moved more than a quarter of the span, or the span changed by
/// more than a fifth. Pure, so the rule is testable without a map.
enum LandmarkSelectionQuantizer {
    static func tierGate(forLatitudeDelta delta: Double) -> Int {
        delta > LandmarkDisplaySelector.countryOnlySpan ? 0
            : (delta > LandmarkDisplaySelector.subdivisionSpan ? 1 : 2)
    }

    static func shouldRecompute(cachedCenter: GeoPoint, cachedLatitudeDelta: Double, cachedLongitudeDelta: Double,
                                center: GeoPoint, latitudeDelta: Double, longitudeDelta: Double) -> Bool {
        guard cachedLatitudeDelta > 0, cachedLongitudeDelta > 0, latitudeDelta > 0, longitudeDelta > 0 else { return true }
        if tierGate(forLatitudeDelta: cachedLatitudeDelta) != tierGate(forLatitudeDelta: latitudeDelta) { return true }
        if abs(latitudeDelta - cachedLatitudeDelta) > cachedLatitudeDelta * 0.2 { return true }
        if abs(longitudeDelta - cachedLongitudeDelta) > cachedLongitudeDelta * 0.2 { return true }
        if abs(center.latitude - cachedCenter.latitude) > cachedLatitudeDelta * 0.25 { return true }
        let dLon = abs(center.longitude - cachedCenter.longitude)
        if min(dLon, 360 - dLon) > cachedLongitudeDelta * 0.25 { return true }
        return false
    }
}

/// Which boundary overlays can change color between two snapshots of the
/// color inputs. A boundary overlay's rendered color depends only on its own
/// code (its membership in the visited/bucket sets, its coverage value, and
/// whether it is the selected country), so the symmetric differences of the
/// inputs are exactly the overlays worth refreshing. Pure, so the rule is
/// testable without a map.
enum OverlayColorChanges {
    static func changedCodes(
        oldVisitedCountries: Set<String>, newVisitedCountries: Set<String>,
        oldBucketCountries: Set<String>, newBucketCountries: Set<String>,
        oldVisitedStates: Set<String>, newVisitedStates: Set<String>,
        oldBucketStates: Set<String>, newBucketStates: Set<String>,
        oldCoverage: [String: Double], newCoverage: [String: Double],
        oldSelected: String?, newSelected: String?
    ) -> Set<String> {
        var codes = oldVisitedCountries.symmetricDifference(newVisitedCountries)
        codes.formUnion(oldBucketCountries.symmetricDifference(newBucketCountries))
        codes.formUnion(oldVisitedStates.symmetricDifference(newVisitedStates))
        codes.formUnion(oldBucketStates.symmetricDifference(newBucketStates))
        for (code, value) in newCoverage where oldCoverage[code] != value {
            codes.insert(code)
        }
        for code in oldCoverage.keys where newCoverage[code] == nil {
            codes.insert(code)
        }
        if oldSelected != newSelected {
            if let oldSelected { codes.insert(oldSelected) }
            if let newSelected { codes.insert(newSelected) }
        }
        return codes
    }
}

/// A map view that displays country boundaries with visited status highlighting
extension JourneyCamera {
    /// The MapKit region showing this framing.
    var coordinateRegion: MKCoordinateRegion {
        MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: center.latitude, longitude: center.longitude),
            span: MKCoordinateSpan(latitudeDelta: latitudeDelta, longitudeDelta: longitudeDelta)
        )
    }

    init(region: MKCoordinateRegion) {
        self.init(
            center: GeoPoint(latitude: region.center.latitude, longitude: region.center.longitude),
            latitudeDelta: region.span.latitudeDelta,
            longitudeDelta: region.span.longitudeDelta
        )
    }
}

/// The journey follow camera's state machine, extracted from the map
/// coordinator (playback round 3, Nov 29 2026) so the follow, takeover
/// and recenter rules are testable without a map. The thresholds are the
/// ones the coordinator has always used: the user has taken over when
/// the live region's center is more than 0.2 degrees, or its span more
/// than 5% + 0.01 degrees, from the region the follow last applied; a
/// step whose eased camera is within 0.02 degrees and 0.5% of the
/// applied one is converged and not re-applied (re-applying it kept
/// MapKit re-rasterizing through every dwell, fix round 2).
struct JourneyFollowState: Equatable {
    /// The camera the follow is currently easing toward the target with.
    var camera: JourneyCamera?
    /// The framing read back from the map after the last apply: the
    /// takeover baseline.
    var baseline: JourneyCamera?
    /// The last camera actually applied to the map.
    var applied: JourneyCamera?
    /// True once the user has taken the map over; following stays off
    /// until a recenter (or a new journey, which resets the state).
    var disabled = false

    enum Step: Equatable {
        /// No journey to follow (empty path): the state was reset.
        case reset
        /// Following is disabled (the user has the map).
        case disabled
        /// The live region no longer matches the baseline: the user
        /// took over with this step, and following just turned off.
        case tookOver
        /// The eased camera has effectively arrived; do not re-apply.
        case converged
        /// Apply this camera to the map, then report the read-back
        /// region through `didApply`.
        case apply(JourneyCamera)
    }

    /// One follow step toward `target`, comparing the map's live region
    /// against the baseline. `factor` is the easing factor for this
    /// step (0.3 at the standard 30 Hz tick).
    mutating func step(target: JourneyCamera?, live: JourneyCamera, factor: Double) -> Step {
        guard let target else {
            camera = nil
            baseline = nil
            applied = nil
            disabled = false
            return .reset
        }
        if disabled { return .disabled }
        if let baseline {
            let centerMoved = abs(live.center.latitude - baseline.center.latitude) > 0.2
                || Self.longitudeDistance(live.center.longitude, baseline.center.longitude) > 0.2
            let spanMoved = abs(live.latitudeDelta - baseline.latitudeDelta) > baseline.latitudeDelta * 0.05 + 0.01
                || abs(live.longitudeDelta - baseline.longitudeDelta) > baseline.longitudeDelta * 0.05 + 0.01
            if centerMoved || spanMoved {
                disabled = true
                return .tookOver
            }
        }
        let next = camera.map { $0.eased(toward: target, factor: factor) } ?? target
        camera = next
        if let applied,
           abs(next.center.latitude - applied.center.latitude) < 0.02,
           Self.longitudeDistance(next.center.longitude, applied.center.longitude) < 0.02,
           abs(next.latitudeDelta - applied.latitudeDelta) < applied.latitudeDelta * 0.005,
           abs(next.longitudeDelta - applied.longitudeDelta) < applied.longitudeDelta * 0.005 {
            return .converged
        }
        applied = next
        return .apply(next)
    }

    /// Record the region read back from the map after an apply.
    mutating func didApply(readBack: JourneyCamera) {
        baseline = readBack
    }

    /// Re-engage following on `target` (the recenter button, Play, a
    /// scrub release, a rewind). A short hop glides: the easing state is
    /// seeded from the live region and the baseline is cleared, so the
    /// next step cannot mistake the glide's own first frame for a user
    /// takeover. A long jump (or an unanimated recenter) snaps: the
    /// caller applies the target and reports the read-back, and the
    /// state is already consistent with it.
    mutating func recenter(live: JourneyCamera, target: JourneyCamera, animated: Bool) -> Step {
        disabled = false
        if !animated || live.angularDistance(to: target) > 60 {
            camera = target
            applied = target
            baseline = nil
            return .apply(target)
        }
        camera = live
        applied = nil
        baseline = nil
        return .apply(live)
    }

    static func longitudeDistance(_ a: Double, _ b: Double) -> Double {
        let d = abs(a - b)
        return min(d, 360 - d)
    }
}

/// Arrival choreography timing (playback round 3): when a stop lands,
/// its entry flag pops first, then its landmarks stagger in, capitals
/// first. Pure values, so the timing is testable without a map.
enum ArrivalChoreography {
    static let flagDelay: TimeInterval = 0.12
    static func landmarkDelay(index: Int) -> TimeInterval {
        0.24 + 0.08 * Double(min(index, 5))
    }
}

/// The playback view's handle on the map's follow state (playback round
/// 3): whether the camera is following, whether the opening framing has
/// rendered, and the recenter action. Owned by the playback view as a
/// `@StateObject`; the map coordinator drives it.
@MainActor
final class JourneyMapControl: ObservableObject {
    /// True while the follow camera is engaged. Published only on
    /// transitions (the setter hops to the main queue, so a change
    /// detected inside a map update never publishes mid-render).
    @Published fileprivate(set) var isFollowing = true
    /// True once the map reports its first fully rendered frame with
    /// the opening framing applied: the pre-roll's readiness signal and
    /// the gate for the playback map's opacity.
    @Published var hasRenderedInitialFraming = false
    /// The coordinator currently rendering the journey (weak: the view
    /// owns the map, the map owns the coordinator).
    weak var coordinator: CountryMapView.Coordinator?

    fileprivate func setFollowing(_ following: Bool) {
        guard following != isFollowing else { return }
        DispatchQueue.main.async { [weak self] in
            self?.isFollowing = following
        }
    }

    /// Return the camera to the current playback framing and resume
    /// following.
    func recenter(animated: Bool = true) {
        coordinator?.recenterJourney(animated: animated)
    }
}

struct CountryMapView: UIViewRepresentable {
    let visitedCountryCodes: Set<String>
    let bucketListCountryCodes: Set<String>
    let visitedStateCodes: Set<String>  // Format: "US-CA", "CA-ON", etc.
    let bucketListStateCodes: Set<String>  // Format: "US-CA", "CA-ON", etc.
    var countryCoveragePercentages: [String: Double] = [:]  // Country code -> coverage 0.0-1.0
    @Binding var selectedCountry: String?
    @Binding var centerOnUserLocation: Bool
    var onCountryTapped: ((String) -> Void)?
    var onPhotoPinTapped: (([String]) -> Void)?  // Called with photo asset IDs
    var showUserLocation: Bool = false
    var showPhotoPins: Bool = false
    /// Timeline playback: the settled journey line (revealed stops only). It changes only
    /// when a new stop appears, unlike the tip, which moves every frame.
    var journeyTrail: [GeoPoint] = []
    /// Timeline playback: the moving head of the journey, partway to the next stop.
    var journeyTip: GeoPoint? = nil
    /// Timeline playback: landmarks to stand on the map.
    var landmarks: [Landmark] = []
    /// Timeline playback: landmarks promoted to full glyphs regardless
    /// of the zoom tier gates (the sights near the stop the journey is
    /// visiting; see LandmarkDisplaySelector). Only the playback view
    /// passes any; the main map leaves it empty and behaves as before.
    var promotedLandmarkIDs: Set<String> = []
    /// Timeline playback: entry flags for the timeline entries revealed so far.
    var entryFlags: [EntryFlag] = []
    /// Timeline playback: whether the settled trail keeps full strength or
    /// older legs fade (a user setting; defaults to keep).
    var journeyTrailMode: AppSettings.PlaybackTrailMode = .keep
    var cityPins: [CityMapPin] = []
    /// Called once with the map view when it is created. The playback view
    /// uses it to capture the live map's rendered frames for video export
    /// (fix round 2: export reuses the render the user just watched).
    var onMapViewReady: ((MKMapView) -> Void)? = nil
    /// Playback round 3: the follow/recenter control for the journey
    /// camera. Only the playback view passes one; the main map leaves it
    /// nil and behaves exactly as before.
    var journeyControl: JourneyMapControl? = nil
    /// Playback round 3: the region the map opens on, when the caller
    /// knows it up front (the playback's opening framing). The first
    /// layout applies it instead of the world rect, so the first painted
    /// frame is already at the journey's start, never at 0,0.
    var initialRegion: MKCoordinateRegion? = nil
    /// Playback round 3: the playback clock (model seconds) at the
    /// position currently shown, so the follow camera's easing factor is
    /// keyed to playback time and a stall cannot become a camera leap.
    /// Nil outside playback (the fixed 0.3 factor applies).
    var journeyClock: Double? = nil

    func makeUIView(context: Context) -> MKMapView {
        let mapView = MKMapView()
        mapView.delegate = context.coordinator
        context.coordinator.mapView = mapView
        context.coordinator.journeyControl = journeyControl
        mapView.showsCompass = true
        mapView.showsScale = true
        mapView.mapType = .mutedStandard
        mapView.showsUserLocation = showUserLocation
        onMapViewReady?(mapView)

        // Playback round 3: start the camera at the opening framing when
        // the caller supplied one, so even the frames before the first
        // layout are at the journey's start instead of wherever MapKit
        // defaults (the world, centered on 0,0).
        if let initialRegion {
            mapView.camera = MKMapCamera(
                lookingAtCenter: initialRegion.center,
                fromDistance: max(1_000, initialRegion.span.latitudeDelta * 111_320 * 1.2),
                pitch: 0, heading: 0
            )
        }

        // Allow zooming all the way out to see the full world
        mapView.cameraZoomRange = MKMapView.CameraZoomRange(minCenterCoordinateDistance: 1000, maxCenterCoordinateDistance: 50_000_000)

        // Add tap gesture recognizer for country selection
        let tapGesture = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleMapTap(_:))
        )
        mapView.addGestureRecognizer(tapGesture)

        // Load and add country overlays
        context.coordinator.loadCountryBoundaries(for: mapView)

        return mapView
    }

    func updateUIView(_ mapView: MKMapView, context: Context) {
        // Set initial region on first layout: the caller's opening
        // framing when it supplied one (playback round 3), otherwise the
        // full world, as before.
        if !context.coordinator.hasSetInitialRegion && mapView.bounds.width > 0 {
            context.coordinator.hasSetInitialRegion = true
            if let initialRegion {
                mapView.setRegion(initialRegion, animated: false)
            } else {
                mapView.setVisibleMapRect(MKMapRect.world,
                                          edgePadding: UIEdgeInsets(top: 20, left: 0, bottom: 20, right: 0),
                                          animated: false)
            }
        }

        // Re-render the boundary overlays only when their colors can have changed: playback
        // updates this view every frame.
        let coordinator = context.coordinator
        let colorsChanged = coordinator.visitedCountryCodes != visitedCountryCodes
            || coordinator.bucketListCountryCodes != bucketListCountryCodes
            || coordinator.visitedStateCodes != visitedStateCodes
            || coordinator.bucketListStateCodes != bucketListStateCodes
            || coordinator.countryCoveragePercentages != countryCoveragePercentages
            || coordinator.selectedCountryCode != selectedCountry
            || !coordinator.hasRenderedColors
        // Exactly which overlays those changes can recolor (each overlay's
        // color depends only on its own code). Refreshing just those, instead
        // of every boundary on the map, is what lets the visited fills settle
        // during playback: a stop changes one or two codes, not ~300.
        let firstColorRender = !coordinator.hasRenderedColors
        let changedOverlayCodes = colorsChanged ? OverlayColorChanges.changedCodes(
            oldVisitedCountries: coordinator.visitedCountryCodes, newVisitedCountries: visitedCountryCodes,
            oldBucketCountries: coordinator.bucketListCountryCodes, newBucketCountries: bucketListCountryCodes,
            oldVisitedStates: coordinator.visitedStateCodes, newVisitedStates: visitedStateCodes,
            oldBucketStates: coordinator.bucketListStateCodes, newBucketStates: bucketListStateCodes,
            oldCoverage: coordinator.countryCoveragePercentages, newCoverage: countryCoveragePercentages,
            oldSelected: coordinator.selectedCountryCode, newSelected: selectedCountry
        ) : []

        // Update visited countries and states when they change
        context.coordinator.visitedCountryCodes = visitedCountryCodes
        context.coordinator.bucketListCountryCodes = bucketListCountryCodes
        context.coordinator.visitedStateCodes = visitedStateCodes
        context.coordinator.bucketListStateCodes = bucketListStateCodes
        context.coordinator.countryCoveragePercentages = countryCoveragePercentages
        context.coordinator.onCountryTapped = onCountryTapped
        context.coordinator.onPhotoPinTapped = onPhotoPinTapped
        mapView.showsUserLocation = showUserLocation

        // Center on user location if requested
        if centerOnUserLocation {
            DispatchQueue.main.async {
                self.centerOnUserLocation = false
                if let userLocation = mapView.userLocation.location {
                    let region = MKCoordinateRegion(
                        center: userLocation.coordinate,
                        span: MKCoordinateSpan(latitudeDelta: 5, longitudeDelta: 5)
                    )
                    mapView.setRegion(region, animated: true)
                }
            }
        }

        context.coordinator.selectedCountryCode = selectedCountry
        if colorsChanged {
            context.coordinator.hasRenderedColors = true
            context.coordinator.updateOverlayColors(
                forCodes: firstColorRender ? nil : changedOverlayCodes, in: mapView)
        }

        context.coordinator.journeyTrailMode = journeyTrailMode
        context.coordinator.journeyControl = journeyControl
        context.coordinator.journeyClock = journeyClock
        context.coordinator.updateJourney(trail: journeyTrail, tip: journeyTip, in: mapView)
        context.coordinator.updateLandmarks(landmarks, in: mapView)
        context.coordinator.updateEntryFlags(entryFlags, in: mapView)

        // Update photo pins
        context.coordinator.updatePhotoPins(in: mapView, show: showPhotoPins)
        context.coordinator.updateCityLayer(in: mapView, pins: Set(cityPins))
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    static func dismantleUIView(_ mapView: MKMapView, coordinator: Coordinator) {
        coordinator.stopRecenterDriver()
    }

    class Coordinator: NSObject, MKMapViewDelegate {
        var parent: CountryMapView
        var countryBoundaries: [String: GeoJSONParser.CountryBoundary] = [:]
        var stateBoundaries: [String: GeoJSONParser.StateBoundary] = [:]  // Key: "US-CA", "CA-ON"
        var visitedCountryCodes: Set<String>
        var bucketListCountryCodes: Set<String>
        var visitedStateCodes: Set<String>
        var bucketListStateCodes: Set<String>
        var countryCoveragePercentages: [String: Double] = [:]
        var selectedCountryCode: String?
        var onCountryTapped: ((String) -> Void)?
        var onPhotoPinTapped: (([String]) -> Void)?
        weak var mapView: MKMapView?
        var photoPinsShown: Bool = false
        var shownCityPins: Set<CityMapPin> = []
        var hasSetInitialRegion: Bool = false
        var hasRenderedColors = false
        /// The user's trail persistence choice, mirrored from the view.
        var journeyTrailMode: AppSettings.PlaybackTrailMode = .keep
        private var journeyTrailOverlay: JourneyTrailOverlay?
        private var journeyLegOverlay: JourneyLegOverlay?
        private var journeyHead: JourneyHeadAnnotation?
        private var shownJourneyTrail: [GeoPoint] = []
        /// The follow camera's state machine (playback round 3; see
        /// `JourneyFollowState` for the rules and thresholds).
        private var followState = JourneyFollowState()
        /// The playback view's follow/recenter control, when this map is
        /// a playback map. Wiring it also registers this coordinator as
        /// the control's recenter target.
        var journeyControl: JourneyMapControl? {
            didSet { journeyControl?.coordinator = self }
        }
        /// The playback clock at the previous camera update, for the
        /// playback-time-keyed easing factor.
        var journeyClock: Double?
        private var lastJourneyClock: Double?
        /// The current journey path's planner target, kept so a recenter
        /// (and its paused-case driver) can step toward it without a
        /// fresh model pass.
        private var lastJourneyTarget: JourneyCamera?
        /// Drives recenter steps while playback is paused (no per-frame
        /// updates arrive to step the follow state then).
        private var recenterLink: CADisplayLink?
        private var recenterDeadline: CFTimeInterval = 0
        private var lastFollowStepAt: CFTimeInterval = 0
        private var landmarkAnnotations: [String: LandmarkAnnotation] = [:]
        private var entryFlagAnnotations: [Int: EntryFlagAnnotation] = [:]
        /// The last landmark selection and the inputs it was computed from;
        /// see `LandmarkSelectionQuantizer` for when it is recomputed.
        private var landmarkSelectionCache: (inputIDs: [String], promotedIDs: Set<String>, center: GeoPoint,
                                             latitudeDelta: Double, longitudeDelta: Double,
                                             selection: LandmarkDisplaySelector.Selection)?

        init(_ parent: CountryMapView) {
            self.parent = parent
            self.visitedCountryCodes = parent.visitedCountryCodes
            self.bucketListCountryCodes = parent.bucketListCountryCodes
            self.visitedStateCodes = parent.visitedStateCodes
            self.bucketListStateCodes = parent.bucketListStateCodes
            self.selectedCountryCode = parent.selectedCountry
            self.onCountryTapped = parent.onCountryTapped
            super.init()
        }

        // MARK: - City Layer

        func updateCityLayer(in mapView: MKMapView, pins: Set<CityMapPin>) {
            guard pins != shownCityPins else { return }
            shownCityPins = pins
            mapView.removeAnnotations(mapView.annotations.filter { $0 is CityPinAnnotation })
            mapView.removeOverlays(mapView.overlays.filter { $0 is CityCircleOverlay })
            let sorted = pins.sorted { $0.city.id < $1.city.id }
            let circles = sorted.flatMap { pin in
                pin.city.matchAreas.map { area in
                    let circle = CityCircleOverlay(
                        center: CLLocationCoordinate2D(latitude: area.latitude, longitude: area.longitude),
                        radius: area.radiusMeters
                    )
                    circle.isTransit = pin.isTransit
                    return circle
                }
            }
            mapView.addOverlays(circles, level: .aboveLabels)
            mapView.addAnnotations(sorted.map(CityPinAnnotation.init))
        }

        // MARK: - Photo Pins

        func updatePhotoPins(in mapView: MKMapView, show: Bool) {
            // Remove existing photo pins if hiding
            if !show && photoPinsShown {
                let photoPinAnnotations = mapView.annotations.compactMap { $0 as? PhotoPinAnnotation }
                mapView.removeAnnotations(photoPinAnnotations)
                photoPinsShown = false
                return
            }

            // Add photo pins if showing and not already shown
            if show && !photoPinsShown {
                let photoLocations = PhotoLocationStore.shared.load()
                // Debug: Check if photoAssetIDs are populated
                let locationsWithIDs = photoLocations.filter { !$0.photoAssetIDs.isEmpty }
                Log.map.debug("Loading \(photoLocations.count) photo locations, \(locationsWithIDs.count) have asset IDs")
                let annotations = photoLocations.map { PhotoPinAnnotation(photoLocation: $0) }
                mapView.addAnnotations(annotations)
                photoPinsShown = true
            }
        }

        // MARK: - Tap Gesture Handling

        @objc func handleMapTap(_ gesture: UITapGestureRecognizer) {
            guard let mapView = gesture.view as? MKMapView else { return }
            self.mapView = mapView

            let tapPoint = gesture.location(in: mapView)

            // Check if tap was on an annotation (photo pin or cluster)
            // If so, let the annotation selection handle it
            for annotation in mapView.annotations {
                if annotation is MKUserLocation { continue }
                if let view = mapView.view(for: annotation) {
                    let annotationPoint = mapView.convert(annotation.coordinate, toPointTo: mapView)
                    let hitRect = view.frame.insetBy(dx: -20, dy: -20)  // Generous hit area
                    if hitRect.contains(tapPoint) {
                        // Tap was on an annotation, don't handle as country tap
                        return
                    }
                }
            }

            // Playback round 3: in playback, a map tap does nothing at
            // all. The country tap's zoom below used to read as a user
            // takeover and kill camera following mid-playback (and a tap
            // that hit no country silently deselected); the playback map
            // is not an explorer.
            if journeyControl != nil { return }

            let tapCoordinate = mapView.convert(tapPoint, toCoordinateFrom: mapView)
            let mapPoint = MKMapPoint(tapCoordinate)

            // Find which country was tapped
            for (countryCode, boundary) in countryBoundaries {
                if isPoint(mapPoint, inside: boundary.overlay) {
                    // Normalize code for app use (e.g., CN-TW -> TW)
                    let normalizedCode = normalizedCountryCode(countryCode)
                    // Update selection
                    DispatchQueue.main.async {
                        self.selectedCountryCode = countryCode
                        self.parent.selectedCountry = normalizedCode
                        self.updateOverlayColors(in: mapView)

                        // Zoom to the country
                        self.zoomToCountry(boundary, in: mapView)

                        // Notify callback with normalized code
                        self.onCountryTapped?(normalizedCode)
                    }
                    return
                }
            }

            // Tapped outside any country - deselect
            DispatchQueue.main.async {
                self.selectedCountryCode = nil
                self.parent.selectedCountry = nil
                self.updateOverlayColors(in: mapView)
            }
        }

        /// Check if a point is inside a multi-polygon
        private func isPoint(_ point: MKMapPoint, inside multiPolygon: MKMultiPolygon) -> Bool {
            for polygon in multiPolygon.polygons {
                if isPoint(point, insidePolygon: polygon) {
                    return true
                }
            }
            return false
        }

        /// Check if a point is inside a polygon using ray casting algorithm
        private func isPoint(_ point: MKMapPoint, insidePolygon polygon: MKPolygon) -> Bool {
            let renderer = MKPolygonRenderer(polygon: polygon)
            let mapPoint = renderer.point(for: point)
            return renderer.path?.contains(mapPoint) ?? false
        }

        /// Zoom the map to show a country with animation
        private func zoomToCountry(_ boundary: GeoJSONParser.CountryBoundary, in mapView: MKMapView) {
            let boundingRect = boundary.overlay.boundingMapRect
            let edgePadding = UIEdgeInsets(top: 50, left: 50, bottom: 100, right: 50)
            mapView.setVisibleMapRect(boundingRect, edgePadding: edgePadding, animated: true)
        }

        func loadCountryBoundaries(for mapView: MKMapView) {
            // Load boundaries on background thread
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let countryBoundaries = GeoJSONParser.parseCountries()
                let usStates = GeoJSONParser.parseUSStates()
                let caProvinces = GeoJSONParser.parseCanadianProvinces()
                let countryCount = countryBoundaries.count
                let stateCount = usStates.count
                let provinceCount = caProvinces.count
                Log.map.debug("Parsed \(countryCount) countries, \(stateCount) US states, \(provinceCount) CA provinces")

                DispatchQueue.main.async {
                    guard let self = self else { return }

                    // Add country boundaries
                    for boundary in countryBoundaries {
                        self.countryBoundaries[boundary.id] = boundary

                        let overlay = boundary.overlay
                        overlay.title = boundary.id
                        overlay.subtitle = boundary.name
                        mapView.addOverlay(overlay, level: .aboveRoads)
                    }

                    // Add US state boundaries (rendered above countries)
                    for state in usStates {
                        let key = "US-\(state.id)"
                        self.stateBoundaries[key] = state

                        let overlay = state.overlay
                        overlay.title = key  // "US-CA", "US-TX", etc.
                        overlay.subtitle = state.name
                        mapView.addOverlay(overlay, level: .aboveRoads)
                    }

                    // Add Canadian province boundaries
                    for province in caProvinces {
                        let key = "CA-\(province.id)"
                        self.stateBoundaries[key] = province

                        let overlay = province.overlay
                        overlay.title = key  // "CA-ON", "CA-BC", etc.
                        overlay.subtitle = province.name
                        mapView.addOverlay(overlay, level: .aboveRoads)
                    }

                    Log.map.debug("Added \(mapView.overlays.count) total overlays to map")
                }
            }
        }

        func updateOverlayColors(in mapView: MKMapView) {
            updateOverlayColors(forCodes: nil, in: mapView)
        }

        /// Force renderer refresh by removing and re-adding overlays (MapKit
        /// vends a fresh renderer, with fresh colors, for a re-added overlay).
        /// `codes` nil refreshes every boundary overlay (the first render, a
        /// map tap); a set refreshes only the overlays whose own code is in it.
        /// Playback passes the changed codes: it settles a stop every fraction
        /// of a second, and re-adding all ~300 boundary overlays at every stop
        /// kept their rasterization permanently restarted, so the green visited
        /// fills never settled and appeared lost on long journeys (round 4).
        func updateOverlayColors(forCodes codes: Set<String>?, in mapView: MKMapView) {
            for overlay in mapView.overlays {
                guard let multiPolygon = overlay as? MKMultiPolygon else { continue }
                if let codes {
                    let title = multiPolygon.title ?? ""
                    guard codes.contains(title) || codes.contains(normalizedCountryCode(title)) else { continue }
                }
                mapView.removeOverlay(multiPolygon)
                mapView.addOverlay(multiPolygon, level: .aboveRoads)
            }
        }

        // MARK: - Timeline playback

        /// Draws the journey as two overlays. The settled trail is replaced only when a new
        /// stop appears; the head's current leg is a two-point overlay of its own. Rebuilding
        /// one world-spanning overlay every frame (the old design) never let MapKit finish
        /// rasterizing it at the current zoom, so the line trailed behind playback and was
        /// shown from coarser tiles, tens of kilometres wide.
        /// MapKit builds an overlay's tile coverage from the bounding rect
        /// it reports when the overlay is ADDED and does not extend that
        /// coverage when the points grow in place: a leg settling outside
        /// the registered extent is never rasterized, at any zoom, and
        /// `setNeedsDisplay` out there changes nothing (round 5: the
        /// trail's legs beyond its first leg's extent never drew, so the
        /// line looked disconnected). When the points escape the
        /// registered extent, pin a new padded extent and re-register the
        /// overlay so MapKit rebuilds its coverage. Returns true when it
        /// re-registered (the caller then skips its dirty-rect pass: the
        /// old renderer is gone and the fresh one redraws the whole path
        /// as its tiles load).
        private func reregisterIfExtentEscaped(_ overlay: JourneyLegOverlay, in mapView: MKMapView) -> Bool {
            let extent = overlay.pointsExtent
            guard !extent.isNull else { return false }
            if let registered = overlay.registeredExtent, registered.contains(extent) {
                return false
            }
            let newRegistered = Self.registeredExtent(for: extent)
            overlay.registeredExtent = newRegistered
            mapView.removeOverlay(overlay)
            mapView.addOverlay(overlay, level: .aboveLabels)
            return true
        }

        /// The extent to register for an overlay: its points' extent grown
        /// by half again on each axis (with a floor, so a short leg still
        /// registers the tiles its stroke spills into), clipped to the
        /// world. The margin keeps re-registration rare: a journey escapes
        /// only on the legs that push its frontier, a handful of times.
        private static func registeredExtent(for extent: MKMapRect) -> MKMapRect {
            let growX = max(extent.size.width / 2, 250_000)
            let growY = max(extent.size.height / 2, 250_000)
            let padded = extent.insetBy(dx: -growX, dy: -growY)
            let clipped = padded.intersection(MKMapRect.world)
            return clipped.isNull ? padded : clipped
        }

        func updateJourney(trail: [GeoPoint], tip: GeoPoint?, in mapView: MKMapView) {
            if trail != shownJourneyTrail {
                shownJourneyTrail = trail
                // The settled trail: ONE persistent overlay of pre-interpolated
                // arc points, mutated in place when a stop settles (the same
                // pattern as the leg). The geodesic polyline it replaces was
                // torn down and rebuilt whole at every new stop, and its
                // tile-rasterized gradient stroke is what stayed thick and
                // lagged when the camera pulled far out.
                let coordinates = JourneyTrailGeometry.points(for: trail)
                    .map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
                if coordinates.count >= 2 {
                    if let journeyTrailOverlay {
                        // The trail only grows: invalidate just the grown tail
                        // (see updateGrowing), not the whole journey extent.
                        let dirty = journeyTrailOverlay.updateGrowing(points: coordinates)
                        if reregisterIfExtentEscaped(journeyTrailOverlay, in: mapView) {
                            // Re-registered under a wider extent: the fresh
                            // renderer redraws the whole path as its tiles
                            // load, so no dirty-rect pass is needed here.
                        } else if let renderer = mapView.renderer(for: journeyTrailOverlay) as? JourneyTrailRenderer {
                            if renderer.trailMode != journeyTrailMode {
                                renderer.trailMode = journeyTrailMode
                                renderer.setNeedsDisplay(journeyTrailOverlay.boundingMapRect)
                            } else {
                                renderer.setNeedsDisplay(dirty)
                            }
                        }
                    } else {
                        let overlay = JourneyTrailOverlay()
                        _ = overlay.update(points: coordinates)
                        overlay.registeredExtent = Self.registeredExtent(for: overlay.pointsExtent)
                        journeyTrailOverlay = overlay
                        mapView.addOverlay(overlay, level: .aboveLabels)
                    }
                } else if let journeyTrailOverlay {
                    mapView.removeOverlay(journeyTrailOverlay)
                    self.journeyTrailOverlay = nil
                }
            }

            // The current leg: ONE persistent overlay, mutated in place every
            // frame (see JourneyLegOverlay). It is added when a leg starts and
            // removed only when the head settles (the segment is then part of the
            // trail), never torn down and rebuilt per frame.
            let legPoints = JourneyLegGeometry.points(trail: trail, tip: tip,
                                                      latitudeDelta: mapView.region.span.latitudeDelta)
            if legPoints.count >= 2 {
                let coordinates = legPoints.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
                if let journeyLegOverlay {
                    let dirty = journeyLegOverlay.update(points: coordinates)
                    // The leg gets the trail's extent treatment (round 5,
                    // applied to the leg Dec 1 2026): MapKit builds tile
                    // coverage from the rect reported when the overlay was
                    // added, and the leg is added with its first frame's
                    // points, a tiny extent around the departure point. The
                    // head then travels far past that coverage, where the
                    // line is never rasterized: it trailed the head and
                    // only caught up when the leg settled into the trail.
                    // Re-registering on escape keeps the drawn line at the
                    // head; after a re-register the fresh renderer redraws
                    // the whole leg as its tiles load, so the dirty-rect
                    // pass is skipped.
                    if !reregisterIfExtentEscaped(journeyLegOverlay, in: mapView) {
                        mapView.renderer(for: journeyLegOverlay)?.setNeedsDisplay(dirty)
                    }
                } else {
                    let overlay = JourneyLegOverlay()
                    _ = overlay.update(points: coordinates)
                    overlay.registeredExtent = Self.registeredExtent(for: overlay.pointsExtent)
                    journeyLegOverlay = overlay
                    mapView.addOverlay(overlay, level: .aboveLabels)
                }
            } else if let journeyLegOverlay {
                mapView.removeOverlay(journeyLegOverlay)
                self.journeyLegOverlay = nil
            }

            if let head = tip ?? trail.last {
                let coordinate = CLLocationCoordinate2D(latitude: head.latitude, longitude: head.longitude)
                if let journeyHead {
                    journeyHead.coordinate = coordinate
                } else {
                    let annotation = JourneyHeadAnnotation(coordinate)
                    mapView.addAnnotation(annotation)
                    journeyHead = annotation
                }
            } else if let journeyHead {
                mapView.removeAnnotation(journeyHead)
                self.journeyHead = nil
            }

            var path = trail
            if let tip, tip != trail.last { path.append(tip) }
            updateJourneyCamera(path, in: mapView)
        }

        /// Follows the journey with the camera, eased toward the planner's framing for the
        /// path so far. If the visible region stops matching what the camera last applied,
        /// the user has taken the map over (pan, zoom, a tap that zooms), and following
        /// stops until the journey restarts or the user recenters. The rules
        /// live in `JourneyFollowState`; this is only the MapKit plumbing.
        private func updateJourneyCamera(_ path: [GeoPoint], in mapView: MKMapView) {
            let target = JourneyCameraPlanner.camera(for: path)
            lastJourneyTarget = target
            let live = JourneyCamera(region: mapView.region)
            switch followState.step(target: target, live: live, factor: journeyEasingFactor()) {
            case .reset:
                journeyControl?.setFollowing(true)
            case .disabled:
                break
            case .tookOver:
                journeyControl?.setFollowing(false)
            case .converged:
                break
            case .apply(let camera):
                mapView.setRegion(camera.coordinateRegion, animated: false)
                followState.didApply(readBack: JourneyCamera(region: mapView.region))
                lastFollowStepAt = CACurrentMediaTime()
            }
        }

        /// The easing factor for this step, keyed to the playback clock
        /// (playback round 3): exactly the historical 0.3 for a 30 Hz
        /// step at 1x, proportionally stronger for a longer step, so a
        /// stall or a speed change cannot turn into a camera leap. The
        /// fixed 0.3 applies when no clock is supplied (the export map).
        private func journeyEasingFactor() -> Double {
            guard let clock = journeyClock, let last = lastJourneyClock else {
                lastJourneyClock = journeyClock
                return 0.3
            }
            lastJourneyClock = clock
            let steps = abs(clock - last) / (1.0 / 30.0)
            return min(1, max(0, 1 - pow(0.7, steps)))
        }

        /// Recenter the journey camera on the current playback framing
        /// and resume following (the playback view's recenter button,
        /// Play, scrub release and rewind all funnel here). Snaps when
        /// unanimated or far; otherwise glides, driven by the playback's
        /// own per-frame updates while playing and by a short display
        /// link while paused.
        /// The framing a recenter heads for: the follow's current target,
        /// or, right after a rewind (when the path is empty and the
        /// follow state has reset), the map's opening framing.
        private var recenterTarget: JourneyCamera? {
            lastJourneyTarget ?? parent.initialRegion.map(JourneyCamera.init(region:))
        }

        func recenterJourney(animated: Bool) {
            guard let mapView, let target = recenterTarget else { return }
            let live = JourneyCamera(region: mapView.region)
            switch followState.recenter(live: live, target: target, animated: animated) {
            case .apply(let camera):
                mapView.setRegion(camera.coordinateRegion, animated: false)
                followState.didApply(readBack: JourneyCamera(region: mapView.region))
                lastFollowStepAt = CACurrentMediaTime()
            default:
                break
            }
            journeyControl?.setFollowing(true)
            if animated {
                startRecenterDriver()
            }
        }

        private func startRecenterDriver() {
            stopRecenterDriver()
            recenterDeadline = CACurrentMediaTime() + 1.0
            let link = CADisplayLink(target: self, selector: #selector(recenterDriverTick))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
            link.add(to: .main, forMode: .common)
            recenterLink = link
        }

        func stopRecenterDriver() {
            recenterLink?.invalidate()
            recenterLink = nil
        }

        @objc private func recenterDriverTick() {
            guard let mapView, let target = recenterTarget else {
                stopRecenterDriver()
                return
            }
            // Playback's own updates are stepping the follow state:
            // stand down and let them drive.
            if CACurrentMediaTime() - lastFollowStepAt < 0.025 {
                stopRecenterDriver()
                return
            }
            let live = JourneyCamera(region: mapView.region)
            switch followState.step(target: target, live: live, factor: 0.3) {
            case .apply(let camera):
                mapView.setRegion(camera.coordinateRegion, animated: false)
                followState.didApply(readBack: JourneyCamera(region: mapView.region))
                lastFollowStepAt = CACurrentMediaTime()
            case .converged, .tookOver, .disabled, .reset:
                stopRecenterDriver()
            }
            if CACurrentMediaTime() > recenterDeadline {
                stopRecenterDriver()
            }
        }

        /// The opening framing has rendered: release the pre-roll (and
        /// let the playback map fade in) exactly when MapKit says the
        /// frame is complete, not on a timer.
        func mapViewDidFinishRenderingMap(_ mapView: MKMapView, fullyRendered: Bool) {
            if fullyRendered {
                journeyControl?.hasRenderedInitialFraming = true
            }
        }

        func updateLandmarks(_ landmarks: [Landmark], in mapView: MKMapView) {
            // Display gate: which of the earned landmarks stand as pictorial
            // glyphs at the current framing (tier by zoom, spacing, cap) and
            // which stand as dots, so the map never piles up and no earned
            // landmark ever vanishes. The selection is cached and only
            // recomputed when the revealed set changes or the framing moves
            // materially (see LandmarkSelectionQuantizer): re-running it
            // against the live region on every playback frame churned the
            // annotations and was a standing per-frame cost over the whole
            // revealed set.
            let region = mapView.region
            let center = GeoPoint(latitude: region.center.latitude, longitude: region.center.longitude)
            let inputIDs = landmarks.map(\.id)
            let promotedIDs = parent.promotedLandmarkIDs
            let selection: LandmarkDisplaySelector.Selection
            if let cache = landmarkSelectionCache, cache.inputIDs == inputIDs,
               cache.promotedIDs == promotedIDs,
               !LandmarkSelectionQuantizer.shouldRecompute(
                    cachedCenter: cache.center, cachedLatitudeDelta: cache.latitudeDelta,
                    cachedLongitudeDelta: cache.longitudeDelta, center: center,
                    latitudeDelta: region.span.latitudeDelta, longitudeDelta: region.span.longitudeDelta) {
                selection = cache.selection
            } else {
                let tx = PerfTrace.start(name: "footprint.map.landmarkSelection", operation: "map.selection")
                selection = LandmarkDisplaySelector.selection(
                    landmarks,
                    center: center,
                    latitudeDelta: region.span.latitudeDelta,
                    longitudeDelta: region.span.longitudeDelta,
                    promoted: promotedIDs
                )
                landmarkSelectionCache = (inputIDs, promotedIDs, center, region.span.latitudeDelta,
                                          region.span.longitudeDelta, selection)
                tx?.set("candidates", landmarks.count)
                tx?.set("shown", selection.glyphs.count)
                tx?.set("dots", selection.dots.count)
                tx?.set("span", region.span.latitudeDelta)
                tx?.finish()
            }
            // The wanted display form per landmark id: glyph or dot.
            var wanted: [String: Bool] = [:]
            for landmark in selection.glyphs { wanted[landmark.id] = false }
            for landmark in selection.dots { wanted[landmark.id] = true }
            let stale = landmarkAnnotations.filter { wanted[$0.key] == nil }
            if !stale.isEmpty {
                mapView.removeAnnotations(Array(stale.values))
                stale.keys.forEach { landmarkAnnotations[$0] = nil }
            }
            // A landmark whose form flipped with the zoom (glyph to dot or
            // back) swaps its image in place instead of being torn down and
            // re-added: the pin never leaves the map. The same in-place
            // refresh carries a glyph-size change when the framing crosses
            // a size band (see `glyphSize`).
            let glyphSize = LandmarkDisplaySelector.glyphSize(latitudeDelta: region.span.latitudeDelta)
            for (id, isDot) in wanted {
                guard let annotation = landmarkAnnotations[id] else { continue }
                var flipped = false
                if annotation.isDot != isDot {
                    annotation.isDot = isDot
                    flipped = true
                }
                if annotation.glyphSize != glyphSize {
                    annotation.glyphSize = glyphSize
                    flipped = true
                }
                if flipped {
                    (mapView.view(for: annotation) as? LandmarkAnnotationView)?.applyDisplayMode()
                }
            }
            let byID = Dictionary(uniqueKeysWithValues: landmarks.map { ($0.id, $0) })
            let added = wanted.compactMap { (id, isDot) -> LandmarkAnnotation? in
                guard landmarkAnnotations[id] == nil, let landmark = byID[id] else { return nil }
                let annotation = LandmarkAnnotation(landmark)
                annotation.isDot = isDot
                annotation.glyphSize = glyphSize
                return annotation
            }
            guard !added.isEmpty else { return }
            // Arrival choreography (playback round 3): glyphs stagger in
            // after the stop's flag, country-tier landmarks first, then
            // catalog order; dots never pop (see LandmarkAnnotationView).
            let inputOrder = Dictionary(uniqueKeysWithValues: landmarks.enumerated().map { ($0.element.id, $0.offset) })
            let glyphs = added.filter { !$0.isDot }.sorted { a, b in
                if a.landmark.isCapitalCity != b.landmark.isCapitalCity { return a.landmark.isCapitalCity }
                if a.landmark.tier != b.landmark.tier { return a.landmark.tier < b.landmark.tier }
                return (inputOrder[a.landmark.id] ?? 0) < (inputOrder[b.landmark.id] ?? 0)
            }
            for (index, annotation) in glyphs.enumerated() {
                annotation.popInDelay = ArrivalChoreography.landmarkDelay(index: index)
            }
            added.forEach { landmarkAnnotations[$0.landmark.id] = $0 }
            mapView.addAnnotations(added)
        }

        func updateEntryFlags(_ flags: [EntryFlag], in mapView: MKMapView) {
            // Flags never leave the map and never shrink (owner, Nov 29
            // 2026); the only zoom-driven change is the date label, which
            // drops when zoomed far out and returns when zooming back in.
            let showsLabel = EntryFlagPresentation.showsDateLabel(
                latitudeDelta: mapView.region.span.latitudeDelta)
            let wanted = Set(flags.map(\.stopIndex))
            let stale = entryFlagAnnotations.filter { !wanted.contains($0.key) }
            if !stale.isEmpty {
                mapView.removeAnnotations(Array(stale.values))
                stale.keys.forEach { entryFlagAnnotations[$0] = nil }
            }
            // Flags already on the map update in place: a changed flag
            // value, or the label flipping with the zoom.
            for flag in flags {
                guard let annotation = entryFlagAnnotations[flag.stopIndex] else { continue }
                if annotation.flag != flag { annotation.flag = flag }
                if annotation.showsLabel != showsLabel {
                    annotation.showsLabel = showsLabel
                    (mapView.view(for: annotation) as? EntryFlagAnnotationView)?.applyLabelVisibility()
                }
            }
            let added = flags.filter { entryFlagAnnotations[$0.stopIndex] == nil }.map { flag in
                let annotation = EntryFlagAnnotation(flag)
                annotation.showsLabel = showsLabel
                // The flag lands first in the arrival choreography
                // (playback round 3); its stop's landmarks follow.
                annotation.popInDelay = ArrivalChoreography.flagDelay
                return annotation
            }
            guard !added.isEmpty else { return }
            added.forEach { entryFlagAnnotations[$0.flag.stopIndex] = $0 }
            mapView.addAnnotations(added)
        }

        // MARK: - MKMapViewDelegate

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let circle = overlay as? CityCircleOverlay {
                let renderer = MKCircleRenderer(circle: circle)
                let color: UIColor = circle.isTransit ? .systemOrange : .systemIndigo
                renderer.fillColor = color.withAlphaComponent(0.35)
                renderer.strokeColor = color.withAlphaComponent(0.9)
                renderer.lineWidth = 1.5
                return renderer
            }

            if overlay is JourneyTrailOverlay {
                // The settled trail (checked before its base class): drawn from
                // the overlay's current points at the zoom-mapped width.
                let renderer = JourneyTrailRenderer(overlay: overlay)
                renderer.trailMode = journeyTrailMode
                return renderer
            }

            if overlay is JourneyLegOverlay {
                // The moving leg: drawn from the overlay's current points at the
                // same zoom-mapped width as the trail.
                return JourneyLegRenderer(overlay: overlay)
            }
            if let multiPolygon = overlay as? MKMultiPolygon {
                let renderer = MKMultiPolygonRenderer(multiPolygon: multiPolygon)

                let code = multiPolygon.title ?? ""
                let isState = code.contains("-")  // State codes are "US-CA", "CA-ON", etc.

                if isState {
                    // State/Province rendering
                    let isVisited = visitedStateCodes.contains(code)
                    let isBucketList = bucketListStateCodes.contains(code)

                    if isVisited {
                        // Visited states: green
                        renderer.fillColor = UIColor.systemGreen.withAlphaComponent(0.4)
                        renderer.strokeColor = UIColor.systemGreen.withAlphaComponent(0.8)
                        renderer.lineWidth = 1.0
                    } else if isBucketList {
                        // Bucket list states: orange
                        renderer.fillColor = UIColor.systemOrange.withAlphaComponent(0.4)
                        renderer.strokeColor = UIColor.systemOrange.withAlphaComponent(0.8)
                        renderer.lineWidth = 1.0
                    } else {
                        // Unvisited states: subtle light red
                        renderer.fillColor = UIColor.systemRed.withAlphaComponent(0.15)
                        renderer.strokeColor = UIColor.systemRed.withAlphaComponent(0.4)
                        renderer.lineWidth = 0.5
                    }
                } else if code == "US" || code == "CA" {
                    // Don't fill US/Canada - let state overlays show through to base map
                    // But keep green outline to show country is visited
                    let normalizedCode = normalizedCountryCode(code)
                    let isVisited = visitedCountryCodes.contains(normalizedCode)
                    let isBucketList = bucketListCountryCodes.contains(normalizedCode)
                    renderer.fillColor = .clear
                    if isVisited {
                        renderer.strokeColor = UIColor.systemGreen
                        renderer.lineWidth = 1.5
                    } else if isBucketList {
                        renderer.strokeColor = UIColor.systemOrange
                        renderer.lineWidth = 1.5
                    } else {
                        renderer.strokeColor = UIColor.systemGray.withAlphaComponent(0.3)
                        renderer.lineWidth = 0.5
                    }
                } else {
                    // Country rendering
                    let normalizedCode = normalizedCountryCode(code)
                    let isVisited = visitedCountryCodes.contains(normalizedCode)
                    let isBucketList = bucketListCountryCodes.contains(normalizedCode)
                    let isSelected = code == selectedCountryCode || normalizedCode == selectedCountryCode

                    if isSelected {
                        // Selected country: blue highlight with thick border
                        renderer.fillColor = UIColor.systemBlue.withAlphaComponent(0.3)
                        renderer.strokeColor = UIColor.systemBlue
                        renderer.lineWidth = 3.0
                    } else if isVisited {
                        // Visited countries: green with coverage-based intensity
                        let coverageFraction = countryCoveragePercentages[normalizedCode]
                        // Scale fill from 0.2 (low coverage) to 0.6 (full coverage), default 0.4
                        let fillAlpha: CGFloat = if let cf = coverageFraction {
                            0.2 + CGFloat(cf) * 0.4
                        } else {
                            0.4
                        }
                        renderer.fillColor = UIColor.systemGreen.withAlphaComponent(fillAlpha)
                        renderer.strokeColor = UIColor.systemGreen.withAlphaComponent(0.8)
                        renderer.lineWidth = 1.5
                    } else if isBucketList {
                        // Bucket list countries: orange
                        renderer.fillColor = UIColor.systemOrange.withAlphaComponent(0.4)
                        renderer.strokeColor = UIColor.systemOrange.withAlphaComponent(0.8)
                        renderer.lineWidth = 1.5
                    } else {
                        // Unvisited countries: subtle gray
                        renderer.fillColor = UIColor.systemGray.withAlphaComponent(0.1)
                        renderer.strokeColor = UIColor.systemGray.withAlphaComponent(0.3)
                        renderer.lineWidth = 0.5
                    }
                }

                return renderer
            }

            return MKOverlayRenderer(overlay: overlay)
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            // Don't customize user location annotation
            if annotation is MKUserLocation {
                return nil
            }

            if annotation is LandmarkAnnotation {
                let view = mapView.dequeueReusableAnnotationView(withIdentifier: LandmarkAnnotationView.reuseIdentifier)
                    ?? LandmarkAnnotationView(annotation: annotation, reuseIdentifier: LandmarkAnnotationView.reuseIdentifier)
                view.annotation = annotation
                return view
            }

            if annotation is EntryFlagAnnotation {
                let view = mapView.dequeueReusableAnnotationView(withIdentifier: EntryFlagAnnotationView.reuseIdentifier)
                    ?? EntryFlagAnnotationView(annotation: annotation, reuseIdentifier: EntryFlagAnnotationView.reuseIdentifier)
                view.annotation = annotation
                return view
            }

            if annotation is JourneyHeadAnnotation {
                let identifier = "JourneyHead"
                let view = mapView.dequeueReusableAnnotationView(withIdentifier: identifier)
                    ?? MKAnnotationView(annotation: annotation, reuseIdentifier: identifier)
                view.annotation = annotation
                view.frame = CGRect(x: 0, y: 0, width: 16, height: 16)
                view.backgroundColor = .white
                view.layer.cornerRadius = 8
                view.layer.borderColor = UIColor.systemPink.cgColor
                view.layer.borderWidth = 4
                view.layer.shadowColor = UIColor.systemPink.cgColor
                view.layer.shadowOpacity = 0.8
                view.layer.shadowRadius = 6
                view.layer.shadowOffset = .zero
                view.displayPriority = .required
                return view
            }

            // Handle photo pin annotations with playful bubble style
            if let photoPin = annotation as? PhotoPinAnnotation {
                let identifier = "PhotoPinAnnotation"
                var annotationView = mapView.dequeueReusableAnnotationView(withIdentifier: identifier) as? PhotoBubbleAnnotationView

                if annotationView == nil {
                    annotationView = PhotoBubbleAnnotationView(annotation: photoPin, reuseIdentifier: identifier)
                } else {
                    annotationView?.annotation = photoPin
                }

                // Always set clustering identifier (important for reused views)
                annotationView?.clusteringIdentifier = "PhotoPinCluster"
                annotationView?.configure(photoCount: photoPin.photoCount, isCluster: false)

                return annotationView
            }

            if let cityPin = annotation as? CityPinAnnotation {
                let identifier = "CityPinAnnotation"
                let view = mapView.dequeueReusableAnnotationView(withIdentifier: identifier) as? MKMarkerAnnotationView
                    ?? MKMarkerAnnotationView(annotation: cityPin, reuseIdentifier: identifier)
                view.annotation = cityPin
                view.canShowCallout = true
                view.clusteringIdentifier = "CityPin"
                view.markerTintColor = cityPin.pin.isTransit ? .systemOrange : .systemIndigo
                view.glyphImage = UIImage(systemName: cityPin.pin.city.isCapital ? "star.fill" : "building.2.fill")
                view.displayPriority = cityPin.pin.city.isCapital ? .defaultHigh : .defaultLow
                return view
            }

            if let cluster = annotation as? MKClusterAnnotation,
               cluster.memberAnnotations.allSatisfy({ $0 is CityPinAnnotation }) {
                let identifier = "CityPinClusterAnnotation"
                let view = mapView.dequeueReusableAnnotationView(withIdentifier: identifier) as? MKMarkerAnnotationView
                    ?? MKMarkerAnnotationView(annotation: cluster, reuseIdentifier: identifier)
                view.annotation = cluster
                view.markerTintColor = .systemIndigo
                view.glyphText = "\(cluster.memberAnnotations.count)"
                return view
            }

            // Handle cluster annotations with playful bubble style
            if let cluster = annotation as? MKClusterAnnotation {
                let identifier = "PhotoPinClusterAnnotation"
                var clusterView = mapView.dequeueReusableAnnotationView(withIdentifier: identifier) as? PhotoBubbleAnnotationView

                if clusterView == nil {
                    clusterView = PhotoBubbleAnnotationView(annotation: cluster, reuseIdentifier: identifier)
                } else {
                    clusterView?.annotation = cluster
                }

                // Calculate total photos in cluster (sum of all member pin counts)
                let totalPhotos = cluster.memberAnnotations
                    .compactMap { $0 as? PhotoPinAnnotation }
                    .reduce(0) { $0 + $1.photoCount }

                clusterView?.configure(photoCount: totalPhotos, isCluster: true)

                return clusterView
            }

            return nil
        }

        func mapView(_ mapView: MKMapView, didAdd views: [MKAnnotationView]) {
            for view in views {
                // Arrival choreography (playback round 3): the flag
                // lands first, then the stop's landmarks stagger in;
                // the delays were assigned when the annotations were
                // created (see updateLandmarks / updateEntryFlags).
                if let landmarkView = view as? LandmarkAnnotationView {
                    landmarkView.popIn(delay: (view.annotation as? LandmarkAnnotation)?.popInDelay ?? 0)
                }
                if let flagView = view as? EntryFlagAnnotationView {
                    flagView.popIn(delay: (view.annotation as? EntryFlagAnnotation)?.popInDelay ?? 0)
                }
            }
        }

        func mapView(_ mapView: MKMapView, didSelect annotation: MKAnnotation) {
            // Handle photo pin selection
            if let photoPin = annotation as? PhotoPinAnnotation {
                mapView.deselectAnnotation(annotation, animated: false)
                DispatchQueue.main.async {
                    self.onPhotoPinTapped?(photoPin.photoAssetIDs)
                }
            } else if let cluster = annotation as? MKClusterAnnotation,
                      cluster.memberAnnotations.allSatisfy({ $0 is CityPinAnnotation }) {
                mapView.deselectAnnotation(annotation, animated: false)
                mapView.showAnnotations(cluster.memberAnnotations, animated: true)
            } else if let cluster = annotation as? MKClusterAnnotation {
                // Collect all photo asset IDs from the cluster
                let allAssetIDs = cluster.memberAnnotations
                    .compactMap { $0 as? PhotoPinAnnotation }
                    .flatMap { $0.photoAssetIDs }
                if !allAssetIDs.isEmpty {
                    mapView.deselectAnnotation(annotation, animated: false)
                    DispatchQueue.main.async {
                        self.onPhotoPinTapped?(allAssetIDs)
                    }
                }
            }
        }
    }
}


#Preview {
    CountryMapView(
        visitedCountryCodes: ["US", "CA", "MX", "GB", "FR"],
        bucketListCountryCodes: ["JP", "AU", "NZ"],
        visitedStateCodes: ["US-CA", "US-NY", "US-TX", "CA-ON", "CA-BC"],
        bucketListStateCodes: ["US-HI", "US-AK", "CA-QC"],
        selectedCountry: .constant(nil),
        centerOnUserLocation: .constant(false),
        onCountryTapped: { code in
            Log.map.debug("Tapped country: \(code)")
        },
        onPhotoPinTapped: { assetIDs in
            Log.map.debug("Tapped photo pin with \(assetIDs.count) photos")
        }
    )
}
