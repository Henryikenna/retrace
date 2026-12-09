import 'package:flutter_test/flutter_test.dart';
import 'package:retrace/core/geo/geo_point.dart';
import 'package:retrace/core/location/tracking_models.dart';
import 'package:retrace/features/landmarks/domain/upcoming_landmark.dart';
import 'package:retrace/features/navigation/domain/return_navigator.dart';

import '../support/fake_tracking_platform.dart';

Landmark landmarkAt(GeoPoint position, int number, {String? note}) => Landmark(
  id: 'l$number',
  trailId: 't1',
  number: number,
  note: note,
  latitude: position.latitude,
  longitude: position.longitude,
  accuracy: 5,
  createdAt: DateTime(2026, 12, 9, 12),
);

void main() {
  // Outbound: walked 100 m north from the start in 10 m steps.
  final outbound = [
    for (var m = 0; m <= 100; m += 10) offset(north: m.toDouble()),
  ];

  test('orders landmarks by where they are passed on the way back', () {
    final navigator = ReturnNavigator(outbound);
    // Added on the way out: near the start first, then further along.
    final placed = placeLandmarks(navigator, [
      landmarkAt(offset(north: 20, east: 4), 1, note: 'Pharmacy'),
      landmarkAt(offset(north: 80), 2, note: 'Blue gate'),
    ]);
    expect(
      [for (final item in placed) item.landmark.label],
      ['Blue gate', 'Pharmacy'],
    );
    expect(placed.first.alongMeters, closeTo(20, 0.05));
    expect(placed.last.alongMeters, closeTo(80, 0.05));
  });

  test('points out the next landmark until it is passed', () {
    final navigator = ReturnNavigator(outbound);
    final placed = placeLandmarks(navigator, [
      landmarkAt(offset(north: 80), 1, note: 'Blue gate'),
      landmarkAt(offset(north: 20), 2),
    ]);

    var next = findUpcomingLandmark(placed, 0)!;
    expect(next.landmark.label, 'Blue gate');
    expect(next.aheadMeters, closeTo(20, 0.05));
    expect(next.isHere, isFalse);

    // Within 10 m before and after it, the user is at it.
    next = findUpcomingLandmark(placed, 12)!;
    expect(next.landmark.label, 'Blue gate');
    expect(next.isHere, isTrue);
    next = findUpcomingLandmark(placed, 29)!;
    expect(next.landmark.label, 'Blue gate');
    expect(next.aheadMeters, 0);
    expect(next.isHere, isTrue);

    // Passed by more than 10 m: on to the next one, which has no note.
    next = findUpcomingLandmark(placed, 31)!;
    expect(next.landmark.label, 'Landmark 2');
    expect(next.aheadMeters, closeTo(49, 0.05));

    expect(findUpcomingLandmark(placed, 95), isNull);
  });

  test('places nothing on a single-point route', () {
    final navigator = ReturnNavigator([offset()]);
    expect(placeLandmarks(navigator, [landmarkAt(offset(), 1)]), isEmpty);
  });

  test('labels and rough positions', () {
    final plain = landmarkAt(offset(), 3, note: '  ');
    expect(plain.label, 'Landmark 3');
    expect(plain.isRough, isFalse);

    final rough = Landmark(
      id: 'l9',
      trailId: 't1',
      number: 9,
      note: 'Fabric stall',
      latitude: 6.5,
      longitude: 3.35,
      accuracy: 60,
      createdAt: DateTime(2026, 12, 9, 12),
    );
    expect(rough.label, 'Fabric stall');
    expect(rough.isRough, isTrue);
  });
}
