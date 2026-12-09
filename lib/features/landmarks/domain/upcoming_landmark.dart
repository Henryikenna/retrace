import '../../../core/location/tracking_models.dart';
import '../../navigation/domain/return_navigator.dart';

/// A landmark placed along the route back.
class LandmarkOnRoute {
  const LandmarkOnRoute({required this.landmark, required this.alongMeters});

  final Landmark landmark;

  /// Where the landmark sits on the route back: the distance from where the
  /// user turned back to the point of the trail nearest the landmark.
  final double alongMeters;
}

/// The landmark to point out next on the way back.
class UpcomingLandmark {
  const UpcomingLandmark({required this.landmark, required this.aheadMeters});

  final Landmark landmark;

  /// Distance along the trail to the landmark. Zero once the user is level
  /// with it.
  final double aheadMeters;

  /// The user is at the landmark, give or take [hereMeters].
  bool get isHere => aheadMeters <= hereMeters;

  static const hereMeters = 10.0;
}

/// Places [landmarks] on [navigator]'s route, in the order they are passed
/// on the way back. Needs a route of at least two points.
List<LandmarkOnRoute> placeLandmarks(
  ReturnNavigator navigator,
  List<Landmark> landmarks,
) {
  if (navigator.route.length < 2) return const [];
  return [
    for (final landmark in landmarks)
      LandmarkOnRoute(
        landmark: landmark,
        alongMeters: navigator.alongMeters(landmark.position),
      ),
  ]..sort((a, b) {
    final byPlace = a.alongMeters.compareTo(b.alongMeters);
    return byPlace != 0
        ? byPlace
        : a.landmark.number.compareTo(b.landmark.number);
  });
}

/// The first landmark the user, [alongMeters] along the route back, has not
/// yet passed. A landmark counts as passed once the user is more than
/// [UpcomingLandmark.hereMeters] beyond it, so it is shown as "here" while
/// they walk past.
UpcomingLandmark? findUpcomingLandmark(
  List<LandmarkOnRoute> placed,
  double alongMeters,
) {
  for (final item in placed) {
    final ahead = item.alongMeters - alongMeters;
    if (ahead >= -UpcomingLandmark.hereMeters) {
      return UpcomingLandmark(
        landmark: item.landmark,
        aheadMeters: ahead < 0 ? 0 : ahead,
      );
    }
  }
  return null;
}
