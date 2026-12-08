import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:retrace/app/app.dart';
import 'package:retrace/core/location/tracking_models.dart';
import 'package:retrace/features/recording/application/trail_controller.dart';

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
        overrides: [trackingPlatformProvider.overrideWithValue(platform)],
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
}
