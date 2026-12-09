import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/location/tracking_models.dart';
import '../../../core/maps/trail_map.dart';
import '../../../core/utils/formatters.dart';
import '../../landmarks/presentation/landmark_widgets.dart';
import '../../recording/application/trail_controller.dart';
import '../../recording/presentation/widgets/common.dart';
import '../application/trail_history_providers.dart';
import 'saved_trails_page.dart';

/// One saved trail: its map, its stats and "Delete trail".
class SavedTrailPage extends ConsumerStatefulWidget {
  const SavedTrailPage({super.key, required this.trailId});

  final String trailId;

  @override
  ConsumerState<SavedTrailPage> createState() => _SavedTrailPageState();
}

class _SavedTrailPageState extends ConsumerState<SavedTrailPage> {
  bool _deleting = false;

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this trail?'),
        content: const Text(
          'Its route and landmarks will be removed from this phone. '
          'This can’t be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (!(confirmed ?? false) || !mounted || _deleting) return;

    setState(() => _deleting = true);
    final messenger = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    try {
      await container
          .read(trackingPlatformProvider)
          .deleteTrail(widget.trailId);
    } on TrackingException catch (e) {
      if (mounted) setState(() => _deleting = false);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.message)));
      return;
    }
    // The list underneath reloads, even if this page has already closed.
    container.invalidate(savedTrailsProvider);
    if (!mounted) return;
    Navigator.of(context).pop();
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Trail deleted.')));
  }

  @override
  Widget build(BuildContext context) {
    final saved = ref.watch(savedTrailProvider(widget.trailId));
    final trail = saved.value?.trail;
    return Scaffold(
      appBar: AppBar(
        title: Text(trail == null ? 'Trail' : trailTitle(context, trail)),
      ),
      body: saved.when(
        data: (saved) => saved == null
            ? const HistoryMessage(
                icon: Icons.route,
                text: 'This trail no longer exists.',
              )
            : _SavedTrailBody(
                saved: saved,
                onDelete: _deleting ? null : _delete,
              ),
        error: (error, _) => HistoryMessage(
          icon: Icons.error_outline,
          text: error is TrackingException
              ? error.message
              : 'Couldn’t load this trail.',
          actionLabel: 'Try again',
          onAction: () => ref.invalidate(savedTrailProvider(widget.trailId)),
        ),
        loading: () => const Center(child: CircularProgressIndicator()),
      ),
    );
  }
}

class _SavedTrailBody extends ConsumerWidget {
  const _SavedTrailBody({required this.saved, required this.onDelete});

  final SavedTrail saved;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trail = saved.trail;
    final theme = Theme.of(context);
    return MapWithPanel(
      map: saved.hasRoute
          ? TrailMap(
              trail: [for (final point in saved.outbound) point.position],
              returnPath: [
                for (final point in saved.returnPath) point.position,
              ],
              start: trail.startPoint,
              landmarks: mapLandmarks(
                context,
                ref,
                saved.landmarks,
                canDelete: false,
              ),
              showWholeTrail: true,
            )
          : const _NoRoute(),
      panel: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'From: ${trail.name}',
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              StatTile(
                label: 'Distance',
                value: formatDistance(trail.distanceMeters),
              ),
              StatTile(
                label: 'Time',
                value: formatDuration(trailDuration(trail)),
              ),
              StatTile(label: 'Landmarks', value: '${saved.landmarks.length}'),
            ],
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: onDelete,
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
              foregroundColor: theme.colorScheme.error,
            ),
            icon: const Icon(Icons.delete_outline),
            label: const Text('Delete trail'),
          ),
        ],
      ),
    );
  }
}

/// In place of the map when no GPS point was ever recorded.
class _NoRoute extends StatelessWidget {
  const _NoRoute();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ColoredBox(
      color: theme.colorScheme.surfaceContainerHighest,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.gps_off,
                size: 40,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(height: 12),
              Text(
                'No route was recorded. GPS never got accurate enough '
                'before the trail ended.',
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
