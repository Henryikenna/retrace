import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../../core/location/tracking_models.dart';
import '../../../../core/utils/formatters.dart';
import '../../application/trail_controller.dart';

/// Map on top, controls in a sheet at the bottom.
class MapWithPanel extends StatelessWidget {
  const MapWithPanel({super.key, required this.map, required this.panel});

  final Widget map;
  final Widget panel;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(child: map),
        Material(
          elevation: 8,
          color: Theme.of(context).colorScheme.surface,
          child: SafeArea(
            top: false,
            child: ConstrainedBox(
              // Always leave room for the map, even on small screens.
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.6,
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                child: panel,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class StatTile extends StatelessWidget {
  const StatTile({
    super.key,
    required this.label,
    required this.value,
    this.valueColor,
  });

  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w600,
              color: valueColor,
            ),
          ),
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

/// Time since [since], ticking every second.
class ElapsedStat extends StatefulWidget {
  const ElapsedStat({super.key, required this.since, this.label = 'Time'});

  final DateTime since;
  final String label;

  @override
  State<ElapsedStat> createState() => _ElapsedStatState();
}

class _ElapsedStatState extends State<ElapsedStat> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => StatTile(
    label: widget.label,
    value: formatDuration(DateTime.now().difference(widget.since)),
  );
}

enum NoticeTone { info, warning, success }

class Notice extends StatelessWidget {
  const Notice({
    super.key,
    required this.icon,
    required this.text,
    this.tone = NoticeTone.info,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String text;
  final NoticeTone tone;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (background, foreground) = switch (tone) {
      NoticeTone.info => (
        scheme.secondaryContainer,
        scheme.onSecondaryContainer,
      ),
      NoticeTone.warning => (scheme.errorContainer, scheme.onErrorContainer),
      NoticeTone.success => (
        scheme.primaryContainer,
        scheme.onPrimaryContainer,
      ),
    };
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(icon, color: foreground),
          const SizedBox(width: 12),
          Expanded(
            child: Text(text, style: TextStyle(color: foreground)),
          ),
          if (actionLabel != null && onAction != null)
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(foregroundColor: foreground),
              child: Text(actionLabel!),
            ),
        ],
      ),
    );
  }
}

/// Explains a GPS problem, or that the starting point is still being found.
/// Shows nothing when GPS is fine.
class GpsStatusNotice extends StatelessWidget {
  const GpsStatusNotice({
    super.key,
    required this.state,
    required this.returning,
  });

  final TrailState state;

  /// Wording for return navigation rather than recording.
  final bool returning;

  @override
  Widget build(BuildContext context) {
    final hasStart = state.trail?.startPoint != null;

    if (state.gpsTooWeak) {
      final accuracy = state.displayFixIsApproximate
          ? state.latestFix?.accuracy
          : null;
      final signal = accuracy == null
          ? 'No GPS signal.'
          : 'Weak GPS signal (±${accuracy.round()} m).';
      final limit = '±${recordingAccuracyLimitMeters.round()} m';
      final consequence = returning
          ? 'Follow the line on the map until it improves.'
          : hasStart
          ? 'Nothing is recorded until it’s $limit or better.'
          : 'Your starting point is set once it’s $limit or better.';
      return Notice(
        icon: Icons.gps_off,
        tone: NoticeTone.warning,
        text: '$signal $consequence Step outside or near a window.',
      );
    }

    if (!returning && !hasStart) {
      return const Notice(
        icon: Icons.gps_fixed,
        text: 'Getting your starting point. Stay where you are for a moment.',
      );
    }
    return const SizedBox.shrink();
  }
}

/// A small coloured label such as "Recording".
class StatusChip extends StatelessWidget {
  const StatusChip({super.key, required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

const _wideButtonSize = Size.fromHeight(52);

class PrimaryButton extends StatelessWidget {
  const PrimaryButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => FilledButton.icon(
    onPressed: onPressed,
    style: FilledButton.styleFrom(minimumSize: _wideButtonSize),
    icon: Icon(icon),
    label: Text(label),
  );
}

/// "14:32" or "2:32 PM", following the phone's 24-hour setting.
String formatClockTime(BuildContext context, DateTime time) =>
    MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay.fromDateTime(time),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );

Future<bool> confirmEndTrail(BuildContext context) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('End this trail?'),
      content: const Text(
        'Recording stops and you won’t be able to follow this trail back.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('End trail'),
        ),
      ],
    ),
  );
  return result ?? false;
}
