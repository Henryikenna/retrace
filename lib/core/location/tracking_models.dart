import '../geo/geo_point.dart';

/// Fixes less accurate than this are not recorded. Mirrors
/// `PointFilter.Config.maxAccuracyMeters` on Android.
const recordingAccuracyLimitMeters = 25.0;

/// Why the recording engine rejected a fix. Mirrors `PointFilter` on Android.
abstract final class RejectReason {
  static const noAccuracy = 'no_accuracy';
  static const lowAccuracy = 'low_accuracy';
  static const outOfOrder = 'out_of_order';
  static const tooClose = 'too_close';
  static const jump = 'jump';
  static const stale = 'stale';
}

/// One location fix recorded for a trail.
class TrailPoint {
  const TrailPoint({
    required this.id,
    required this.sequence,
    required this.latitude,
    required this.longitude,
    required this.recordedAt,
    required this.accepted,
    this.accuracy,
    this.speed,
    this.bearing,
    this.rejectReason,
  });

  factory TrailPoint.fromMap(Map<Object?, Object?> map) => TrailPoint(
    id: map['id']! as String,
    sequence: map['sequence']! as int,
    latitude: (map['latitude']! as num).toDouble(),
    longitude: (map['longitude']! as num).toDouble(),
    accuracy: (map['accuracy'] as num?)?.toDouble(),
    speed: (map['speed'] as num?)?.toDouble(),
    bearing: (map['bearing'] as num?)?.toDouble(),
    recordedAt: DateTime.fromMillisecondsSinceEpoch(map['recordedAt']! as int),
    accepted: map['accepted']! as bool,
    rejectReason: map['rejectReason'] as String?,
  );

  final String id;

  /// Increases by one for every fix of a trail, accepted or not.
  final int sequence;
  final double latitude;
  final double longitude;

  /// Horizontal accuracy radius in metres.
  final double? accuracy;
  final double? speed;
  final double? bearing;
  final DateTime recordedAt;

  /// Whether the fix is part of the trail. Rejected fixes are kept for
  /// diagnostics only.
  final bool accepted;
  final String? rejectReason;

  GeoPoint get position => GeoPoint(latitude, longitude);

  /// Whether the fix is a trustworthy current position, even if it was too
  /// close to the previous one to extend the trail.
  bool get isReliablePosition =>
      accepted || rejectReason == RejectReason.tooClose;
}

enum TrailStatus { recording, paused, completed }

class Trail {
  const Trail({
    required this.id,
    required this.name,
    required this.status,
    required this.startedAt,
    required this.distanceMeters,
    required this.acceptedPointCount,
    required this.rejectedPointCount,
    required this.lastSequence,
    this.endedAt,
    this.startPoint,
    this.returnStartedAt,
    this.returnFromSequence,
  });

  factory Trail.fromMap(Map<Object?, Object?> map) {
    final startLatitude = (map['startLatitude'] as num?)?.toDouble();
    final startLongitude = (map['startLongitude'] as num?)?.toDouble();
    return Trail(
      id: map['id']! as String,
      name: map['name']! as String,
      status: TrailStatus.values.byName(map['status']! as String),
      startedAt: DateTime.fromMillisecondsSinceEpoch(map['startedAt']! as int),
      endedAt: _dateOrNull(map['endedAt']),
      startPoint: startLatitude == null || startLongitude == null
          ? null
          : GeoPoint(startLatitude, startLongitude),
      distanceMeters: (map['distanceMeters']! as num).toDouble(),
      returnStartedAt: _dateOrNull(map['returnStartedAt']),
      returnFromSequence: map['returnFromSequence'] as int?,
      acceptedPointCount: map['acceptedPointCount']! as int,
      rejectedPointCount: map['rejectedPointCount']! as int,
      lastSequence: map['lastSequence']! as int,
    );
  }

  final String id;
  final String name;
  final TrailStatus status;
  final DateTime startedAt;
  final DateTime? endedAt;

  /// The first accepted fix. Null until the GPS has produced one.
  final GeoPoint? startPoint;
  final double distanceMeters;

  /// Set while the user is being guided back.
  final DateTime? returnStartedAt;

  /// Points up to and including this sequence are the outbound route.
  final int? returnFromSequence;
  final int acceptedPointCount;
  final int rejectedPointCount;
  final int lastSequence;

  bool get isReturning => returnFromSequence != null;

  /// Whether [sequence] was recorded before the user turned back.
  bool isOutbound(int sequence) =>
      returnFromSequence == null || sequence <= returnFromSequence!;

