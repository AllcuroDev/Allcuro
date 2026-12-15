import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import 'visits_remote.dart';

/// Result of asking for the device location.
enum LocationAccess { granted, denied, deniedForever, serviceDisabled, error }

/// Streams the partner's GPS to `update_partner_location` for one visit, so
/// the customer and admin see them on the live map.
///
/// Sends on every ~25 m of movement, plus a ~15 s timer so a parked partner
/// still shows as "live". On Android a foreground-service notification keeps
/// it running while they navigate in Google Maps; on iOS it only runs while
/// the app is open (no background location mode). Owned by the visit screen:
/// it stops when the visit leaves en route / arrived / in progress, or when
/// the partner leaves the screen.
class VisitLocationTracker extends ChangeNotifier {
  final String orderId;

  VisitLocationTracker(this.orderId);

  static const distanceFilterMeters = 25;
  static const heartbeat = Duration(seconds: 15);

  StreamSubscription<Position>? _sub;
  Timer? _timer;
  Position? _position;
  DateTime? _lastSentAt;
  bool _sending = false;
  bool _starting = false;
  LocationAccess? _access;
  bool _disposed = false;

  /// The latest fix, for the map. Null until the first one.
  Position? get position => _position;
  LocationAccess? get access => _access;
  bool get isRunning => _sub != null;
  DateTime? get lastSentAt => _lastSentAt;

  static Future<LocationAccess> ensurePermission() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return LocationAccess.serviceDisabled;
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
      return switch (permission) {
        LocationPermission.always || LocationPermission.whileInUse => LocationAccess.granted,
        LocationPermission.deniedForever => LocationAccess.deniedForever,
        _ => LocationAccess.denied,
      };
    } catch (e) {
      debugPrint('[location] permission check failed: $e');
      return LocationAccess.error;
    }
  }

  LocationSettings get _settings {
    if (defaultTargetPlatform == TargetPlatform.android) {
      return AndroidSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: distanceFilterMeters,
        intervalDuration: const Duration(seconds: 5),
        foregroundNotificationConfig: const ForegroundNotificationConfig(
          notificationTitle: 'Sharing your location with ALLCURO',
          notificationText: 'Your patient can see you on the map until the visit is completed.',
          enableWakeLock: false,
          setOngoing: true,
        ),
      );
    }
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return AppleSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: distanceFilterMeters,
        activityType: ActivityType.automotiveNavigation,
        pauseLocationUpdatesAutomatically: false,
      );
    }
    return const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: distanceFilterMeters);
  }

  /// Asks for permission (once) and starts streaming. Safe to call repeatedly.
  Future<LocationAccess> start() async {
    if (isRunning) return LocationAccess.granted;
    if (_starting) return _access ?? LocationAccess.granted;
    _starting = true;
    try {
      final access = await ensurePermission();
      _setAccess(access);
      if (access != LocationAccess.granted || _disposed) return access;
      _sub = Geolocator.getPositionStream(locationSettings: _settings).listen(
        (p) => _onPosition(p),
        onError: (Object e) {
          debugPrint('[location] stream error: $e');
          if (e is LocationServiceDisabledException) {
            // Stop so the next start() (Fix / resume) builds a fresh stream.
            stop();
            _setAccess(LocationAccess.serviceDisabled);
          }
        },
      );
      _timer = Timer.periodic(heartbeat, (_) => _heartbeat());
      unawaited(_heartbeat());
      return access;
    } finally {
      _starting = false;
    }
  }

  void stop() {
    _sub?.cancel();
    _sub = null;
    _timer?.cancel();
    _timer = null;
  }

  Future<void> _heartbeat() async {
    final last = _lastSentAt;
    if (last != null && DateTime.now().difference(last) < heartbeat - const Duration(seconds: 3)) return;
    Position? p;
    try {
      p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 10)),
      );
    } catch (_) {
      p = _position; // no fresh fix: resend the last one so the map stays "live"
    }
    if (p != null && isRunning) _onPosition(p);
  }

  void _onPosition(Position p) {
    if (_disposed) return;
    _position = p;
    if (_access != LocationAccess.granted) _access = LocationAccess.granted;
    notifyListeners();
    unawaited(_send(p));
  }

  Future<void> _send(Position p) async {
    if (_sending) return;
    _sending = true;
    try {
      await VisitsRemote.sendLocation(
        orderId,
        lat: p.latitude,
        lng: p.longitude,
        heading: p.heading,
        accuracy: p.accuracy,
      );
      _lastSentAt = DateTime.now();
    } catch (e) {
      debugPrint('[location] send failed: $e');
    } finally {
      _sending = false;
    }
  }

  void _setAccess(LocationAccess access) {
    if (_access == access || _disposed) return;
    _access = access;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    stop();
    super.dispose();
  }
}
