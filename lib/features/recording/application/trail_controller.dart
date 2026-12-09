import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/location/tracking_models.dart';
import '../../../core/location/tracking_platform.dart';
import '../../landmarks/domain/upcoming_landmark.dart';
import '../../navigation/domain/return_navigator.dart';

final trackingPlatformProvider = Provider<TrackingPlatform>(
  (ref) => MethodChannelTrackingPlatform(),
);

final trailControllerProvider = NotifierProvider<TrailController, TrailState>(
  TrailController.new,
);

enum TrailPhase { loading, idle, recording, paused, returning, completed }

/// A message to show the user once. Compared by identity, so the same text
/// can be shown again.
class UiMessage {
  UiMessage(this.text);

  final String text;
}

class TrailState {
  const TrailState({
    required this.phase,
    this.trail,
    this.outbound = const [],
    this.returnPath = const [],
    this.currentFix,
    this.latestFix,
    this.latestFixAt,
    this.locationAvailable = true,
    this.progress,
    this.landmarks = const [],
    this.landmarksOnRoute = const [],
    this.device,
    this.busy = false,
    this.message,
  });

  /// How old the latest fix may be for a landmark to be placed at it.
  static const landmarkFixMaxAge = Duration(seconds: 30);

  final TrailPhase phase;
  final Trail? trail;

  /// Accepted points recorded before the user turned back.
  final List<TrailPoint> outbound;

  /// Accepted points recorded while walking back.
  final List<TrailPoint> returnPath;

  /// The latest fix that is a trustworthy current position.
  final TrailPoint? currentFix;

  /// The latest fix of any kind, including ones too inaccurate to record.
  /// Unknown right after a reload until the next fix arrives.
  final TrailPoint? latestFix;

  /// When [latestFix] reached the app.
  final DateTime? latestFixAt;
  final bool locationAvailable;

  /// Set while returning, once a position is known.
  final ReturnProgress? progress;

  /// The trail's landmarks, in the order they were added.
  final List<Landmark> landmarks;

  /// While returning: [landmarks] placed on the route back, in the order
  /// they will be passed.
  final List<LandmarkOnRoute> landmarksOnRoute;
  final DeviceStatus? device;

  /// A command is in flight; buttons are disabled.
  final bool busy;
  final UiMessage? message;

  /// Turning back needs a starting point to go back to.
  bool get canTurnBack => trail?.startPoint != null && outbound.isNotEmpty;

  /// The latest fix, if it is only too inaccurate to record. Such a fix still
  /// shows roughly where the user is.
  TrailPoint? get _approximateFix {
    final latest = latestFix;
    if (latest == null || latest.rejectReason != RejectReason.lowAccuracy) {
      return null;
    }
    if (currentFix != null && currentFix!.sequence > latest.sequence) {
      return null;
    }
    return latest;
  }

  /// The position to show on the map: the latest fix when it is usable or
  /// merely inaccurate, otherwise the last trustworthy one.
  TrailPoint? get displayFix => _approximateFix ?? currentFix;

  /// Whether [displayFix] is only a rough position.
  bool get displayFixIsApproximate => _approximateFix != null;

  /// GPS is too weak to record: the latest fix was too inaccurate, or the
  /// device reports that no location is available.
  bool get gpsTooWeak => _approximateFix != null || !locationAvailable;

  /// Accuracy of the latest fix of any kind, for the GPS indicator.
  double? get latestAccuracy => latestFix?.accuracy ?? currentFix?.accuracy;

  /// Where a landmark added at [now] goes: the latest fix, even one too
  /// inaccurate to record, while recording is running. Null when there is no
  /// recent fix to place it at.
  TrailPoint? landmarkFixAt(DateTime now) {
    final trail = this.trail;
    final latest = latestFix;
    final receivedAt = latestFixAt;
    if (trail == null ||
        trail.status != TrailStatus.recording ||
        latest == null ||
        receivedAt == null) {
      return null;
    }
    // After a reload, newer fixes may exist than the one received live.
    if (latest.sequence != trail.lastSequence) return null;
    if (now.difference(receivedAt) > landmarkFixMaxAge) return null;
    if (latest.isReliablePosition ||
        latest.rejectReason == RejectReason.lowAccuracy) {
      return latest;
    }
    return null;
  }

