import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/maps/trail_map.dart';
import '../../../core/utils/formatters.dart';
import '../../landmarks/presentation/landmark_widgets.dart';
import '../application/trail_controller.dart';
import 'widgets/common.dart';

/// Summary of a trail that just ended.
class CompletedView extends ConsumerWidget {
  const CompletedView({super.key, required this.state});

  final TrailState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trail = state.trail!;
    final theme = Theme.of(context);
    final duration = (trail.endedAt ?? DateTime.now()).difference(
      trail.startedAt,
    );

    return MapWithPanel(
      map: TrailMap(
        trail: [for (final point in state.outbound) point.position],
        returnPath: [for (final point in state.returnPath) point.position],
        start: trail.startPoint,
        landmarks: mapLandmarks(
          context,
          ref,
          state.landmarks,
          canDelete: false,
        ),
        showWholeTrail: true,
      ),
      panel: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Trail ended',
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          Text(
            'From: ${trail.name}',
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              StatTile(
                label: 'Distance',
                value: formatDistance(trail.distanceMeters),
              ),
              StatTile(label: 'Time', value: formatDuration(duration)),
              StatTile(
                label: 'Points saved',
                value: '${trail.acceptedPointCount}',
              ),
            ],
          ),
          const SizedBox(height: 16),
          PrimaryButton(
            label: 'Done',
            icon: Icons.check_circle,
            onPressed: ref
                .read(trailControllerProvider.notifier)
                .dismissCompleted,
          ),
        ],
      ),
    );
  }
}
