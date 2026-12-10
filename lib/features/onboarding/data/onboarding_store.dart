import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Remembers whether the user has been through onboarding.
abstract class OnboardingStore {
  Future<bool> isCompleted();

  Future<void> markCompleted();
}

class SharedPreferencesOnboardingStore implements OnboardingStore {
  // Versioned, so a substantially new onboarding can be shown again later.
  static const _completedKey = 'onboarding_completed_v1';

  final _preferences = SharedPreferencesAsync();

  @override
  Future<bool> isCompleted() async =>
      await _preferences.getBool(_completedKey) ?? false;

  @override
  Future<void> markCompleted() => _preferences.setBool(_completedKey, true);
}

final onboardingStoreProvider = Provider<OnboardingStore>(
  (ref) => SharedPreferencesOnboardingStore(),
);