  /// While returning, the next landmark on the way back.
  UpcomingLandmark? get upcomingLandmark {
    final progress = this.progress;
    if (progress == null || progress.arrived) return null;
    return findUpcomingLandmark(landmarksOnRoute, progress.alongMeters);
  }

  TrailState copyWith({
    TrailPhase? phase,
    Trail? trail,
    List<TrailPoint>? outbound,
    List<TrailPoint>? returnPath,
    TrailPoint? currentFix,
    TrailPoint? latestFix,
    DateTime? latestFixAt,
    bool? locationAvailable,
    ReturnProgress? progress,
    List<Landmark>? landmarks,
    List<LandmarkOnRoute>? landmarksOnRoute,
    DeviceStatus? device,
    bool? busy,
    UiMessage? message,
  }) => TrailState(
    phase: phase ?? this.phase,
    trail: trail ?? this.trail,
    outbound: outbound ?? this.outbound,
    returnPath: returnPath ?? this.returnPath,
    currentFix: currentFix ?? this.currentFix,
    latestFix: latestFix ?? this.latestFix,
    latestFixAt: latestFixAt ?? this.latestFixAt,
    locationAvailable: locationAvailable ?? this.locationAvailable,
    progress: progress ?? this.progress,
    landmarks: landmarks ?? this.landmarks,
    landmarksOnRoute: landmarksOnRoute ?? this.landmarksOnRoute,
    device: device ?? this.device,
    busy: busy ?? this.busy,
    message: message ?? this.message,
  );
}

/// Drives the trail screen: mirrors the native recording engine and runs
/// return navigation.
class TrailController extends Notifier<TrailState> {
  StreamSubscription<TrackingEvent>? _subscription;
  ReturnNavigator? _navigator;
  String? _navigatorKey;
  bool _refreshing = false;
  bool _refreshQueued = false;

  TrackingPlatform get _platform => ref.read(trackingPlatformProvider);

  @override
  TrailState build() {
    final platform = ref.watch(trackingPlatformProvider);
    _subscription = platform.events.listen(_onEvent, onError: (Object _) {});
    ref.onDispose(() {
      _subscription?.cancel();
      _subscription = null;
    });
    Future.microtask(refresh);
    return const TrailState(phase: TrailPhase.loading);
  }

  /// Reloads everything from the recording engine's database.
  Future<void> refresh() async {
    if (_refreshing) {
      _refreshQueued = true;
      return;
    }
    _refreshing = true;
    try {
      do {
        _refreshQueued = false;
        await _reload();
      } while (_refreshQueued && ref.mounted);
    } finally {
      _refreshing = false;
    }
  }

  /// The app came back to the foreground: events may have been missed.
  void onAppResumed() {
    // A command in flight applies a fresh snapshot when it finishes.
    if (!state.busy) refresh();
  }

  Future<void> startTrail(String name) async {
    if (state.busy) return;
    state = state.copyWith(busy: true);
    try {
      final device = await _ensureReadyToTrack();
      if (device == null) return;
      final trail = await _platform.startTrail(name.trim());
      if (!ref.mounted) return;
      _navigator = null;
      _navigatorKey = null;
      state = TrailState(
        phase: TrailPhase.recording,
        trail: trail,
        device: device,
      );
    } on TrackingException catch (e) {
      _fail(e);
    }
  }

  Future<void> pause() => _run(_platform.pauseTrail);

  Future<void> resume() => _run(_platform.resumeTrail, needsTracking: true);

  /// "Take me back": freeze the outbound route and start guiding.
  Future<void> turnBack() => _run(_platform.beginReturn, needsTracking: true);

  /// Leave return navigation and carry on recording the outbound trail.
  Future<void> keepExploring() => _run(_platform.cancelReturn);

  Future<void> endTrail() => _run(_platform.stopTrail);

  /// Marks a spot at [fix]: the position shown when the user tapped
  /// "Add landmark", even if they took a while to type the [note].
  Future<void> addLandmark(TrailPoint fix, String note) => _landmarkCall(
    (trailId) => _platform.addLandmark(
      trailId,
      note: note.trim(),
      position: fix.position,
      accuracy: fix.accuracy,
    ),
    done: 'Landmark added.',
  );

  Future<void> deleteLandmark(String landmarkId) => _landmarkCall(
    (trailId) => _platform.deleteLandmark(trailId, landmarkId),
    done: 'Landmark deleted.',
  );

