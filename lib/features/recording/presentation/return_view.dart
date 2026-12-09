import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/location/tracking_models.dart';
import '../../../core/maps/trail_map.dart';
import '../../../core/utils/formatters.dart';
import '../../landmarks/presentation/landmark_widgets.dart';
import '../application/trail_controller.dart';
import 'widgets/common.dart';

/// Return navigation: follow the recorded trail back to the start.
class ReturnView extends ConsumerWidget {
  const ReturnView({super.key, required this.state});

  final TrailState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trail = state.trail!;
    final controller = ref.read(trailControllerProvider.notifier);
    final theme = Theme.of(context);
    final progress = state.progress;
    final busy = state.busy;
    final arrived = progress?.arrived ?? false;
    final paused = trail.status == TrailStatus.paused;
    final upcoming = state.upcomingLandmark;

    Future<void> end() async {
      if (arrived || await confirmEndTrail(context)) controller.endTrail();
    }

    return MapWithPanel(
      map: TrailMap(
        trail: [for (final point in state.outbound) point.position],
        returnPath: [for (final point in state.returnPath) point.position],
        start: trail.startPoint,
        current: state.displayFix?.position,
        currentAccuracy: state.displayFix?.accuracy,
        currentIsApproximate: state.displayFixIsApproximate,
        target: arrived ? null : progress?.target,
        landmarks: mapLandmarks(context, ref, state.landmarks, canDelete: true),
        emphasiseTrail: true,
      ),
      panel: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (paused)
            Notice(
              icon: Icons.pause,
              tone: NoticeTone.warning,
              text: 'Location updates are paused.',
              actionLabel: 'Resume',
              onAction: busy ? null : controller.resume,
            ),
          if (state.outbound.isEmpty)
            const Notice(
              icon: Icons.gps_off,
              tone: NoticeTone.warning,
              text: 'No trail was recorded, so there is no route to follow.',
            )
          else if (progress == null)
            state.gpsTooWeak
                ? GpsStatusNotice(state: state, returning: true)
                : const Notice(
                    icon: Icons.gps_fixed,
                    text: 'Finding your position…',
                  )
          else ...[
            if (arrived)
              Notice(
                icon: Icons.check_circle,
                tone: NoticeTone.success,
                text: 'You’re back at ${trail.name}.',
              )
            else if (progress.offTrail)
              const Notice(
                icon: Icons.warning_amber,
                tone: NoticeTone.warning,
                text: 'You’ve left your trail. Head back to the highlighted line.',
              ),
            if (!arrived) GpsStatusNotice(state: state, returning: true),
            Text(
              formatDistance(arrived ? 0 : progress.remainingMeters),
              style: theme.textTheme.displaySmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(
              'to ${trail.name}',
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            LinearProgressIndicator(
              value: progress.completedFraction,
              minHeight: 6,
              borderRadius: BorderRadius.circular(3),
            ),
            if (!arrived) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Transform.rotate(
                    angle: progress.bearingToTargetDegrees * math.pi / 180,
                    child: Icon(
                      Icons.navigation,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      progress.offTrail
                          ? 'Trail is ${formatDistance(progress.distanceToTargetMeters)} '
                                '${compassDirection(progress.bearingToTargetDegrees)}'
                          : 'Next: ${formatDistance(progress.distanceToTargetMeters)} '
                                '${compassDirection(progress.bearingToTargetDegrees)}',
                      style: theme.textTheme.bodyLarge,
                    ),
                  ),
                ],
              ),
              if (upcoming != null) ...[
                const SizedBox(height: 8),
                UpcomingLandmarkRow(upcoming: upcoming),
              ],
            ],
          ],
          const SizedBox(height: 16),
          PrimaryButton(
            label: arrived ? 'End trail' : 'I’m back, end trail',
            icon: Icons.flag,
            onPressed: busy ? null : end,
          ),
          const SizedBox(height: 8),
          AddLandmarkButton(state: state),
          const SizedBox(height: 8),
          TextButton(
            onPressed: busy ? null : controller.keepExploring,
            child: const Text('Keep exploring'),
          ),
        ],
      ),
    );
  }
}
