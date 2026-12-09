import 'package:flutter_test/flutter_test.dart';
import 'package:retrace/core/geo/geo_point.dart';
import 'package:retrace/core/utils/formatters.dart';

import '../support/fake_tracking_platform.dart';

void main() {
  group('distanceMeters', () {
    test('is zero for the same point', () {
      expect(distanceMeters(offset(), offset()), 0);
    });

    test('measures north-south and east-west offsets', () {
      expect(distanceMeters(offset(), offset(north: 100)), closeTo(100, 0.01));
      expect(distanceMeters(offset(), offset(east: 100)), closeTo(100, 0.1));
    });

    test('0.01° of latitude is about 1112 m', () {
      expect(
        distanceMeters(const GeoPoint(0, 0), const GeoPoint(0.01, 0)),
        closeTo(1111.95, 0.01),
      );
    });
  });

  group('bearingDegrees', () {
    test('points the right way', () {
      expect(bearingDegrees(offset(), offset(north: 50)), closeTo(0, 0.01));
      expect(bearingDegrees(offset(), offset(east: 50)), closeTo(90, 0.01));
      expect(bearingDegrees(offset(), offset(north: -50)), closeTo(180, 0.01));
      expect(bearingDegrees(offset(), offset(east: -50)), closeTo(270, 0.01));
    });
  });

  group('projectOntoSegment', () {
    test('finds the perpendicular foot inside the segment', () {
      final result = projectOntoSegment(
        offset(north: 50, east: 20),
        offset(),
        offset(north: 100),
      );
      expect(result.distanceMeters, closeTo(20, 0.05));
      expect(result.fraction, closeTo(0.5, 0.001));
      expect(distanceMeters(result.point, offset(north: 50)), closeTo(0, 0.05));
    });

    test('clamps to the nearest end', () {
      final result = projectOntoSegment(
        offset(north: -30),
        offset(),
        offset(north: 100),
      );
      expect(result.fraction, 0);
      expect(result.distanceMeters, closeTo(30, 0.05));
    });

    test('handles a zero-length segment', () {
      final result = projectOntoSegment(offset(east: 10), offset(), offset());
      expect(result.fraction, 0);
      expect(result.distanceMeters, closeTo(10, 0.05));
    });
  });

  group('formatters', () {
    test('formatDistance', () {
      expect(formatDistance(0), '0 m');
      expect(formatDistance(45.4), '45 m');
      expect(formatDistance(999.4), '999 m');
      expect(formatDistance(999.6), '1.0 km');
      expect(formatDistance(1234), '1.2 km');
      expect(formatDistance(double.nan), '0 m');
    });

    test('formatDuration', () {
      expect(formatDuration(const Duration(seconds: 45)), '0:45');
      expect(formatDuration(const Duration(minutes: 12, seconds: 5)), '12:05');
      expect(
        formatDuration(const Duration(hours: 1, minutes: 2, seconds: 5)),
        '1:02:05',
      );
      expect(formatDuration(const Duration(seconds: -3)), '0:00');
    });

    test('formatDay', () {
      final now = DateTime(2026, 12, 9, 15);
      expect(formatDay(DateTime(2026, 12, 9, 10, 56), now: now), 'Wed 9 Dec');
      expect(formatDay(DateTime(2026, 1, 4), now: now), 'Sun 4 Jan');
      expect(formatDay(DateTime(2025, 12, 31), now: now), 'Wed 31 Dec 2025');
    });

    test('compassDirection', () {
      expect(compassDirection(0), 'N');
      expect(compassDirection(22), 'N');
      expect(compassDirection(23), 'NE');
      expect(compassDirection(90), 'E');
      expect(compassDirection(200), 'S');
      expect(compassDirection(359), 'N');
      expect(compassDirection(-90), 'W');
    });
  });
}
