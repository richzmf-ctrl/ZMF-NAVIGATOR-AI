import Foundation

/// A WGS-84 coordinate. Independent of CoreLocation so it can be tested anywhere.
public struct GeoPoint: Hashable, Codable, Sendable {
    public var latitude: Double
    public var longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    public var isValid: Bool {
        latitude.isFinite && longitude.isFinite && abs(latitude) <= 90 && abs(longitude) <= 180
    }
}

public enum Geo {
    public static let earthRadiusMeters = 6_371_008.8

    @inlinable static func rad(_ d: Double) -> Double { d * .pi / 180 }
    @inlinable static func deg(_ r: Double) -> Double { r * 180 / .pi }

    /// Great-circle distance in meters (haversine).
    public static func distance(_ a: GeoPoint, _ b: GeoPoint) -> Double {
        let dLat = rad(b.latitude - a.latitude)
        let dLon = rad(b.longitude - a.longitude)
        let h = sin(dLat / 2) * sin(dLat / 2)
            + cos(rad(a.latitude)) * cos(rad(b.latitude)) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * earthRadiusMeters * asin(min(1, sqrt(h)))
    }

    /// Initial bearing from `a` to `b`, degrees clockwise from true north in [0, 360).
    public static func bearing(from a: GeoPoint, to b: GeoPoint) -> Double {
        let lat1 = rad(a.latitude), lat2 = rad(b.latitude)
        let dLon = rad(b.longitude - a.longitude)
        let y = sin(dLon) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon)
        return normalizeDegrees(deg(atan2(y, x)))
    }

    public static func normalizeDegrees(_ d: Double) -> Double {
        let r = d.truncatingRemainder(dividingBy: 360)
        return r < 0 ? r + 360 : r
    }

    /// Smallest absolute difference between two headings, in [0, 180].
    public static func headingDifference(_ a: Double, _ b: Double) -> Double {
        let d = abs(normalizeDegrees(a) - normalizeDegrees(b))
        return d > 180 ? 360 - d : d
    }

    /// Projects `p` onto the segment a→b using a local equirectangular approximation,
    /// which is accurate to well under a meter for road-segment lengths.
    public static func projectOntoSegment(_ p: GeoPoint, _ a: GeoPoint, _ b: GeoPoint)
        -> (point: GeoPoint, t: Double, distance: Double)
    {
        let refLat = rad((a.latitude + b.latitude) / 2)
        let kx = cos(refLat) * earthRadiusMeters * .pi / 180
        let ky = earthRadiusMeters * .pi / 180
        let ax = 0.0, ay = 0.0
        let bx = (b.longitude - a.longitude) * kx, by = (b.latitude - a.latitude) * ky
        let px = (p.longitude - a.longitude) * kx, py = (p.latitude - a.latitude) * ky
        let dx = bx - ax, dy = by - ay
        let len2 = dx * dx + dy * dy
        var t = len2 > 0 ? ((px - ax) * dx + (py - ay) * dy) / len2 : 0
        t = max(0, min(1, t))
        let cx = ax + t * dx, cy = ay + t * dy
        let dist = ((px - cx) * (px - cx) + (py - cy) * (py - cy)).squareRoot()
        let point = GeoPoint(latitude: a.latitude + cy / ky, longitude: a.longitude + cx / kx)
        return (point, t, dist)
    }
}

/// Result of matching a position to a polyline.
public struct PolylineProjection: Equatable, Sendable {
    public var segmentIndex: Int
    public var coordinate: GeoPoint
    public var distanceAlong: Double
    public var crossTrackDistance: Double
    public var segmentBearing: Double
}

/// A route geometry with precomputed cumulative distances.
public struct Polyline: Sendable, Equatable {
    public let points: [GeoPoint]
    public let cumulative: [Double]

    public init(_ points: [GeoPoint]) {
        self.points = points
        var cum: [Double] = [0]
        cum.reserveCapacity(points.count)
        for i in 1..<max(points.count, 1) {
            cum.append(cum[i - 1] + Geo.distance(points[i - 1], points[i]))
        }
        self.cumulative = points.isEmpty ? [] : cum
    }

    public var length: Double { cumulative.last ?? 0 }

    /// Projects a point onto the polyline, optionally restricted to a window of
    /// distance-along values. The score combines lateral distance and heading
    /// agreement, which keeps matching on the correct carriageway at overlaps.
    public func project(
        _ p: GeoPoint,
        course: Double? = nil,
        window: ClosedRange<Double>? = nil,
        headingWeightMetersPerDegree: Double = 0.4
    ) -> PolylineProjection? {
        guard points.count >= 2 else { return nil }
        var best: PolylineProjection?
        var bestScore = Double.infinity
        for i in 0..<(points.count - 1) {
            if let w = window, cumulative[i + 1] < w.lowerBound || cumulative[i] > w.upperBound { continue }
            let a = points[i], b = points[i + 1]
            let r = Geo.projectOntoSegment(p, a, b)
            let segLen = cumulative[i + 1] - cumulative[i]
            let bearing = Geo.bearing(from: a, to: b)
            var score = r.distance
            if let c = course, c >= 0, segLen > 1 {
                score += min(90, Geo.headingDifference(c, bearing)) * headingWeightMetersPerDegree
            }
            if score < bestScore {
                bestScore = score
                best = PolylineProjection(
                    segmentIndex: i,
                    coordinate: r.point,
                    distanceAlong: cumulative[i] + r.t * segLen,
                    crossTrackDistance: r.distance,
                    segmentBearing: bearing
                )
            }
        }
        return best
    }

    /// Coordinate at a given distance along the line (clamped).
    public func coordinate(atDistance d: Double) -> GeoPoint? {
        guard let first = points.first else { return nil }
        if d <= 0 || points.count == 1 { return first }
        if d >= length { return points.last }
        var lo = 0, hi = cumulative.count - 1
        while hi - lo > 1 {
            let mid = (lo + hi) / 2
            if cumulative[mid] <= d { lo = mid } else { hi = mid }
        }
        let segLen = cumulative[hi] - cumulative[lo]
        let t = segLen > 0 ? (d - cumulative[lo]) / segLen : 0
        let a = points[lo], b = points[hi]
        return GeoPoint(
            latitude: a.latitude + (b.latitude - a.latitude) * t,
            longitude: a.longitude + (b.longitude - a.longitude) * t
        )
    }
}
