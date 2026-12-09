import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:material_ui/material_ui.dart';

import '../geo/geo_point.dart';

/// A labelled pin on the map.
class TrailMapLandmark {
  const TrailMapLandmark({
    required this.position,
    required this.label,
    this.roughRadiusMeters,
    this.onTap,
  });

  final GeoPoint position;
  final String label;

  /// Set when the position is rough: drawn as a circle around the pin.
  final double? roughRadiusMeters;
  final VoidCallback? onTap;
}

/// The app's only map widget. Everything map-provider-specific stays in this
/// file, so the provider can be swapped without touching recording or
/// navigation code.
///
/// Tiles come from OpenStreetMap's public server, which is fine for
/// development but not for a production app: switch to a tile provider
/// before release.
class TrailMap extends StatefulWidget {
  const TrailMap({
    super.key,
    required this.trail,
    this.returnPath = const [],
    this.start,
    this.current,
    this.currentAccuracy,
    this.currentIsApproximate = false,
    this.target,
    this.landmarks = const [],
    this.emphasiseTrail = false,
    this.showWholeTrail = false,
  });

  /// The recorded trail, in recording order.
  final List<GeoPoint> trail;

  /// The path walked since turning back.
  final List<GeoPoint> returnPath;
  final GeoPoint? start;
  final GeoPoint? current;

  /// Accuracy radius of [current], in metres.
  final double? currentAccuracy;

  /// [current] is only a rough position (GPS too weak to record); it is
  /// drawn in grey.
  final bool currentIsApproximate;

  /// Where the user should head next.
  final GeoPoint? target;

  final List<TrailMapLandmark> landmarks;

  /// Draw the trail boldly, as the route to follow.
  final bool emphasiseTrail;

  /// Fit the whole trail on screen instead of following the user.
  final bool showWholeTrail;

  @override
  State<TrailMap> createState() => _TrailMapState();
}

class _TrailMapState extends State<TrailMap> {
  static const _followZoom = 18.0;

  final _controller = MapController();
  bool _ready = false;
  bool _following = true;

  static GeoPoint? _focusOf(TrailMap map) =>
      map.current ?? (map.trail.isNotEmpty ? map.trail.last : map.start);

  static LatLng _latLng(GeoPoint point) =>
      LatLng(point.latitude, point.longitude);

  List<LatLng> get _allCoordinates => [
    for (final point in widget.trail) _latLng(point),
    for (final point in widget.returnPath) _latLng(point),
    if (widget.start != null) _latLng(widget.start!),
    if (widget.current != null) _latLng(widget.current!),
    for (final landmark in widget.landmarks) _latLng(landmark.position),
  ];

  CameraFit? _wholeTrailFit() {
    final coordinates = _allCoordinates;
    final distinct = coordinates.toSet();
    if (distinct.length < 2) return null;
    return CameraFit.coordinates(
      coordinates: coordinates,
      padding: const EdgeInsets.all(56),
      maxZoom: _followZoom,
    );
  }

  @override
  void didUpdateWidget(TrailMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.showWholeTrail || !_following) return;
    final focus = _focusOf(widget);
    if (focus == null || focus == _focusOf(oldWidget)) return;
    // Moving the camera notifies the map, so not during this build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _ready && _following) {
        _controller.move(_latLng(focus), _controller.camera.zoom);
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _recenter() {
    final focus = _focusOf(widget);
    if (focus == null || !_ready) return;
    setState(() => _following = true);
    _controller.move(_latLng(focus), _followZoom);
  }

