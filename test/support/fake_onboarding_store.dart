import 'package:retrace/features/onboarding/data/onboarding_store.dart';

/// In-memory onboarding flag.
class FakeOnboardingStore implements OnboardingStore {
  FakeOnboardingStore({this.completed = false});

  bool completed;

  @override
  Future<bool> isCompleted() async => completed;

  @override
  Future<void> markCompleted() async => completed = true;
}
