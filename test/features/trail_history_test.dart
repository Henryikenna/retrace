import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:retrace/app/app.dart';
import 'package:retrace/core/utils/formatters.dart';
import 'package:retrace/features/onboarding/data/onboarding_store.dart';
import 'package:retrace/features/recording/application/trail_controller.dart';

import '../support/fake_onboarding_store.dart';
import '../support/fake_tracking_platform.dart';

void main() {
  late FakeTrackingPlatform platform;

  setUp(() => platform = FakeTrackingPlatform());
  tearDown(() => platform.close());

  /// Opens the app and taps "Saved trails" on the home screen.
  Future<void> openHistory(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          trackingPlatformProvider.overrideWithValue(platform),
          onboardingStoreProvider.overrideWithValue(
            FakeOnboardingStore(completed: true),
          ),
        ],
        child: const RetraceApp(),
      ),
    );
    await tester.pump();
    await tester.pump();
    final button = find.text('Saved trails');
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  String titleFor(DateTime startedAt, String time) =>
      '${formatDay(startedAt, now: DateTime.now())}, $time';

  testWidgets('says when there are no saved trails', (tester) async {
    await openHistory(tester);
    expect(find.text('Saved trails'), findsOneWidget); // The page title.
    expect(
      find.text('No saved trails yet. Trails you end appear here.'),
      findsOneWidget,
    );
  });

  testWidgets('lists ended trails newest first, opens and deletes one', (
    tester,
  ) async {
    final older = DateTime(2026, 12, 8, 10, 56);
    final newer = DateTime(2026, 12, 9, 9, 5);
    final olderId = platform.seedCompletedTrail(
      name: 'Blue gate',
      startedAt: older,
      outbound: [for (var m = 0; m <= 100; m += 10) offset(north: m * 1.0)],
      returnPoints: [offset(north: 50), offset()],
      landmarks: [
        (position: offset(north: 40), note: 'Pharmacy'),
        (position: offset(north: 80), note: null),
      ],
    );
    platform.seedCompletedTrail(name: 'Starting point', startedAt: newer);

    await openHistory(tester);
    expect(platform.calls, contains('listCompletedTrails'));

    final olderTitle = titleFor(older, '10:56 AM');
    final newerTitle = titleFor(newer, '9:05 AM');
    expect(find.text(olderTitle), findsOneWidget);
    expect(find.text(newerTitle), findsOneWidget);
    // Newest first.
    expect(
      tester.getTopLeft(find.text(newerTitle)).dy,
      lessThan(tester.getTopLeft(find.text(olderTitle)).dy),
    );
    // 100 m out and 100 m back; 30 minutes; landmarks only when there are any.
    expect(
      find.text('From: Blue gate\n200 m · 30:00 · 2 landmarks'),
      findsOneWidget,
    );
    expect(find.text('From: Starting point\n0 m · 30:00'), findsOneWidget);

    // A trail without a single recorded point.
    await tester.tap(find.text(newerTitle));
    await tester.pumpAndSettle();
    expect(find.textContaining('No route was recorded.'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    // The trail with a route and landmarks.
    await tester.tap(find.text(olderTitle));
    await tester.pumpAndSettle();
    expect(find.text(olderTitle), findsOneWidget); // The page title.
    expect(find.text('From: Blue gate'), findsOneWidget);
    expect(find.text('200 m'), findsOneWidget);
    expect(find.text('30:00'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    // Landmark pins, readable but not deletable here.
    expect(find.text('Pharmacy'), findsOneWidget);
    expect(find.text('Landmark 2'), findsOneWidget);
    await tester.tap(find.text('Pharmacy'));
    await tester.pumpAndSettle();
    expect(find.text('Added at 11:01 AM.'), findsOneWidget);
    expect(find.text('Delete'), findsNothing);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    // Cancelling keeps it.
    await tester.tap(find.text('Delete trail'));
    await tester.pumpAndSettle();
    expect(find.text('Delete this trail?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(platform.calls, isNot(contains('deleteTrail')));

    await tester.tap(find.text('Delete trail'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(platform.calls, contains('deleteTrail'));
    expect(find.text('Trail deleted.'), findsOneWidget);
    // Back on the list, which no longer has it.
    expect(find.text(olderTitle), findsNothing);
    expect(find.text(newerTitle), findsOneWidget);
    expect(await platform.getTrail(olderId), isNull);
  });
}