  @override
  Widget build(BuildContext context) {
    final focus = _focusOf(widget);
    if (focus == null) return const _WaitingForGps();

    final scheme = Theme.of(context).colorScheme;
    final currentColor = widget.currentIsApproximate
        ? const Color(0xFF757575)
        : const Color(0xFF1A73E8);
    final current = widget.current;
    final accuracy = widget.currentAccuracy;

    return Stack(
      children: [
        FlutterMap(
          mapController: _controller,
          options: MapOptions(
            initialCenter: _latLng(focus),
            initialZoom: _followZoom,
            initialCameraFit: widget.showWholeTrail ? _wholeTrailFit() : null,
            minZoom: 3,
            maxZoom: 19,
            interactionOptions: const InteractionOptions(
              flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
            ),
            onMapReady: () => _ready = true,
            onPositionChanged: (camera, hasGesture) {
              if (hasGesture && _following) {
                setState(() => _following = false);
              }
            },
          ),
          children: [
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'com.retrace.app',
              maxNativeZoom: 19,
            ),
            PolylineLayer(
              polylines: [
                if (widget.trail.length >= 2)
                  Polyline(
                    points: [for (final p in widget.trail) _latLng(p)],
                    strokeWidth: widget.emphasiseTrail ? 7 : 5,
                    color: scheme.primary,
                    borderStrokeWidth: 2,
                    borderColor: Colors.white,
                  ),
                if (widget.returnPath.length >= 2)
                  Polyline(
                    points: [for (final p in widget.returnPath) _latLng(p)],
                    strokeWidth: 4,
                    color: scheme.tertiary,
                    pattern: const StrokePattern.dotted(),
                  ),
              ],
            ),
            CircleLayer(
              circles: [
                for (final landmark in widget.landmarks)
                  if ((landmark.roughRadiusMeters ?? 0) > 0)
                    CircleMarker(
                      point: _latLng(landmark.position),
                      radius: landmark.roughRadiusMeters!,
                      useRadiusInMeter: true,
                      color: landmarkPinColor.withValues(alpha: 0.10),
                      borderColor: landmarkPinColor.withValues(alpha: 0.5),
                      borderStrokeWidth: 1,
                    ),
                if (current != null && accuracy != null && accuracy > 0)
                  CircleMarker(
                    point: _latLng(current),
                    radius: accuracy,
                    useRadiusInMeter: true,
                    color: currentColor.withValues(alpha: 0.12),
                    borderColor: currentColor.withValues(alpha: 0.4),
                    borderStrokeWidth: 1,
                  ),
              ],
            ),
            MarkerLayer(
              markers: [
                for (final landmark in widget.landmarks)
                  Marker(
                    point: _latLng(landmark.position),
                    width: _LandmarkPin.width,
                    height: _LandmarkPin.height,
                    alignment: Alignment.topCenter,
                    child: _LandmarkPin(landmark: landmark),
                  ),
                if (widget.start != null)
                  Marker(
                    point: _latLng(widget.start!),
                    width: 40,
                    height: 40,
                    alignment: Alignment.topCenter,
                    child: Icon(Icons.flag, size: 40, color: scheme.error),
                  ),
                if (widget.target != null)
                  Marker(
                    point: _latLng(widget.target!),
                    width: 18,
                    height: 18,
                    child: _Dot(color: scheme.primary, size: 18),
                  ),
                if (current != null)
                  Marker(
                    point: _latLng(current),
                    width: 22,
                    height: 22,
                    child: _Dot(color: currentColor, size: 22),
                  ),
              ],
            ),
            SimpleAttributionLayer.singleLink(
              text: '© OpenStreetMap contributors',
            ),
          ],
        ),
        if (!_following && !widget.showWholeTrail)
          Positioned(
            right: 12,
            top: 12,
            child: IconButton.filledTonal(
              tooltip: 'Follow my position',
              onPressed: _recenter,
              icon: const Icon(Icons.my_location),
            ),
          ),
      ],
    );
  }
}

const landmarkPinColor = Color(0xFFE65100);

/// A pin with its label above it; the pin's tip marks the spot.
class _LandmarkPin extends StatelessWidget {
  const _LandmarkPin({required this.landmark});

  static const width = 160.0;
  // Fits the label at the largest text scale allowed below.
  static const height = 72.0;
  static const _iconSize = 34.0;

  final TrailMapLandmark landmark;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Align(
      alignment: Alignment.bottomCenter,
      child: Semantics(
        button: landmark.onTap != null,
        label: 'Landmark: ${landmark.label}',
        excludeSemantics: true,
        child: GestureDetector(
          onTap: landmark.onTap,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                constraints: const BoxConstraints(maxWidth: width),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: landmarkPinColor),
                  boxShadow: const [
                    BoxShadow(color: Colors.black26, blurRadius: 3),
                  ],
                ),
                child: MediaQuery.withClampedTextScaling(
                  maxScaleFactor: 1.5,
                  child: Text(
                    landmark.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: Colors.black87,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              const Icon(Icons.place, size: _iconSize, color: landmarkPinColor),
            ],
          ),
        ),
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.color, required this.size});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: color,
      shape: BoxShape.circle,
      border: Border.all(color: Colors.white, width: 3),
      boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 4)],
    ),
  );
}

class _WaitingForGps extends StatelessWidget {
  const _WaitingForGps();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ColoredBox(
      color: theme.colorScheme.surfaceContainerHighest,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.gps_fixed,
              size: 40,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 12),
            Text('Waiting for GPS…', style: theme.textTheme.titleMedium),
          ],
        ),
      ),
    );
  }
}
