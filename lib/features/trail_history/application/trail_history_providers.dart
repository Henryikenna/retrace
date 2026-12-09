import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/location/tracking_models.dart';
import '../../recording/application/trail_controller.dart';

/// Ended trails, newest first. Reloaded each time the history is opened.
final savedTrailsProvider = FutureProvider.autoDispose<List<TrailSummary>>(
  (ref) => ref.watch(trackingPlatformProvider).listCompletedTrails(),
);

/// Everything needed to show one saved trail.
class SavedTrail {
  const SavedTrail({
    required this.trail,
    required this.outbound,
    required this.returnPath,
    required this.landmarks,
  });

  final Trail trail;

  /// Accepted points recorded before the user turned back.
  final List<TrailPoint> outbound;

  /// Accepted points recorded while walking back.
  final List<TrailPoint> returnPath;
  final List<Landmark> landmarks;

  bool get hasRoute => outbound.isNotEmpty || returnPath.isNotEmpty;
}

/// One saved trail, or null if it no longer exists.
final savedTrailProvider = FutureProvider.autoDispose
    .family<SavedTrail?, String>((ref, trailId) async {
      final platform = ref.watch(trackingPlatformProvider);
      final trail = await platform.getTrail(trailId);
      if (trail == null) return null;
      final points = await platform.getPoints(trailId);
      final landmarks = await platform.getLandmarks(trailId);
      return SavedTrail(
        trail: trail,
        outbound: [
          for (final point in points)
            if (trail.isOutbound(point.sequence)) point,
        ],
        returnPath: [
          for (final point in points)
            if (!trail.isOutbound(point.sequence)) point,
        ],
        landmarks: landmarks,
      );
    });