  /// Applies a new fix reported by the recording engine.
  Trail withFix(TrailPoint point, double totalDistanceMeters) => Trail(
    id: id,
    name: name,
    status: status,
    startedAt: startedAt,
    endedAt: endedAt,
    startPoint: startPoint ?? (point.accepted ? point.position : null),
    distanceMeters: totalDistanceMeters,
    returnStartedAt: returnStartedAt,
    returnFromSequence: returnFromSequence,
    acceptedPointCount: acceptedPointCount + (point.accepted ? 1 : 0),
    rejectedPointCount: rejectedPointCount + (point.accepted ? 0 : 1),
    lastSequence: point.sequence,
  );

  static DateTime? _dateOrNull(Object? value) =>
      value == null ? null : DateTime.fromMillisecondsSinceEpoch(value as int);
}

/// An ended trail, as listed in the trail history.
class TrailSummary {
  const TrailSummary({required this.trail, required this.landmarkCount});

  factory TrailSummary.fromMap(Map<Object?, Object?> map) => TrailSummary(
    trail: Trail.fromMap(map),
    landmarkCount: map['landmarkCount']! as int,
  );

  final Trail trail;
  final int landmarkCount;
}

/// Longest landmark note the app lets the user type, so it fits on the map.
const landmarkNoteMaxLength = 40;

/// A spot the user marked on a trail, such as "Blue gate".
class Landmark {
  const Landmark({
    required this.id,
    required this.trailId,
    required this.number,
    required this.latitude,
    required this.longitude,
    required this.createdAt,
    this.note,
    this.accuracy,
  });

  factory Landmark.fromMap(Map<Object?, Object?> map) => Landmark(
    id: map['id']! as String,
    trailId: map['trailId']! as String,
    number: map['number']! as int,
    note: map['note'] as String?,
    latitude: (map['latitude']! as num).toDouble(),
    longitude: (map['longitude']! as num).toDouble(),
    accuracy: (map['accuracy'] as num?)?.toDouble(),
    createdAt: DateTime.fromMillisecondsSinceEpoch(map['createdAt']! as int),
  );

  final String id;
  final String trailId;

  /// 1, 2, 3… in the order the trail's landmarks were added.
  final int number;

  /// What the user typed, or null if they left it empty.
  final String? note;
  final double latitude;
  final double longitude;

  /// Accuracy radius in metres of the fix the landmark was placed at.
  final double? accuracy;
  final DateTime createdAt;

  GeoPoint get position => GeoPoint(latitude, longitude);

  String get label {
    final text = note?.trim() ?? '';
    return text.isEmpty ? 'Landmark $number' : text;
  }

  /// Placed while GPS was too weak to record, so it may be well off.
  bool get isRough => (accuracy ?? 0) > recordingAccuracyLimitMeters;
}

enum LocationPermissionState { granted, approximate, denied, permanentlyDenied }

class DeviceStatus {
  const DeviceStatus({
    required this.permission,
    required this.locationEnabled,
    required this.notificationsEnabled,
  });

  factory DeviceStatus.fromMap(Map<Object?, Object?> map) => DeviceStatus(
    permission: LocationPermissionState.values.byName(
      map['permission']! as String,
    ),
    locationEnabled: map['locationEnabled']! as bool,
    notificationsEnabled: map['notificationsEnabled']! as bool,
  );

  final LocationPermissionState permission;
  final bool locationEnabled;
  final bool notificationsEnabled;
}

/// Events pushed by the recording engine while the app is listening.
sealed class TrackingEvent {
  const TrackingEvent();

  static TrackingEvent? fromMap(Map<Object?, Object?> map) {
    switch (map['type']) {
      case 'fix':
        return FixEvent(
          trailId: map['trailId']! as String,
          point: TrailPoint.fromMap(map['point']! as Map<Object?, Object?>),
          distanceMeters: (map['distanceMeters']! as num).toDouble(),
        );
      case 'availability':
        return AvailabilityEvent(
          trailId: map['trailId']! as String,
          available: map['available']! as bool,
        );
      case 'stopped':
        return TrackingStoppedEvent(reason: map['reason']! as String);
    }
    return null;
  }
}

/// A new fix was stored.
class FixEvent extends TrackingEvent {
  const FixEvent({
    required this.trailId,
    required this.point,
    required this.distanceMeters,
  });

  final String trailId;
  final TrailPoint point;

  /// The trail's total distance after this fix.
  final double distanceMeters;
}

/// The device gained or lost the ability to produce location fixes.
class AvailabilityEvent extends TrackingEvent {
  const AvailabilityEvent({required this.trailId, required this.available});

  final String trailId;
  final bool available;
}

/// Recording stopped without the user asking, e.g. permission was revoked.
class TrackingStoppedEvent extends TrackingEvent {
  const TrackingStoppedEvent({required this.reason});

  final String reason;
}

class TrackingException implements Exception {
  const TrackingException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => 'TrackingException($code): $message';
}
