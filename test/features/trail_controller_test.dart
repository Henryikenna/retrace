import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:retrace/core/location/tracking_models.dart';
import 'package:retrace/features/recording/application/trail_controller.dart';

import '../support/fake_tracking_platform.dart';

/// Lets queued microtasks and async platform calls finish.
Future<void> settle() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  late FakeTrackingPlatform platform;
  late ProviderContainer container;

  TrailState read() => container.read(trailControllerProvider);
  TrailController controller() =>
      container.read(trailControllerProvider.notifier);

  setUp(() {
    platform = FakeTrackingPlatform();
    container = ProviderContainer(
      overrides: [trackingPlatformProvider.overrideWithValue(platform)],
    );
    container.listen(trailControllerProvider, (_, _) {});
  });

  tearDown(() async {
    container.dispose();
    await platform.close();
  });

  test('loads to idle when no trail is active', () async {
    expect(read().phase, TrailPhase.loading);
    await settle();
    expect(read().phase, TrailPhase.idle);
    expect(read().device?.permission, LocationPermissionState.granted);
  });

  test('records a trail from live fixes', () async {
    await settle();
    await controller().startTrail('  Where my friends are waiting  ');
    expect(read().phase, TrailPhase.recording);
    expect(read().trail!.name, 'Where my friends are waiting');
    expect(read().canTurnBack, isFalse);

    platform.emitFix(offset());
    platform.emitFix(offset(north: 20));
    platform.emitFix(offset(north: 21), accepted: false);
    platform.emitFix(offset(north: 40));

    final state = read();
    expect(state.outbound, hasLength(3));
    expect(state.trail!.distanceMeters, closeTo(40, 0.05));
    expect(state.trail!.startPoint, offset());
    expect(state.trail!.acceptedPointCount, 3);
    expect(state.trail!.rejectedPointCount, 1);
    expect(state.currentFix!.sequence, 4);
    expect(state.canTurnBack, isTrue);
  });

  test('a rejected jump is not treated as the current position', () async {
    await settle();
    await controller().startTrail('');
    platform.emitFix(offset());
    platform.emitFix(
      offset(north: 500),
      accepted: false,
      rejectReason: RejectReason.jump,
    );
    expect(read().currentFix!.sequence, 1);
  });

  test('shows a rough position while GPS is too weak to record', () async {
    await settle();
    await controller().startTrail('Gate');
    expect(read().displayFix, isNull);
    expect(read().gpsTooWeak, isFalse);

    platform.emitFix(
      offset(north: 3),
      accuracy: 125,
      accepted: false,
      rejectReason: RejectReason.lowAccuracy,
    );
    var state = read();
    expect(state.gpsTooWeak, isTrue);
    expect(state.displayFixIsApproximate, isTrue);
    expect(state.displayFix!.sequence, 1);
    expect(state.latestAccuracy, 125);
    expect(state.outbound, isEmpty);
    expect(state.trail!.startPoint, isNull);

    // A good fix ends the weak state.
    platform.emitFix(offset(), accuracy: 8);
    state = read();
    expect(state.gpsTooWeak, isFalse);
    expect(state.displayFixIsApproximate, isFalse);
    expect(state.displayFix!.sequence, 2);
    expect(state.trail!.startPoint, offset());
  });

  test('inaccurate estimates do not hide a lost signal', () async {
    await settle();
    await controller().startTrail('Gate');
    platform.emitFix(offset(), accuracy: 8);
    platform.emit(
      AvailabilityEvent(trailId: platform.trailId!, available: false),
    );
    expect(read().gpsTooWeak, isTrue);

    // Android keeps estimating after losing GPS; that isn't recovery.
    platform.emitFix(
      offset(),
      accuracy: 80,
      accepted: false,
      rejectReason: RejectReason.lowAccuracy,
    );
    expect(read().locationAvailable, isFalse);

    platform.emitFix(offset(north: 10), accuracy: 8);
    expect(read().locationAvailable, isTrue);
    expect(read().gpsTooWeak, isFalse);
  });

  test('a rejected jump is not shown as the position', () async {
    await settle();
    await controller().startTrail('Gate');
    platform.emitFix(offset(), accuracy: 8);
    platform.emitFix(
      offset(north: 400),
      accepted: false,
      rejectReason: RejectReason.jump,
    );
    expect(read().displayFix!.sequence, 1);
    expect(read().displayFixIsApproximate, isFalse);
  });

  test('guides the user back and detects arrival', () async {
    await settle();
    await controller().startTrail('Gate');
    for (var m = 0; m <= 100; m += 10) {
      platform.emitFix(offset(north: m.toDouble()));
    }

    await controller().turnBack();
    var state = read();
    expect(state.phase, TrailPhase.returning);
    expect(state.trail!.returnFromSequence, 11);
    expect(state.progress, isNotNull);
    expect(state.progress!.remainingMeters, closeTo(100, 0.1));

    platform.emitFix(offset(north: 50));
    state = read();
    expect(state.outbound, hasLength(11));
    expect(state.returnPath, hasLength(1));
    expect(state.progress!.remainingMeters, closeTo(50, 0.1));

    platform.emitFix(offset(north: 5));
    expect(read().progress!.arrived, isTrue);

    await controller().endTrail();
    expect(read().phase, TrailPhase.completed);

    controller().dismissCompleted();
    expect(read().phase, TrailPhase.idle);
  });

  test('keep exploring leaves navigation and keeps recording', () async {
    await settle();
    await controller().startTrail('Gate');
    platform.emitFix(offset());
    platform.emitFix(offset(north: 30));
    await controller().turnBack();
    expect(read().phase, TrailPhase.returning);

    await controller().keepExploring();
    expect(read().phase, TrailPhase.recording);
    expect(read().progress, isNull);
    expect(read().returnPath, isEmpty);
  });

  test('pause and resume', () async {
    await settle();
    await controller().startTrail('Gate');
    await controller().pause();
    expect(read().phase, TrailPhase.paused);
    await controller().resume();
    expect(read().phase, TrailPhase.recording);
  });

  test('asks for permission and explains a refusal', () async {
    platform.device = const DeviceStatus(
      permission: LocationPermissionState.denied,
      locationEnabled: true,
      notificationsEnabled: true,
    );
    platform.afterPermissionRequest = const DeviceStatus(
      permission: LocationPermissionState.permanentlyDenied,
      locationEnabled: true,
      notificationsEnabled: true,
    );
    await settle();
    await controller().startTrail('Gate');

    expect(platform.calls, contains('requestPermissions'));
    expect(platform.calls, isNot(contains('startTrail')));
    final state = read();
    expect(state.phase, TrailPhase.idle);
    expect(state.busy, isFalse);
    expect(state.message?.text, contains('Settings'));
    expect(state.device?.permission, LocationPermissionState.permanentlyDenied);
  });

  test('refuses approximate location', () async {
    platform.device = const DeviceStatus(
      permission: LocationPermissionState.approximate,
      locationEnabled: true,
      notificationsEnabled: true,
    );
    await settle();
    await controller().startTrail('Gate');
    expect(platform.calls, isNot(contains('startTrail')));
    expect(read().message?.text, contains('precise location'));
  });

  test('asks to turn on location when it is off', () async {
    platform.device = const DeviceStatus(
      permission: LocationPermissionState.granted,
      locationEnabled: false,
      notificationsEnabled: true,
    );
    await settle();
    await controller().startTrail('Gate');
    expect(platform.calls, isNot(contains('startTrail')));
    expect(read().message?.text, contains('Turn on location'));
  });

  test('restores an active trail after the app restarts', () async {
    platform.seedActiveTrail(
      points: [offset(), offset(north: 15), offset(north: 30)],
    );
    await settle();
    final state = read();
    expect(state.phase, TrailPhase.recording);
    expect(state.outbound, hasLength(3));
    expect(state.trail!.distanceMeters, closeTo(30, 0.05));
    expect(platform.calls, contains('ensureTracking'));
  });

  test('reloads when fixes were missed', () async {
    await settle();
    await controller().startTrail('Gate');
    platform.emitFix(offset());
    platform.recordSilently(offset(north: 10));
    platform.emitFix(offset(north: 20)); // Sequence 3 after 1: a gap.
    await settle();

    final state = read();
    expect(state.outbound.map((p) => p.sequence), [1, 2, 3]);
    expect(state.trail!.lastSequence, 3);
  });

  test('ignores duplicate fixes', () async {
    await settle();
    await controller().startTrail('Gate');
    final point = platform.emitFix(offset());
    platform.emit(
      FixEvent(trailId: platform.trailId!, point: point, distanceMeters: 0),
    );
    expect(read().outbound, hasLength(1));
  });

  test('reports engine errors as messages', () async {
    await settle();
    expect(read().phase, TrailPhase.idle);
    // The engine already has an active trail the UI doesn't know about.
    platform.seedActiveTrail(points: [offset()]);

    await controller().startTrail('Second');
    final state = read();
    expect(state.phase, TrailPhase.idle);
    expect(state.busy, isFalse);
    expect(state.message?.text, 'Already recording');
  });

  test('a fix for an unknown trail while idle triggers a reload', () async {
    await settle();
    platform.seedActiveTrail(points: [offset()]);
    platform.emitFix(offset(north: 10));
    await settle();
    expect(read().phase, TrailPhase.recording);
    expect(read().outbound, hasLength(2));
  });

  group('landmarks', () {
    TrailPoint? landmarkFix({Duration after = Duration.zero}) =>
        read().landmarkFixAt(DateTime.now().add(after));

    test('are added at the latest fix, even a rough one', () async {
      await settle();
      await controller().startTrail('Gate');
      platform.emitFix(offset(), accuracy: 8);
      final fix = landmarkFix()!;
      expect(fix.sequence, 1);

      await controller().addLandmark(fix, '  Blue gate  ');
      var state = read();
      expect(platform.calls, contains('addLandmark'));
      expect(state.busy, isFalse);
      expect(state.message?.text, 'Landmark added.');
      expect(state.landmarks, hasLength(1));
      expect(state.landmarks.single.label, 'Blue gate');
      expect(state.landmarks.single.position, offset());
      expect(state.landmarks.single.isRough, isFalse);

      // Under a roof: too inaccurate to record, but still a rough position.
      platform.emitFix(
        offset(north: 30),
        accuracy: 60,
        accepted: false,
        rejectReason: RejectReason.lowAccuracy,
      );
      final rough = landmarkFix()!;
      expect(rough.sequence, 2);
      await controller().addLandmark(rough, '');
      state = read();
      expect(state.landmarks, hasLength(2));
      expect(state.landmarks.last.label, 'Landmark 2');
      expect(state.landmarks.last.isRough, isTrue);
      expect(state.landmarks.last.accuracy, 60);
    });

    test('need a recent usable fix while recording', () async {
      await settle();
      await controller().startTrail('Gate');
      expect(landmarkFix(), isNull);

      platform.emitFix(offset(), accuracy: 8);
      expect(landmarkFix(), isNotNull);
      // No fix for over 30 seconds: the position may be out of date.
      expect(landmarkFix(after: const Duration(seconds: 31)), isNull);

      platform.emitFix(
        offset(north: 400),
        accepted: false,
        rejectReason: RejectReason.jump,
      );
      expect(landmarkFix(), isNull);

      platform.emitFix(offset(north: 10), accuracy: 8);
      expect(landmarkFix(), isNotNull);
      await controller().pause();
      expect(landmarkFix(), isNull);
    });

    test('are not placed at a fix from before a reload', () async {
      await settle();
      await controller().startTrail('Gate');
      platform.emitFix(offset());
      platform.recordSilently(offset(north: 10));
      await controller().refresh();
      expect(read().trail!.lastSequence, 2);
      expect(landmarkFix(), isNull);

      platform.emitFix(offset(north: 20));
      expect(landmarkFix()!.sequence, 3);
    });

    test('can be deleted', () async {
      await settle();
      await controller().startTrail('Gate');
      platform.emitFix(offset());
      await controller().addLandmark(landmarkFix()!, 'Blue gate');
      final id = read().landmarks.single.id;

      await controller().deleteLandmark(id);
      expect(platform.calls, contains('deleteLandmark'));
      expect(read().landmarks, isEmpty);
      expect(read().message?.text, 'Landmark deleted.');
    });

    test('are loaded with an active trail', () async {
      await settle();
      expect(read().phase, TrailPhase.idle);
      // The engine has a trail with a landmark, e.g. after an app restart.
      platform.seedActiveTrail(points: [offset(), offset(north: 20)]);
      await platform.addLandmark(
        'seeded',
        note: 'Blue gate',
        position: offset(north: 20),
      );
      await controller().refresh();
      expect(read().phase, TrailPhase.recording);
      expect(read().landmarks.single.label, 'Blue gate');
    });

    test('are pointed out on the way back', () async {
      await settle();
      await controller().startTrail('Gate');
      for (var m = 0; m <= 80; m += 10) {
        platform.emitFix(offset(north: m.toDouble()));
      }
      await controller().addLandmark(landmarkFix()!, 'Blue gate');
      platform.emitFix(offset(north: 90));
      platform.emitFix(offset(north: 100));
      expect(read().upcomingLandmark, isNull); // Not returning yet.

      await controller().turnBack();
      var state = read();
      expect(state.landmarksOnRoute, hasLength(1));
      expect(state.upcomingLandmark!.landmark.label, 'Blue gate');
      expect(state.upcomingLandmark!.aheadMeters, closeTo(20, 0.1));

      platform.emitFix(offset(north: 50));
      expect(read().upcomingLandmark, isNull); // Passed it.

      // A landmark added on the way back is where the user is.
      platform.emitFix(offset(north: 40));
      await controller().addLandmark(landmarkFix()!, 'Pharmacy');
      state = read();
      expect(state.landmarksOnRoute, hasLength(2));
      expect(state.upcomingLandmark!.landmark.label, 'Pharmacy');
      expect(state.upcomingLandmark!.isHere, isTrue);

      platform.emitFix(offset(north: 5));
      expect(read().progress!.arrived, isTrue);
      expect(read().upcomingLandmark, isNull);
    });

    test('are kept on the summary of an ended trail', () async {
      await settle();
      await controller().startTrail('Gate');
      platform.emitFix(offset());
      await controller().addLandmark(landmarkFix()!, 'Blue gate');
      await controller().endTrail();
      expect(read().phase, TrailPhase.completed);
      expect(read().landmarks.single.label, 'Blue gate');
      expect(landmarkFix(), isNull);
    });
  });
}
