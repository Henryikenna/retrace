import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/location/tracking_models.dart';
import '../../../core/maps/trail_map.dart';
import '../../../core/utils/formatters.dart';
import '../../recording/application/trail_controller.dart';
import '../domain/upcoming_landmark.dart';

/// The trail's landmarks as map pins. Tapping one shows its details, with
/// a delete option when [canDelete].
List<TrailMapLandmark> mapLandmarks(
  BuildContext context,
  WidgetRef ref,
  TrailState state, {
  required bool canDelete,
}) => [
  for (final landmark in state.landmarks)
    TrailMapLandmark(
      position: landmark.position,
      label: landmark.label,
      roughRadiusMeters: landmark.isRough ? landmark.accuracy : null,
      onTap: () => _showDetails(context, ref, landmark, canDelete: canDelete),
    ),
];

Future<void> _showDetails(
  BuildContext context,
  WidgetRef ref,
  Landmark landmark, {
  required bool canDelete,
}) async {
  final localizations = MaterialLocalizations.of(context);
  final time = localizations.formatTimeOfDay(
    TimeOfDay.fromDateTime(landmark.createdAt),
  );
  final accuracy = landmark.accuracy;
  final delete = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(landmark.label),
      content: Text(
        landmark.isRough && accuracy != null
            ? 'Added at $time while GPS was weak, so it may be up to '
                  '${accuracy.round()} m off.'
            : 'Added at $time.',
      ),
      actions: [
        if (canDelete)
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            child: const Text('Delete'),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Close'),
        ),
      ],
    ),
  );
  // The trail may have moved on while the dialog was open.
  if (!(delete ?? false) || !context.mounted) return;
  await ref.read(trailControllerProvider.notifier).deleteLandmark(landmark.id);
}

/// "Add landmark": marks the spot shown on the map when tapped.
class AddLandmarkButton extends ConsumerWidget {
  const AddLandmarkButton({super.key, required this.state});

  final TrailState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final available =
        !state.busy && state.landmarkFixAt(DateTime.now()) != null;
    return OutlinedButton.icon(
      onPressed: available ? () => _add(context, ref) : null,
      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
      icon: const Icon(Icons.add_location_alt),
      label: const Text('Add landmark'),
    );
  }

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    // The position when tapped, not when the note is finished.
    final fix = ref.read(trailControllerProvider).landmarkFixAt(DateTime.now());
    if (fix == null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Waiting for GPS. Try again in a moment.'),
          ),
        );
      return;
    }
    final accuracy = fix.accuracy;
    final note = await showDialog<String>(
      context: context,
      builder: (context) => _AddLandmarkDialog(
        roughAccuracy:
            accuracy != null && accuracy > recordingAccuracyLimitMeters
            ? accuracy
            : null,
      ),
    );
    // The trail may have moved on while the dialog was open.
    if (note == null || !context.mounted) return;
    await ref.read(trailControllerProvider.notifier).addLandmark(fix, note);
  }
}

class _AddLandmarkDialog extends StatefulWidget {
  const _AddLandmarkDialog({required this.roughAccuracy});

  /// Set when GPS is too weak to record: the pin may be this far off.
  final double? roughAccuracy;

  @override
  State<_AddLandmarkDialog> createState() => _AddLandmarkDialogState();
}

class _AddLandmarkDialogState extends State<_AddLandmarkDialog> {
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  void _save() => Navigator.of(context).pop(_note.text.trim());

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rough = widget.roughAccuracy;
    return AlertDialog(
      title: const Text('Add landmark'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _note,
            autofocus: true,
            maxLength: landmarkNoteMaxLength,
            maxLengthEnforcement: MaxLengthEnforcement.enforced,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _save(),
            decoration: const InputDecoration(
              labelText: 'Note (optional)',
              hintText: 'e.g. Blue gate',
            ),
          ),
          if (rough != null)
            Text(
              'GPS is weak, so this pin may be up to ${rough.round()} m off.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}

/// "Next landmark: Blue gate · 40 m" on the way back.
class UpcomingLandmarkRow extends StatelessWidget {
  const UpcomingLandmarkRow({super.key, required this.upcoming});

  final UpcomingLandmark upcoming;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = upcoming.landmark.label;
    return Row(
      children: [
        const Icon(Icons.place, color: landmarkPinColor),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            upcoming.isHere
                ? 'Landmark here: $label'
                : 'Next landmark: $label · '
                      '${formatDistance(upcoming.aheadMeters)}',
            style: theme.textTheme.bodyLarge,
          ),
        ),
      ],
    );
  }
}
