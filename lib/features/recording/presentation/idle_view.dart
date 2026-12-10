import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/location/tracking_models.dart';
import '../../onboarding/presentation/onboarding_flow.dart';
import '../../trail_history/presentation/saved_trails_page.dart';
import '../application/trail_controller.dart';
import 'widgets/common.dart';

/// Home: name the starting point and start a trail.
class IdleView extends ConsumerStatefulWidget {
  const IdleView({super.key, required this.state});

  final TrailState state;

  @override
  ConsumerState<IdleView> createState() => _IdleViewState();
}

class _IdleViewState extends ConsumerState<IdleView> {
  final _nameController = TextEditingController();

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _start() {
    FocusScope.of(context).unfocus();
    ref.read(trailControllerProvider.notifier).startTrail(_nameController.text);
  }

  /// Onboarding again. Location access may have changed by the end of it.
  void _showHowItWorks() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (routeContext) => OnboardingFlow(
          onFinished: () {
            Navigator.of(routeContext).pop();
            if (mounted) ref.read(trailControllerProvider.notifier).refresh();
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final controller = ref.read(trailControllerProvider.notifier);
    final device = widget.state.device;
    final busy = widget.state.busy;

    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(24, 48, 24, 24),
        children: [
          Icon(Icons.route, size: 56, color: theme.colorScheme.primary),
          const SizedBox(height: 16),
          Text(
            'Retrace',
            style: theme.textTheme.headlineLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Never lose your way back.',
            style: theme.textTheme.titleMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 24),
          Text(
            'Start a trail where you are now, put your phone away and explore. '
            'When you’re done, Retrace guides you back the way you came.',
            style: theme.textTheme.bodyLarge,
          ),
          const SizedBox(height: 32),
          TextField(
            controller: _nameController,
            enabled: !busy,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _start(),
            decoration: const InputDecoration(
              labelText: 'Name this spot (optional)',
              hintText: 'Where my friends are waiting',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          if (device != null && !device.locationEnabled)
            Notice(
              icon: Icons.location_off,
              tone: NoticeTone.warning,
              text: 'Location is turned off.',
              actionLabel: 'Turn on',
              onAction: controller.openLocationSettings,
            ),
          if (device?.permission == LocationPermissionState.permanentlyDenied ||
              device?.permission == LocationPermissionState.approximate)
            Notice(
              icon: Icons.warning_amber,
              tone: NoticeTone.warning,
              text: 'Allow precise location for Retrace in Settings.',
              actionLabel: 'Settings',
              onAction: controller.openAppSettings,
            ),
          PrimaryButton(
            label: 'Start trail',
            icon: Icons.play_arrow,
            onPressed: busy ? null : _start,
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const SavedTrailsPage()),
            ),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
            ),
            icon: const Icon(Icons.history),
            label: const Text('Saved trails'),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: _showHowItWorks,
            child: const Text('How Retrace works'),
          ),
        ],
      ),
    );
  }
}