  Future<void> _landmarkCall(
    Future<void> Function(String trailId) action, {
    required String done,
  }) async {
    final trail = state.trail;
    if (trail == null || state.busy) return;
    state = state.copyWith(busy: true);
    try {
      await action(trail.id);
      final landmarks = await _platform.getLandmarks(trail.id);
      if (!ref.mounted) return;
      state = state.trail?.id == trail.id
          ? state.copyWith(
              busy: false,
              landmarks: landmarks,
              landmarksOnRoute: _placeOnRoute(landmarks),
              message: UiMessage(done),
            )
          : state.copyWith(busy: false);
      // A reload that started before this change would restore the old list.
      if (_refreshing) _refreshQueued = true;
    } on TrackingException catch (e) {
      _fail(e);
    }
  }

  List<LandmarkOnRoute> _placeOnRoute(List<Landmark> landmarks) {
    final navigator = _navigator;
    return navigator == null ? const [] : placeLandmarks(navigator, landmarks);
  }

  /// Close the summary of a finished trail.
  void dismissCompleted() {
    if (state.phase != TrailPhase.completed) return;
    _navigator = null;
    _navigatorKey = null;
    state = TrailState(phase: TrailPhase.idle, device: state.device);
  }

  Future<void> openLocationSettings() => _guard(_platform.openLocationSettings);

  Future<void> openAppSettings() => _guard(_platform.openAppSettings);

  Future<void> _guard(Future<void> Function() action) async {
    try {
      await action();
    } on TrackingException catch (e) {
      _fail(e);
    }
  }

  Future<void> _run(
    Future<Trail> Function(String trailId) action, {
    bool needsTracking = false,
  }) async {
    final trail = state.trail;
    if (trail == null || state.busy) return;
    state = state.copyWith(busy: true);
    try {
      if (needsTracking && await _ensureReadyToTrack() == null) return;
      final updated = await action(trail.id);
      final points = await _platform.getPoints(updated.id);
      final landmarks = await _platform.getLandmarks(updated.id);
      if (!ref.mounted) return;
      _applySnapshot(updated, points, landmarks);
    } on TrackingException catch (e) {
      _fail(e);
    }
  }

  /// Makes sure precise location is granted and switched on, asking if
  /// needed. Returns null (after telling the user why) when it isn't.
  Future<DeviceStatus?> _ensureReadyToTrack() async {
    var device = await _platform.getDeviceStatus();
    if (device.permission != LocationPermissionState.granted) {
      device = await _platform.requestPermissions();
    }
    if (!ref.mounted) return null;
    final problem = switch (device.permission) {
      LocationPermissionState.granted =>
        device.locationEnabled ? null : 'Turn on location to record your trail.',
      LocationPermissionState.approximate =>
        'Retrace needs precise location. Approximate location is too rough to find your way back.',
      LocationPermissionState.denied =>
        'Retrace needs location access to record your trail.',
      LocationPermissionState.permanentlyDenied =>
        'Location access is turned off for Retrace. Allow it in Settings.',
    };
    if (problem != null) {
      state = state.copyWith(
        busy: false,
        device: device,
        message: UiMessage(problem),
      );
      return null;
    }
    return device;
  }

  void _fail(TrackingException e) {
    if (!ref.mounted) return;
    state = state.copyWith(
      phase: state.phase == TrailPhase.loading ? TrailPhase.idle : null,
      busy: false,
      message: UiMessage(e.message),
    );
  }

  Future<void> _reload() async {
    try {
      final device = await _platform.getDeviceStatus();
      var trail = await _platform.getActiveTrail();
      if (trail != null && trail.status == TrailStatus.recording) {
        trail = await _platform.ensureTracking(trail.id);
      }
      final points = trail == null
          ? const <TrailPoint>[]
          : await _platform.getPoints(trail.id);
      final landmarks = trail == null
          ? const <Landmark>[]
          : await _platform.getLandmarks(trail.id);
      if (!ref.mounted) return;

      if (trail == null) {
        if (state.phase == TrailPhase.completed) {
          // Keep the finished trail's summary until the user closes it.
          state = state.copyWith(device: device);
        } else {
          _navigator = null;
          _navigatorKey = null;
          state = TrailState(phase: TrailPhase.idle, device: device);
        }
        return;
      }
      _applySnapshot(trail, points, landmarks, device: device);
    } on TrackingException catch (e) {
      _fail(e);
    }
  }

