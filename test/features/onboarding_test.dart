import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:retrace/app/app.dart';
import 'package:retrace/core/location/tracking_models.dart';
import 'package:retrace/features/onboarding/data/onboarding_store.dart';
import 'package:retrace/features/recording/application/trail_controller.dart';

import '../support/fake_onboarding_store.dart';
import '../support/fake_tracking_platform.dart';

const _notGranted = DeviceStatus(
  permission: LocationPermissionState.denied,
  locationEnabled: true,
  notificationsEnabled: false,
);

void main() {
  late FakeTrackingPlatform platform;
  late FakeOnboardingStore store;

  setUp(() {
    platform = FakeTrackingPlatform()..device = _notGranted;
    store = FakeOnboardingStore();
  });
  tearDown(() => platform.close());

  Future<void> launch(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          trackingPlatformProvider.overrideWithValue(platform),
          onboardingStoreProvider.overrideWithValue(store),
        ],
        child: const RetraceApp(),
      ),
    );
    await tester.pumpAndSettle();
  }

  const firstTitle = 'Explore freely. Your way back is saved.';
  const locationTitle = 'Location while you explore';
  const home = 'Never lose your way back.';

  testWidgets('first launch: pages, then location access, then home', (
    tester,
  ) async {
    platform.afterPermissionRequest = const DeviceStatus(
      permission: LocationPermissionState.granted,
      locationEnabled: true,
      notificationsEnabled: true,
    );
    await launch(tester);
    expect(find.text(firstTitle), findsOneWidget);
    expect(find.text(home), findsNothing);

    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('How it works'), findsOneWidget);
    expect(find.text('Add landmarks'), findsOneWidget);

    // Back goes to the previous page, not out of onboarding.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text(firstTitle), findsOneWidget);

    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text(locationTitle), findsOneWidget);
    expect(
      find.text('Your trails are saved only on this phone.'),
      findsOneWidget,
    );
    expect(store.completed, isFalse);

    await tester.tap(find.text('Allow location'));
    await tester.pumpAndSettle();
    expect(platform.calls, contains('requestPermissions'));
    expect(store.completed, isTrue);
    expect(find.text(home), findsOneWidget);
  });

  testWidgets('skip leads to the location page; not now skips the prompt', (
    tester,
  ) async {
    await launch(tester);
    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();
    expect(find.text(locationTitle), findsOneWidget);

    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(platform.calls, isNot(contains('requestPermissions')));
    expect(store.completed, isTrue);
    expect(find.text(home), findsOneWidget);
  });

  testWidgets('is not shown once completed, and can be reopened from home', (
    tester,
  ) async {
    store.completed = true;
    platform.device = const DeviceStatus(
      permission: LocationPermissionState.granted,
      locationEnabled: true,
      notificationsEnabled: true,
    );
    await launch(tester);
    expect(find.text(home), findsOneWidget);
    expect(find.text(firstTitle), findsNothing);

    final link = find.text('How Retrace works');
    await tester.ensureVisible(link);
    await tester.tap(link);
    await tester.pumpAndSettle();
    expect(find.text(firstTitle), findsOneWidget);

    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();
    // Location is already allowed: nothing to ask.
    expect(find.text('Allow location'), findsNothing);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text(home), findsOneWidget);
    expect(platform.calls, isNot(contains('requestPermissions')));
  });
}
