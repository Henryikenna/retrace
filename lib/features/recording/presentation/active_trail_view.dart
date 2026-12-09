import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/location/tracking_models.dart';
import '../../../core/maps/trail_map.dart';
import '../../../core/utils/formatters.dart';
import '../../landmarks/presentation/landmark_widgets.dart';
import '../application/trail_controller.dart';
import 'widgets/common.dart';

/// Recording (or paused) trail: the map, stats and "Take me back".
class ActiveTrailView extends ConsumerWidget {
  const ActiveTrailView({super.key, required this.state});

  final TrailState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trail = state.trail!;
    final controller = ref.read(trailControllerProvider.notifier);
    final theme = Theme.of(context);
    final paused = state.phase == TrailPhase.paused;
    final busy = state.busy;
    final accuracy = state.latestAccuracy;

    return MapWithPanel(
      map: TrailMap(
        trail: [for (final point in state.outbound) point.position],
        start: trail.startPoint,
        current: state.displayFix?.position,
        currentAccuracy: state.displayFix?.accuracy,
        currentIsApproximate: state.displayFixIsApproximate,
        landmarks: mapLandmarks(context, ref, state.landmarks, canDelete: true),
      ),
      panel: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              paused
                  ? StatusChip(
                      label: 'Paused',
                      color: theme.colorScheme.outline,
                    )
                  : StatusChip(
                      label: 'Recording',
                      color: theme.colorScheme.error,
                    ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'From: ${trail.name}',
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (!paused) GpsStatusNotice(state: state, returning: false),
          if (paused)
            const Notice(
              icon: Icons.pause,
              text: 'Recording is paused. Resume before you move on.',
            ),
          Row(
            children: [
              StatTile(
                label: 'Distance',
                value: formatDistance(trail.distanceMeters),
              ),
              ElapsedStat(since: trail.startedAt),
              StatTile(
                label: 'GPS accuracy',
                value: accuracy == null ? '–' : '±${accuracy.round()} m',
                valueColor:
                    accuracy != null && accuracy > recordingAccuracyLimitMeters
                    ? theme.colorScheme.error
                    : null,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '${trail.acceptedPointCount} points saved · '
            '${trail.rejectedPointCount} filtered',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          PrimaryButton(
            label: 'Take me back',
            icon: Icons.u_turn_left,
            onPressed: busy || !state.canTurnBack ? null : controller.turnBack,
          ),
          const SizedBox(height: 8),
          AddLandmarkButton(state: state),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: busy
                      ? null
                      : paused
                      ? controller.resume
                      : controller.pause,
                  icon: Icon(paused ? Icons.play_arrow : Icons.pause),
                  label: Text(paused ? 'Resume' : 'Pause'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextButton(
                  onPressed: busy
                      ? null
                      : () async {
                          if (await confirmEndTrail(context)) {
                            controller.endTrail();
                          }
                        },
                  child: const Text('End trail'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
