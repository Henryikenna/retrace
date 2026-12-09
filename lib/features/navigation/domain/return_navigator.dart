import 'dart:math' as math;

import '../../../core/geo/geo_point.dart';

class ReturnNavigatorConfig {
  const ReturnNavigatorConfig({
    this.arrivalRadiusMeters = 15,
    this.offTrailMeters = 20,
    this.maxAccuracyAllowanceMeters = 30,
    this.offTrailConfirmations = 2,
    this.backtrackSegments = 5,
    this.lookaheadMeters = 10,
    this.tieToleranceMeters = 1,
  });

  /// Base distance from the starting point within which the user has arrived.
  final double arrivalRadiusMeters;

  /// Base distance from the trail beyond which the user may be off it.
  final double offTrailMeters;

  /// A fix's accuracy radius is added to [arrivalRadiusMeters] and
  /// [offTrailMeters], up to this cap, so GPS error neither hides an arrival
  /// nor triggers false off-trail warnings.
  final double maxAccuracyAllowanceMeters;

  /// Consecutive far-away fixes needed before showing "off trail", so a single
  /// noisy reading isn't treated as a deviation.
  final int offTrailConfirmations;

  /// How many segments behind the current progress are still searched, to
  /// tolerate GPS noise and small backtracks.
  final int backtrackSegments;

  /// The next target is the first trail point at least this far ahead.
  final double lookaheadMeters;

  /// Segments this close to the nearest one count as equally near.
  final double tieToleranceMeters;
}

class ReturnProgress {
  const ReturnProgress({
    required this.position,
    required this.alongMeters,
    required this.remainingMeters,
    required this.distanceFromTrailMeters,
    required this.distanceToStartMeters,
    required this.offTrail,
    required this.arrived,
    required this.target,
    required this.distanceToTargetMeters,
    required this.bearingToTargetDegrees,
    required this.completedFraction,
  });

  final GeoPoint position;

  /// How far along the route back the user is, measured from where they
  /// turned back. While off the trail, where they left it.
  final double alongMeters;

  /// Distance to the starting point along the recorded trail (plus the
  /// distance back to the trail when away from it).
  final double remainingMeters;
  final double distanceFromTrailMeters;

  /// Straight-line distance to the starting point.
  final double distanceToStartMeters;

  /// The user has been away from the trail for several consecutive fixes.
  final bool offTrail;

  /// The user reached the starting point. Stays true once reached.
  final bool arrived;

  /// Where to head next: a point ahead on the trail, or the nearest point of
  /// the trail when away from it.
  final GeoPoint target;
  final double distanceToTargetMeters;
  final double bearingToTargetDegrees;

  /// 0 at the far end of the trail, 1 at the starting point.
  final double completedFraction;
}

/// Guides the user back along their recorded trail, from where they turned
/// back to where they started.
///
/// It follows the breadcrumbs in reverse rather than calculating a new route.
class ReturnNavigator {
  ReturnNavigator(
    List<GeoPoint> outbound, {
    this.config = const ReturnNavigatorConfig(),
  }) : assert(outbound.isNotEmpty, 'A route needs at least one point'),
       route = List.unmodifiable(outbound.reversed) {
    var total = 0.0;
    _cumulative.add(0);
    for (var i = 1; i < route.length; i++) {
      total += distanceMeters(route[i - 1], route[i]);
      _cumulative.add(total);
    }
  }

  final ReturnNavigatorConfig config;

  /// The outbound trail reversed: the first point is where the user turned
  /// back, the last is the starting point.
  final List<GeoPoint> route;

  /// Distance along [route] from its first point to each point.
  final List<double> _cumulative = [];

  int _committedSegment = 0;
  int _farCount = 0;
  bool _arrived = false;

  GeoPoint get start => route.last;

  double get totalMeters => _cumulative.last;

