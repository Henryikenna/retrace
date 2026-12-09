import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/location/tracking_models.dart';
import '../../../core/utils/formatters.dart';
import '../../recording/presentation/widgets/common.dart';
import '../application/trail_history_providers.dart';
import 'saved_trail_page.dart';

/// "Tue 9 Dec, 10:56": when a trail started.
String trailTitle(BuildContext context, Trail trail) =>
    '${formatDay(trail.startedAt, now: DateTime.now())}, '
    '${formatClockTime(context, trail.startedAt)}';

/// How long a saved trail lasted.
Duration trailDuration(Trail trail) =>
    (trail.endedAt ?? trail.startedAt).difference(trail.startedAt);

/// The list of ended trails, newest first.
class SavedTrailsPage extends ConsumerWidget {
  const SavedTrailsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trails = ref.watch(savedTrailsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Saved trails')),
      body: trails.when(
        data: (trails) => trails.isEmpty
            ? const HistoryMessage(
                icon: Icons.route,
                text: 'No saved trails yet. Trails you end appear here.',
              )
            : ListView.separated(
                padding: const EdgeInsets.symmetric(vertical: 8),
                itemCount: trails.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, index) =>
                    _TrailRow(summary: trails[index]),
              ),
        error: (error, _) => HistoryMessage(
          icon: Icons.error_outline,
          text: error is TrackingException
              ? error.message
              : 'Couldn’t load your trails.',
          actionLabel: 'Try again',
          onAction: () => ref.invalidate(savedTrailsProvider),
        ),
        loading: () => const Center(child: CircularProgressIndicator()),
      ),
    );
  }
}

class _TrailRow extends StatelessWidget {
  const _TrailRow({required this.summary});

  final TrailSummary summary;

  @override
  Widget build(BuildContext context) {
    final trail = summary.trail;
    final count = summary.landmarkCount;
    final details = [
      formatDistance(trail.distanceMeters),
      formatDuration(trailDuration(trail)),
      if (count > 0) count == 1 ? '1 landmark' : '$count landmarks',
    ].join(' · ');
    return ListTile(
      leading: const Icon(Icons.route),
      title: Text(trailTitle(context, trail)),
      subtitle: Text('From: ${trail.name}\n$details'),
      isThreeLine: true,
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => SavedTrailPage(trailId: trail.id),
        ),
      ),
    );
  }
}

/// A centred icon and message, with an optional action.
class HistoryMessage extends StatelessWidget {
  const HistoryMessage({
    super.key,
    required this.icon,
    required this.text,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String text;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 48, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(height: 16),
            Text(
              text,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyLarge,
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 16),
              OutlinedButton(onPressed: onAction, child: Text(actionLabel!)),
            ],
          ],
        ),
      ),
    );
  }
}
