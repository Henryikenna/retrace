import 'package:flutter_test/flutter_test.dart';
import 'package:retrace/core/geo/geo_point.dart';
import 'package:retrace/features/navigation/domain/return_navigator.dart';

import '../support/fake_tracking_platform.dart';

void main() {
  // Outbound: walked 100 m north from the start in 10 m steps.
  final outbound = [for (var m = 0; m <= 100; m += 10) offset(north: m.toDouble())];

  test('starts at the far end with the whole trail remaining', () {
    final navigator = ReturnNavigator(outbound);
    expect(navigator.totalMeters, closeTo(100, 0.01));
    expect(navigator.start, outbound.first);

    final progress = navigator.update(offset(north: 100), accuracy: 5);
    expect(progress.remainingMeters, closeTo(100, 0.05));
    expect(progress.completedFraction, closeTo(0, 0.001));
    expect(progress.offTrail, isFalse);
    expect(progress.arrived, isFalse);
    // Next target is the first trail point at least 10 m ahead.
    expect(distanceMeters(progress.target, offset(north: 90)), closeTo(0, 0.01));
    expect(progress.bearingToTargetDegrees, closeTo(180, 0.01));
  });

  test('tracks progress along the trail', () {
    final navigator = ReturnNavigator(outbound);
    navigator.update(offset(north: 100));
    final progress = navigator.update(offset(north: 45, east: 3), accuracy: 5);
    expect(progress.alongMeters, closeTo(55, 0.05));
    expect(progress.remainingMeters, closeTo(45, 0.05));
    expect(progress.distanceFromTrailMeters, closeTo(3, 0.05));
    expect(progress.completedFraction, closeTo(0.55, 0.001));
    expect(distanceMeters(progress.target, offset(north: 30)), closeTo(0, 0.01));
  });

  test('needs consecutive far fixes before reporting off-trail', () {
    final navigator = ReturnNavigator(outbound);
    navigator.update(offset(north: 60), accuracy: 5);

    final first = navigator.update(offset(north: 60, east: 50), accuracy: 5);
    expect(first.offTrail, isFalse);

    final second = navigator.update(offset(north: 60, east: 50), accuracy: 5);
    expect(second.offTrail, isTrue);
    expect(second.distanceFromTrailMeters, closeTo(50, 0.1));
    // Guides back to where they left the trail.
    expect(distanceMeters(second.target, offset(north: 60)), closeTo(0, 0.1));
    expect(second.bearingToTargetDegrees, closeTo(270, 0.1));
    expect(second.remainingMeters, closeTo(60 + 50, 0.2));

    final back = navigator.update(offset(north: 55), accuracy: 5);
    expect(back.offTrail, isFalse);
    expect(back.remainingMeters, closeTo(55, 0.05));
  });

  test('allows for poor GPS accuracy before flagging off-trail', () {
    final navigator = ReturnNavigator(outbound);
    // 30 m away, but with 25 m accuracy the threshold is 20 + 25 = 45 m.
    navigator.update(offset(north: 50, east: 30), accuracy: 25);
    final progress = navigator.update(offset(north: 50, east: 30), accuracy: 25);
    expect(progress.offTrail, isFalse);
  });

  test('does not jump ahead while off the trail', () {
    final navigator = ReturnNavigator(outbound);
    navigator.update(offset(north: 90));
    // Far to the side of a much later part of the trail.
    navigator.update(offset(north: 20, east: 40));
    final progress = navigator.update(offset(north: 20, east: 40));
    expect(progress.offTrail, isTrue);
    expect(progress.distanceFromTrailMeters, closeTo(40, 0.1));
    // Progress stays on the segment where the user left the trail (90→80 m)
    // instead of skipping ahead to the 20 m mark.
    expect(progress.completedFraction, closeTo(0.2, 0.001));
    expect(distanceMeters(progress.target, offset(north: 80)), closeTo(0, 0.1));
  });

  test('arrives near the start and stays arrived', () {
    final navigator = ReturnNavigator(outbound);
    navigator.update(offset(north: 30));
    final arrived = navigator.update(offset(north: 8), accuracy: 5);
    expect(arrived.arrived, isTrue);
    expect(arrived.completedFraction, 1);

    final jitter = navigator.update(offset(north: 30), accuracy: 5);
    expect(jitter.arrived, isTrue);
  });

  test('allows for GPS accuracy when detecting arrival', () {
    final navigator = ReturnNavigator(outbound);
    navigator.update(offset(north: 30), accuracy: 5);

    // 20 m away: outside 15 m, but within 15 + 6 = 21 m.
    final precise = navigator.update(offset(north: 20));
    expect(precise.arrived, isFalse);
    final allowed = navigator.update(offset(north: 20), accuracy: 6);
    expect(allowed.arrived, isTrue);
  });

  test('caps the accuracy allowance for arrival', () {
    final navigator = ReturnNavigator(outbound);
    // 50 m away with 100 m accuracy: the radius is 15 + 30 = 45 m at most.
    expect(navigator.update(offset(north: 50), accuracy: 100).arrived, isFalse);
    expect(navigator.update(offset(north: 44), accuracy: 100).arrived, isTrue);
  });

  test('works with a single recorded point', () {
    final navigator = ReturnNavigator([offset()]);
    final away = navigator.update(offset(east: 40));
    expect(away.remainingMeters, closeTo(40, 0.1));
    expect(away.arrived, isFalse);
    expect(away.bearingToTargetDegrees, closeTo(270, 0.1));

    expect(navigator.update(offset(east: 20)).arrived, isFalse);
    expect(navigator.update(offset(east: 20), accuracy: 6).arrived, isTrue);
  });

  test('takes the shortcut where the trail crosses itself', () {
    // North 50 m, east 25 m, south 25 m, then west 50 m: the last leg
    // crosses the first one at 25 m north.
    final loop = <GeoPoint>[
      offset(),
      offset(north: 50),
      offset(north: 50, east: 25),
      offset(north: 25, east: 25),
      offset(north: 25, east: -25),
    ];
    final navigator = ReturnNavigator(loop);
    expect(navigator.totalMeters, closeTo(150, 0.05));

    // Walking back from the far end and reaching the crossing point.
    navigator.update(offset(north: 25, east: -25));
    final progress = navigator.update(offset(north: 25));
    // Straight south from the crossing, not round the loop again.
    expect(progress.remainingMeters, closeTo(25, 0.05));
    expect(progress.bearingToTargetDegrees, closeTo(180, 0.1));
  });

  test('skips a dead end the user walked into and back out of', () {
    // Start → 40 m north → 30 m east into a dead end → back out → 40 m north.
    final trail = <GeoPoint>[
      offset(),
      offset(north: 40),
      offset(north: 40, east: 30),
      offset(north: 40),
      offset(north: 80),
    ];
    final navigator = ReturnNavigator(trail);
    navigator.update(offset(north: 80));
    final atJunction = navigator.update(offset(north: 40));
    expect(atJunction.remainingMeters, closeTo(40, 0.05));
  });

  test('locates points along the whole route back', () {
    final navigator = ReturnNavigator(outbound);
    // Progress doesn't limit where other points are placed.
    navigator.update(offset(north: 20));
    expect(navigator.alongMeters(offset(north: 100)), closeTo(0, 0.05));
    expect(navigator.alongMeters(offset(north: 70, east: 8)), closeTo(30, 0.05));
    expect(navigator.alongMeters(offset()), closeTo(100, 0.05));
    // Beyond the start, it is placed at the start.
    expect(navigator.alongMeters(offset(north: -30)), closeTo(100, 0.05));
  });

  test('locates a point at a crossing on the later pass', () {
    final loop = <GeoPoint>[
      offset(),
      offset(north: 50),
      offset(north: 50, east: 25),
      offset(north: 25, east: 25),
      offset(north: 25, east: -25),
    ];
    final navigator = ReturnNavigator(loop);
    // The crossing at 25 m north is passed after 25 m and again after 125 m
    // going back; it counts as the later one, like the route guidance.
    expect(navigator.alongMeters(offset(north: 25)), closeTo(125, 0.05));
  });

  test('locates everything at 0 on a single-point route', () {
    final navigator = ReturnNavigator([offset()]);
    expect(navigator.alongMeters(offset(east: 40)), 0);
    expect(navigator.update(offset(east: 40)).alongMeters, 0);
  });
}
