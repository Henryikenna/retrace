import 'package:flutter/services.dart';

import '../geo/geo_point.dart';
import 'tracking_models.dart';

/// The recording engine. On Android it is a native foreground service that
/// owns the trail database; see `android/.../tracking/`.
abstract class TrackingPlatform {
  /// Live events from the engine. Single-subscription semantics are not
  /// guaranteed; listen once.
  Stream<TrackingEvent> get events;

  Future<DeviceStatus> getDeviceStatus();

  /// Asks for precise location (and notifications on Android 13+).
  Future<DeviceStatus> requestPermissions();

  Future<void> openLocationSettings();

  Future<void> openAppSettings();

  /// The trail that is recording or paused, if any.
  Future<Trail?> getActiveTrail();

  Future<Trail?> getTrail(String trailId);

  /// Points in recording order. Rejected fixes are only included when
  /// [acceptedOnly] is false.
  Future<List<TrailPoint>> getPoints(String trailId, {bool acceptedOnly = true});

  Future<Trail> startTrail(String name);

  Future<Trail> pauseTrail(String trailId);

  Future<Trail> resumeTrail(String trailId);

  /// Freezes the outbound route and keeps recording for navigation.
  Future<Trail> beginReturn(String trailId);

  Future<Trail> cancelReturn(String trailId);

  Future<Trail> stopTrail(String trailId);

  /// Restarts recording if the app was killed while a trail was recording.
  Future<Trail> ensureTracking(String trailId);

  /// Ended trails, newest first.
  Future<List<TrailSummary>> listCompletedTrails();

  /// Deletes an ended trail with its points and landmarks. Fails for a trail
  /// that is still active; does nothing if it is already gone.
  Future<void> deleteTrail(String trailId);

  /// The trail's landmarks, in the order they were added.
  Future<List<Landmark>> getLandmarks(String trailId);

  /// Marks a spot on an active trail. An empty [note] is stored as none.
  Future<Landmark> addLandmark(
    String trailId, {
    required String note,
    required GeoPoint position,
    double? accuracy,
  });

  Future<void> deleteLandmark(String trailId, String landmarkId);
}

class MethodChannelTrackingPlatform implements TrackingPlatform {
  static const _methods = MethodChannel('com.retrace.app/tracking');
  static const _eventChannel = EventChannel('com.retrace.app/tracking_events');

  // One native listener for the whole app.
  late final Stream<TrackingEvent> _events = _eventChannel
      .receiveBroadcastStream()
      .map((event) => TrackingEvent.fromMap(event as Map<Object?, Object?>))
      .where((event) => event != null)
      .cast<TrackingEvent>();

  @override
  Stream<TrackingEvent> get events => _events;

  @override
  Future<DeviceStatus> getDeviceStatus() async =>
      DeviceStatus.fromMap(await _invokeMap('getDeviceStatus'));

  @override
  Future<DeviceStatus> requestPermissions() async =>
      DeviceStatus.fromMap(await _invokeMap('requestPermissions'));

  @override
  Future<void> openLocationSettings() => _invoke<void>('openLocationSettings');

  @override
  Future<void> openAppSettings() => _invoke<void>('openAppSettings');

  @override
  Future<Trail?> getActiveTrail() async {
    final map = await _invoke<Map<Object?, Object?>>('getActiveTrail');
    return map == null ? null : Trail.fromMap(map);
  }

  @override
  Future<Trail?> getTrail(String trailId) async {
    final map = await _invoke<Map<Object?, Object?>>('getTrail', {
      'trailId': trailId,
    });
    return map == null ? null : Trail.fromMap(map);
  }

  @override
  Future<List<TrailPoint>> getPoints(
    String trailId, {
    bool acceptedOnly = true,
  }) async {
    final list = await _invoke<List<Object?>>('getPoints', {
      'trailId': trailId,
      'acceptedOnly': acceptedOnly,
    });
    return [
      for (final item in list ?? const <Object?>[])
        TrailPoint.fromMap(item! as Map<Object?, Object?>),
    ];
  }

  @override
  Future<Trail> startTrail(String name) => _trailCall('startTrail', {
    'name': name,
  });

  @override
  Future<Trail> pauseTrail(String trailId) =>
      _trailCall('pauseTrail', {'trailId': trailId});

  @override
  Future<Trail> resumeTrail(String trailId) =>
      _trailCall('resumeTrail', {'trailId': trailId});

  @override
  Future<Trail> beginReturn(String trailId) =>
      _trailCall('beginReturn', {'trailId': trailId});

  @override
  Future<Trail> cancelReturn(String trailId) =>
      _trailCall('cancelReturn', {'trailId': trailId});

  @override
  Future<Trail> stopTrail(String trailId) =>
      _trailCall('stopTrail', {'trailId': trailId});

  @override
  Future<Trail> ensureTracking(String trailId) =>
      _trailCall('ensureTracking', {'trailId': trailId});

  @override
  Future<List<TrailSummary>> listCompletedTrails() async {
    final list = await _invoke<List<Object?>>('listCompletedTrails');
    return [
      for (final item in list ?? const <Object?>[])
        TrailSummary.fromMap(item! as Map<Object?, Object?>),
    ];
  }

  @override
  Future<void> deleteTrail(String trailId) =>
      _invoke<void>('deleteTrail', {'trailId': trailId});

  @override
  Future<List<Landmark>> getLandmarks(String trailId) async {
    final list = await _invoke<List<Object?>>('getLandmarks', {
      'trailId': trailId,
    });
    return [
      for (final item in list ?? const <Object?>[])
        Landmark.fromMap(item! as Map<Object?, Object?>),
    ];
  }

  @override
  Future<Landmark> addLandmark(
    String trailId, {
    required String note,
    required GeoPoint position,
    double? accuracy,
  }) async => Landmark.fromMap(
    await _invokeMap('addLandmark', {
      'trailId': trailId,
      'note': note,
      'latitude': position.latitude,
      'longitude': position.longitude,
      'accuracy': accuracy,
    }),
  );

  @override
  Future<void> deleteLandmark(String trailId, String landmarkId) =>
      _invoke<void>('deleteLandmark', {
        'trailId': trailId,
        'landmarkId': landmarkId,
      });

  Future<Trail> _trailCall(String method, Map<String, Object?> arguments) async =>
      Trail.fromMap(await _invokeMap(method, arguments));

  Future<Map<Object?, Object?>> _invokeMap(
    String method, [
    Map<String, Object?>? arguments,
  ]) async {
    final map = await _invoke<Map<Object?, Object?>>(method, arguments);
    if (map == null) {
      throw TrackingException('internal', '$method returned no data.');
    }
    return map;
  }

  Future<T?> _invoke<T>(String method, [Map<String, Object?>? arguments]) async {
    try {
      return await _methods.invokeMethod<T>(method, arguments);
    } on PlatformException catch (e) {
      throw TrackingException(e.code, e.message ?? 'Something went wrong.');
    } on MissingPluginException {
      throw const TrackingException(
        'unsupported',
        'Trail recording is only available on Android.',
      );
    }
  }
}