  ReturnProgress update(GeoPoint position, {double? accuracy}) {
    final allowance = (accuracy ?? 0.0).clamp(
      0.0,
      config.maxAccuracyAllowanceMeters,
    );
    final distanceToStart = distanceMeters(position, start);
    if (distanceToStart <= config.arrivalRadiusMeters + allowance) {
      _arrived = true;
    }

    if (route.length == 1) {
      return ReturnProgress(
        position: position,
        alongMeters: 0,
        remainingMeters: distanceToStart,
        distanceFromTrailMeters: distanceToStart,
        distanceToStartMeters: distanceToStart,
        offTrail: false,
        arrived: _arrived,
        target: start,
        distanceToTargetMeters: distanceToStart,
        bearingToTargetDegrees: bearingDegrees(position, start),
        completedFraction: _arrived ? 1 : 0,
      );
    }

    // Nearest segment, searching from slightly behind the committed progress.
    final (
      index: bestIndex,
      projection: best,
      nearestDistance: nearestDistance,
    ) = _nearestSegment(
      position,
      math.max(0, _committedSegment - config.backtrackSegments),
    );

    final isFar = nearestDistance > config.offTrailMeters + allowance;
    _farCount = isFar ? _farCount + 1 : 0;
    final offTrail = _farCount >= config.offTrailConfirmations;

    // Progress only moves while the user is on the trail. When away from it,
    // guide them back to where they left it.
    final int segment;
    final SegmentProjection projection;
    if (isFar) {
      segment = _committedSegment;
      projection = projectOntoSegment(
        position,
        route[segment],
        route[segment + 1],
      );
    } else {
      _committedSegment = bestIndex;
      segment = bestIndex;
      projection = best;
    }

    final alongPosition =
        _cumulative[segment] + distanceMeters(route[segment], projection.point);
    final remainingAlong = math.max(0.0, totalMeters - alongPosition);

    final GeoPoint target;
    if (isFar) {
      target = projection.point;
    } else {
      var targetIndex = route.length - 1;
      for (var j = segment + 1; j < route.length; j++) {
        // The small epsilon absorbs floating-point error at exactly 10 m.
        if (_cumulative[j] - alongPosition >= config.lookaheadMeters - 1e-6) {
          targetIndex = j;
          break;
        }
      }
      target = route[targetIndex];
    }

    return ReturnProgress(
      position: position,
      alongMeters: alongPosition,
      remainingMeters:
          remainingAlong + (isFar ? projection.distanceMeters : 0),
      distanceFromTrailMeters: nearestDistance,
      distanceToStartMeters: distanceToStart,
      offTrail: offTrail,
      arrived: _arrived,
      target: target,
      distanceToTargetMeters: distanceMeters(position, target),
      bearingToTargetDegrees: bearingDegrees(position, target),
      completedFraction: _arrived
          ? 1
          : totalMeters == 0
          ? 0
          : (1 - remainingAlong / totalMeters).clamp(0.0, 1.0),
    );
  }

  /// Distance along [route] from its first point (where the user turned back)
  /// to the point of the trail nearest [point], such as a landmark. Near-ties
  /// are resolved the same way as in [update].
  double alongMeters(GeoPoint point) {
    if (route.length == 1) return 0;
    final (:index, :projection, nearestDistance: _) = _nearestSegment(point, 0);
    return _cumulative[index] + distanceMeters(route[index], projection.point);
  }

  /// The segment nearest [position], from [firstSearched] to the end of the
  /// route. Near-ties go to the later segment: where the trail crosses or
  /// doubles back on itself, that skips the loop.
  ({int index, SegmentProjection projection, double nearestDistance})
  _nearestSegment(GeoPoint position, int firstSearched) {
    final lastSegment = route.length - 2;
    final projections = [
      for (var i = firstSearched; i <= lastSegment; i++)
        projectOntoSegment(position, route[i], route[i + 1]),
    ];
    final nearestDistance = projections
        .map((p) => p.distanceMeters)
        .reduce(math.min);
    var bestOffset = 0;
    for (var k = projections.length - 1; k >= 0; k--) {
      if (projections[k].distanceMeters <=
          nearestDistance + config.tieToleranceMeters) {
        bestOffset = k;
        break;
      }
    }
    return (
      index: firstSearched + bestOffset,
      projection: projections[bestOffset],
      nearestDistance: nearestDistance,
    );
  }
}
