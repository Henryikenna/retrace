import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../recording/presentation/trail_screen.dart';
import '../application/onboarding_controller.dart';
import 'onboarding_flow.dart';

/// Shows onboarding on first launch, then the app.
class OnboardingGate extends ConsumerWidget {
  const OnboardingGate({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final completed = ref.watch(onboardingCompletedProvider);
    return switch (completed.value) {
      // Still reading the setting: a blank screen for a moment.
      null => const Scaffold(),
      true => const TrailScreen(),
      false => OnboardingFlow(
        onFinished: () =>
            ref.read(onboardingCompletedProvider.notifier).complete(),
      ),
    };
  }
}