  /// Replaces the state with [trail], its accepted [points] and its
  /// [landmarks].
  void _applySnapshot(
    Trail trail,
    List<TrailPoint> points,
    List<Landmark> landmarks, {
    DeviceStatus? device,
  }) {
    final outbound = <TrailPoint>[];
    final back = <TrailPoint>[];
    for (final point in points) {
      (trail.isOutbound(point.sequence) ? outbound : back).add(point);
    }

    final phase = switch (trail.status) {
      TrailStatus.completed => TrailPhase.completed,
      _ when trail.isReturning => TrailPhase.returning,
      TrailStatus.paused => TrailPhase.paused,
      TrailStatus.recording => TrailPhase.recording,
    };

    final previous = state;
    final sameTrail = previous.trail?.id == trail.id;
    TrailPoint? currentFix = sameTrail ? previous.currentFix : null;
    final lastLoaded = points.isEmpty ? null : points.last;
    if (lastLoaded != null &&
        (currentFix == null || lastLoaded.sequence > currentFix.sequence)) {
      currentFix = lastLoaded;
    }

    ReturnProgress? progress;
    if (phase == TrailPhase.returning && outbound.isNotEmpty) {
      final key = '${trail.id}:${outbound.length}';
      final navigator = _navigatorKey == key ? _navigator : null;
      if (navigator != null && previous.progress != null) {
        progress = previous.progress;
      } else {
        final fresh =
            navigator ??
            ReturnNavigator([for (final point in outbound) point.position]);
        _navigator = fresh;
        _navigatorKey = key;
        progress = currentFix == null
            ? null
            : fresh.update(currentFix.position, accuracy: currentFix.accuracy);
      }
    } else {
      _navigator = null;
      _navigatorKey = null;
    }

    state = TrailState(
      phase: phase,
      trail: trail,
      outbound: outbound,
      returnPath: back,
      currentFix: currentFix,
      latestFix: sameTrail ? previous.latestFix : null,
      latestFixAt: sameTrail ? previous.latestFixAt : null,
      locationAvailable: !sameTrail || previous.locationAvailable,
      progress: progress,
      landmarks: landmarks,
      landmarksOnRoute: _placeOnRoute(landmarks),
      device: device ?? previous.device,
      message: previous.message,
    );
  }

  void _onEvent(TrackingEvent event) {
    if (!ref.mounted) return;
    switch (event) {
      case TrackingStoppedEvent():
        if (!state.busy) refresh();
      case AvailabilityEvent(:final trailId, :final available):
        if (state.trail?.id == trailId) {
          state = state.copyWith(locationAvailable: available);
        }
      case FixEvent(:final trailId, :final point, :final distanceMeters):
        _onFix(trailId, point, distanceMeters);
    }
  }

  void _onFix(String trailId, TrailPoint point, double distanceMeters) {
    final trail = state.trail;
    if (trail == null ||
        trail.id != trailId ||
        trail.status == TrailStatus.completed) {
      // A fix for a trail this screen isn't showing: the view is stale.
      if (state.phase == TrailPhase.idle && !state.busy) refresh();
      return;
    }
    if (point.sequence <= trail.lastSequence) return; // Already loaded.
    if (point.sequence > trail.lastSequence + 1) {
      // Fixes were missed (e.g. while the UI was detached): reload them.
      if (!state.busy) refresh();
      return;
    }

    var outbound = state.outbound;
    var back = state.returnPath;
    if (point.accepted) {
      if (trail.isOutbound(point.sequence)) {
        outbound = [...outbound, point];
      } else {
        back = [...back, point];
      }
    }

    final reliable = point.isReliablePosition;
    var progress = state.progress;
    final navigator = _navigator;
    if (state.phase == TrailPhase.returning && reliable && navigator != null) {
      progress = navigator.update(point.position, accuracy: point.accuracy);
    }

    state = state.copyWith(
      trail: trail.withFix(point, distanceMeters),
      outbound: outbound,
      returnPath: back,
      currentFix: reliable ? point : null,
      latestFix: point,
      latestFixAt: DateTime.now(),
      // Android keeps sending estimated, ever-less-accurate fixes after it
      // loses GPS, so only a usable fix proves the signal is back.
      locationAvailable: reliable ? true : null,
      progress: progress,
    );
  }
}
