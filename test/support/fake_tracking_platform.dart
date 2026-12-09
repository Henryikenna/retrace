import 'dart:async';
import 'dart:math' as math;

import 'package:retrace/core/geo/geo_point.dart';
import 'package:retrace/core/location/tracking_models.dart';
import 'package:retrace/core/location/tracking_platform.dart';

/// Base coordinate for tests (Lagos).
const baseLatitude = 6.5;
const baseLongitude = 3.35;

/// A point [north] and [east] metres from the base coordinate.
GeoPoint offset({double north = 0, double east = 0}) {
  final cosLat = math.cos(baseLatitude * math.pi / 180);
  return GeoPoint(
    baseLatitude + north / metersPerDegree,
    baseLongitude + east / (metersPerDegree * cosLat),
  );
}

/// In-memory stand-in for the native recording engine.
class FakeTrackingPlatform implements TrackingPlatform {
  final _events = StreamController<TrackingEvent>.broadcast(sync: true);
  final calls = <String>[];

  DeviceStatus device = const DeviceStatus(
    permission: LocationPermissionState.granted,
    locationEnabled: true,
    notificationsEnabled: true,
  );

  /// What [requestPermissions] returns; defaults to [device].
  DeviceStatus? afterPermissionRequest;

  _FakeTrail? _trail;
  int _nextId = 1;

  String? get trailId => _trail?.id;

  /// Seeds an active trail, as if the app had been killed while recording.
  void seedActiveTrail({
    required List<GeoPoint> points,
    TrailStatus status = TrailStatus.recording,
  }) {
    _trail = _FakeTrail('seeded', 'Seeded', status);
    for (final point in points) {
      _record(point, accuracy: 5, accepted: true, rejectReason: null);
    }
  }

  /// Records a fix and pushes it to listeners, like the native service.
  TrailPoint emitFix(
    GeoPoint position, {
    double accuracy = 5,
    bool accepted = true,
    String? rejectReason,
  }) {
    final trail = _trail!;
    final point = _record(
      position,
      accuracy: accuracy,
      accepted: accepted,
      rejectReason: accepted ? null : rejectReason ?? RejectReason.tooClose,
    );
    _events.add(
      FixEvent(
        trailId: trail.id,
        point: point,
        distanceMeters: trail.distance,
      ),
    );
    return point;
  }

  /// Records a fix without telling listeners (simulates a missed event).
  void recordSilently(GeoPoint position) =>
      _record(position, accuracy: 5, accepted: true, rejectReason: null);

  void emit(TrackingEvent event) => _events.add(event);

  Future<void> close() => _events.close();

  TrailPoint _record(
    GeoPoint position, {
    required double accuracy,
    required bool accepted,
    required String? rejectReason,
  }) {
    final trail = _trail!;
    final point = TrailPoint(
      id: 'p${trail.points.length + 1}',
      sequence: trail.points.length + 1,
      latitude: position.latitude,
      longitude: position.longitude,
      accuracy: accuracy,
      recordedAt: DateTime(2026, 12, 8, 12).add(
        Duration(seconds: 5 * trail.points.length),
      ),
      accepted: accepted,
      rejectReason: rejectReason,
    );
    if (accepted) {
      final previous = trail.points.where((p) => p.accepted).lastOrNull;
      if (previous != null) {
        trail.distance += distanceMeters(previous.position, position);
      }
      trail.start ??= position;
    }
    trail.points.add(point);
    return point;
  }

  Trail _snapshot(_FakeTrail trail) => Trail(
    id: trail.id,
    name: trail.name,
    status: trail.status,
    startedAt: DateTime(2026, 12, 8, 12),
    endedAt: trail.status == TrailStatus.completed
        ? DateTime(2026, 12, 8, 12, 30)
        : null,
    startPoint: trail.start,
    distanceMeters: trail.distance,
    returnStartedAt: trail.returnFromSequence == null
        ? null
        : DateTime(2026, 12, 8, 12, 15),
    returnFromSequence: trail.returnFromSequence,
    acceptedPointCount: trail.points.where((p) => p.accepted).length,
    rejectedPointCount: trail.points.where((p) => !p.accepted).length,
    lastSequence: trail.points.length,
  );

  _FakeTrail _require(String trailId) {
    final trail = _trail;
    if (trail == null || trail.id != trailId) {
      throw const TrackingException('trail_not_found', 'Not found');
    }
    return trail;
  }

