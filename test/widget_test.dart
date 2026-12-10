import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:retrace/app/app.dart';
import 'package:retrace/core/location/tracking_models.dart';
import 'package:retrace/features/onboarding/data/onboarding_store.dart';
import 'package:retrace/features/recording/application/trail_controller.dart';

import 'support/fake_onboarding_store.dart';
import 'support/fake_tracking_platform.dart';

/// The filled button labelled [label]. `FilledButton.icon` builds a private
/// subclass, so match by `is` rather than exact type.
Finder filledButton(String label) => find.ancestor(
  of: find.text(label),
  matching: find.byWidgetPredicate((widget) => widget is FilledButton),
);

void main() {
  testWidgets('starts a trail from the home screen', (tester) async {
    final platform = FakeTrackingPlatform();
    addTearDown(platform.close);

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

    expect(find.text('Never lose your way back.'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Blue gate');

    final start = filledButton('Start trail');
    await tester.ensureVisible(start);
    await tester.tap(start);
    await tester.pump();
    await tester.pump();

    expect(platform.calls, contains('startTrail'));
    expect(find.text('Recording'), findsOneWidget);
    expect(find.text('From: Blue gate'), findsOneWidget);
    // No GPS fix yet: no map, and nothing to go back to.
    expect(find.text('Waiting for GPS…'), findsOneWidget);
    final takeMeBack = tester.widget<FilledButton>(filledButton('Take me back'));
    expect(takeMeBack.onPressed, isNull);
    expect(
      find.text('Getting your starting point. Stay where you are for a moment.'),
      findsOneWidget,
    );

    // Indoors: only fixes too inaccurate to record.
    platform.emitFix(
      offset(),
      accuracy: 125,
      accepted: false,
      rejectReason: RejectReason.lowAccuracy,
    );
    await tester.pump();
    expect(
      find.textContaining('Weak GPS signal (±125 m).'),
      findsOneWidget,
    );
    expect(
      find.textContaining('starting point is set once it’s ±25 m or better'),
      findsOneWidget,
    );
    expect(find.text('±125 m'), findsOneWidget);
    expect(find.textContaining('Getting your starting point'), findsNothing);

    // Dispose the tree so the elapsed-time ticker stops.
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('adds, shows and deletes a landmark', (tester) async {
    final platform = FakeTrackingPlatform();
    addTearDown(platform.close);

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
    final start = filledButton('Start trail');
    await tester.ensureVisible(start);
    await tester.tap(start);
    await tester.pump();
    await tester.pump();

    final addButton = find.ancestor(
      of: find.text('Add landmark'),
      matching: find.byWidgetPredicate((widget) => widget is OutlinedButton),
    );
    // No position yet.
    expect(tester.widget<OutlinedButton>(addButton).onPressed, isNull);

    // Weak GPS: allowed, with a warning.
    platform.emitFix(
      offset(),
      accuracy: 60,
      accepted: false,
      rejectReason: RejectReason.lowAccuracy,
    );
    await tester.pump();
    await tester.ensureVisible(addButton);
    await tester.tap(addButton);
    await tester.pumpAndSettle();
    expect(find.text('Note (optional)'), findsOneWidget);
    expect(
      find.text('GPS is weak, so this pin may be up to 60 m off.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(platform.calls, isNot(contains('addLandmark')));

    // Good GPS.
    platform.emitFix(offset(north: 10), accuracy: 6);
    await tester.pump();
    await tester.tap(addButton);
    await tester.pumpAndSettle();
    expect(find.textContaining('GPS is weak'), findsNothing);
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      'Blue gate',
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(platform.calls, contains('addLandmark'));
    expect(find.text('Landmark added.'), findsOneWidget);
    // The pin's label on the map.
    expect(find.text('Blue gate'), findsOneWidget);

    await tester.tap(find.text('Blue gate'));
    await tester.pumpAndSettle();
    expect(find.text('Added at 12:10 PM.'), findsOneWidget);
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(platform.calls, contains('deleteLandmark'));
    expect(find.text('Blue gate'), findsNothing);

    await tester.pumpWidget(const SizedBox());
  });
}
