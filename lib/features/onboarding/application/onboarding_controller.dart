import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/onboarding_store.dart';

/// Whether onboarding has been completed.
final onboardingCompletedProvider =
    AsyncNotifierProvider<OnboardingController, bool>(OnboardingController.new);

class OnboardingController extends AsyncNotifier<bool> {
  @override
  Future<bool> build() async {
    try {
      return await ref.watch(onboardingStoreProvider).isCompleted();
    } catch (_) {
      // If the setting can't be read, don't keep the user out of the app.
      return true;
    }
  }

  /// Onboarding is done: go to the home screen and don't show it again.
  Future<void> complete() async {
    state = const AsyncData(true);
    try {
      await ref.read(onboardingStoreProvider).markCompleted();
    } catch (_) {
      // Not saved: onboarding shows once more on the next launch. Harmless.
    }
  }
}