  @override
  Stream<TrackingEvent> get events => _events.stream;

  @override
  Future<DeviceStatus> getDeviceStatus() async {
    calls.add('getDeviceStatus');
    return device;
  }

  @override
  Future<DeviceStatus> requestPermissions() async {
    calls.add('requestPermissions');
    return afterPermissionRequest ?? device;
  }

  @override
  Future<void> openLocationSettings() async => calls.add('openLocationSettings');

  @override
  Future<void> openAppSettings() async => calls.add('openAppSettings');

  @override
  Future<Trail?> getActiveTrail() async {
    calls.add('getActiveTrail');
    final trail = _trail;
    if (trail == null || trail.status == TrailStatus.completed) return null;
    return _snapshot(trail);
  }

  @override
  Future<Trail?> getTrail(String trailId) async {
    final trail = _trail;
    return trail == null || trail.id != trailId ? null : _snapshot(trail);
  }

  @override
  Future<List<TrailPoint>> getPoints(
    String trailId, {
    bool acceptedOnly = true,
  }) async {
    calls.add('getPoints');
    final trail = _require(trailId);
    return [
      for (final point in trail.points)
        if (!acceptedOnly || point.accepted) point,
    ];
  }

  @override
  Future<Trail> startTrail(String name) async {
    calls.add('startTrail');
    final active = _trail;
    if (active != null && active.status != TrailStatus.completed) {
      throw const TrackingException('trail_active', 'Already recording');
    }
    final trail = _FakeTrail(
      't${_nextId++}',
      name.isEmpty ? 'Starting point' : name,
      TrailStatus.recording,
    );
    _trail = trail;
    return _snapshot(trail);
  }

  @override
  Future<Trail> pauseTrail(String trailId) async {
    calls.add('pauseTrail');
    return _snapshot(_require(trailId)..status = TrailStatus.paused);
  }

  @override
  Future<Trail> resumeTrail(String trailId) async {
    calls.add('resumeTrail');
    return _snapshot(_require(trailId)..status = TrailStatus.recording);
  }

  @override
  Future<Trail> beginReturn(String trailId) async {
    calls.add('beginReturn');
    final trail = _require(trailId)..status = TrailStatus.recording;
    trail.returnFromSequence ??= trail.points.length;
    return _snapshot(trail);
  }

  @override
  Future<Trail> cancelReturn(String trailId) async {
    calls.add('cancelReturn');
    return _snapshot(_require(trailId)..returnFromSequence = null);
  }

  @override
  Future<Trail> stopTrail(String trailId) async {
    calls.add('stopTrail');
    return _snapshot(_require(trailId)..status = TrailStatus.completed);
  }

  @override
  Future<Trail> ensureTracking(String trailId) async {
    calls.add('ensureTracking');
    return _snapshot(_require(trailId));
  }

  @override
  Future<List<Landmark>> getLandmarks(String trailId) async {
    calls.add('getLandmarks');
    return List.of(_require(trailId).landmarks);
  }

  @override
  Future<Landmark> addLandmark(
    String trailId, {
    required String note,
    required GeoPoint position,
    double? accuracy,
  }) async {
    calls.add('addLandmark');
    final trail = _requireActive(trailId);
    final number = trail.landmarks.fold(0, (n, l) => math.max(n, l.number)) + 1;
    final landmark = Landmark(
      id: 'l${_nextId++}',
      trailId: trailId,
      number: number,
      note: note.trim().isEmpty ? null : note.trim(),
      latitude: position.latitude,
      longitude: position.longitude,
      accuracy: accuracy,
      createdAt: DateTime(2026, 12, 8, 12, 10),
    );
    trail.landmarks.add(landmark);
    return landmark;
  }

  @override
  Future<void> deleteLandmark(String trailId, String landmarkId) async {
    calls.add('deleteLandmark');
    _requireActive(trailId).landmarks.removeWhere((l) => l.id == landmarkId);
  }

  _FakeTrail _requireActive(String trailId) {
    final trail = _require(trailId);
    if (trail.status == TrailStatus.completed) {
      throw const TrackingException('trail_completed', 'Already ended');
    }
    return trail;
  }
}

class _FakeTrail {
  _FakeTrail(this.id, this.name, this.status);

  final String id;
  final String name;
  TrailStatus status;
  GeoPoint? start;
  double distance = 0;
  int? returnFromSequence;
  final points = <TrailPoint>[];
  final landmarks = <Landmark>[];
}
