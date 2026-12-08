import 'dart:math' as math;

/// Mean Earth radius in metres (IUGG). Must match `GeoMath.EARTH_RADIUS_METERS`
/// in the Android code.
const double earthRadiusMeters = 6371008.8;

/// Metres per degree of latitude on the [earthRadiusMeters] sphere.
const double metersPerDegree = earthRadiusMeters * math.pi / 180;

/// A WGS84 coordinate. The app's own type, so map and location libraries stay
/// replaceable.
class GeoPoint {
  const GeoPoint(this.latitude, this.longitude);

  final double latitude;
  final double longitude;

  @override
  bool operator ==(Object other) =>
      other is GeoPoint &&
      other.latitude == latitude &&
      other.longitude == longitude;

  @override
  int get hashCode => Object.hash(latitude, longitude);

  @override
  String toString() => 'GeoPoint($latitude, $longitude)';
}

double _radians(double degrees) => degrees * math.pi / 180;

/// Great-circle distance between [a] and [b], in metres.
double distanceMeters(GeoPoint a, GeoPoint b) {
  final phi1 = _radians(a.latitude);
  final phi2 = _radians(b.latitude);
  final dPhi = _radians(b.latitude - a.latitude);
  final dLambda = _radians(b.longitude - a.longitude);
  final h =
      math.sin(dPhi / 2) * math.sin(dPhi / 2) +
      math.cos(phi1) *
          math.cos(phi2) *
          math.sin(dLambda / 2) *
          math.sin(dLambda / 2);
  return 2 * earthRadiusMeters * math.asin(math.min(1, math.sqrt(h)));
}

/// Initial compass bearing from [from] to [to], in degrees in `[0, 360)`.
double bearingDegrees(GeoPoint from, GeoPoint to) {
  final phi1 = _radians(from.latitude);
  final phi2 = _radians(to.latitude);
  final dLambda = _radians(to.longitude - from.longitude);
  final y = math.sin(dLambda) * math.cos(phi2);
  final x =
      math.cos(phi1) * math.sin(phi2) -
      math.sin(phi1) * math.cos(phi2) * math.cos(dLambda);
  final degrees = math.atan2(y, x) * 180 / math.pi;
  return (degrees + 360) % 360;
}

/// The closest point to [position] on the segment from [a] to [b].
class SegmentProjection {
  const SegmentProjection({
    required this.point,
    required this.distanceMeters,
    required this.fraction,
  });

  /// The closest point on the segment.
  final GeoPoint point;

  /// Distance from the position to [point].
  final double distanceMeters;

  /// Where [point] lies along the segment: 0 at `a`, 1 at `b`.
  final double fraction;
}

/// Projects [position] onto the segment [a]–[b].
///
/// Uses a local flat-earth approximation centred on [position], which is
/// accurate to well under a metre over the short distances of a walking
/// trail.
SegmentProjection projectOntoSegment(GeoPoint position, GeoPoint a, GeoPoint b) {
  final cosLat = math.cos(_radians(position.latitude));
  double x(GeoPoint p) =>
      (p.longitude - position.longitude) * cosLat * metersPerDegree;
  double y(GeoPoint p) => (p.latitude - position.latitude) * metersPerDegree;

  final ax = x(a), ay = y(a);
  final dx = x(b) - ax, dy = y(b) - ay;
  final lengthSquared = dx * dx + dy * dy;
  final t = lengthSquared == 0
      ? 0.0
      : ((-ax * dx - ay * dy) / lengthSquared).clamp(0.0, 1.0);
  final px = ax + t * dx, py = ay + t * dy;
  return SegmentProjection(
    point: GeoPoint(
      a.latitude + t * (b.latitude - a.latitude),
      a.longitude + t * (b.longitude - a.longitude),
    ),
    distanceMeters: math.sqrt(px * px + py * py),
    fraction: t,
  );
}
