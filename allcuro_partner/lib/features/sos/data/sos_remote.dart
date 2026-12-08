import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/network/phone_auth.dart';
import '../../../core/network/supabase_config.dart';
import '../../nurse/data/visit_location_tracker.dart';

/// `sos_alerts.status`.
enum SosStatus { open, acknowledged, resolved }

SosStatus sosStatusOf(Object? raw) => switch ('$raw') {
  'acknowledged' => SosStatus.acknowledged,
  'resolved' => SosStatus.resolved,
  _ => SosStatus.open,
};

/// A row of `public.sos_alerts` the partner raised.
@immutable
class SosAlert {
  final String id;
  final String? orderId;
  final SosStatus status;
  final double? lat;
  final double? lng;
  final String note;
  final String resolutionNote;
  final DateTime? createdAt;
  final DateTime? acknowledgedAt;
  final DateTime? resolvedAt;

  const SosAlert({
    required this.id,
    required this.status,
    this.orderId,
    this.lat,
    this.lng,
    this.note = '',
    this.resolutionNote = '',
    this.createdAt,
    this.acknowledgedAt,
    this.resolvedAt,
  });

  static DateTime? _date(Object? v) => v == null ? null : DateTime.tryParse('$v')?.toLocal();

  static SosAlert? tryFromRow(Object? raw) {
    final row = raw is List ? (raw.isEmpty ? null : raw.first) : raw;
    if (row is! Map) return null;
    final id = row['id'];
    if (id is! String || id.isEmpty) return null;
    return SosAlert(
      id: id,
      orderId: row['order_id'] as String?,
      status: sosStatusOf(row['status']),
      lat: (row['lat'] as num?)?.toDouble(),
      lng: (row['lng'] as num?)?.toDouble(),
      note: '${row['note'] ?? ''}',
      resolutionNote: '${row['resolution_note'] ?? ''}',
      createdAt: _date(row['created_at']),
      acknowledgedAt: _date(row['acknowledged_at']),
      resolvedAt: _date(row['resolved_at']),
    );
  }

  bool get hasLocation => lat != null && lng != null;
}

class SosException implements Exception {
  final String message;

  const SosException(this.message);

  @override
  String toString() => message;
}

/// `raise_sos` and the raiser's own `sos_alerts` (see `supabase/FEATURES_API.md`).
/// The phone call (112 / care desk) stays available alongside — SOS doesn't
/// replace it.
class SosRemote {
  SosRemote._();

  static bool get isAvailable => supabaseOrNull != null;

  /// The current position if location permission is (or gets) granted, else
  /// null — an SOS goes out without coordinates rather than waiting.
  static Future<Position?> currentPosition() async {
    if (await VisitLocationTracker.ensurePermission() != LocationAccess.granted) return null;
    try {
      return await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 8)),
      );
    } catch (e) {
      debugPrint('[sos] position failed: $e');
      try {
        return await Geolocator.getLastKnownPosition();
      } catch (_) {
        return null;
      }
    }
  }

  /// Raises an SOS for [orderId] (or none) with the device location when
  /// available. Throws [SosException] with a message safe to show.
  static Future<SosAlert> raise({String? orderId, String note = ''}) async {
    final client = supabaseOrNull;
    if (client == null) throw const SosException('SOS alerts need a connection to ALLCURO (demo build). Call 112.');
    final position = await currentPosition();
    try {
      Future<dynamic> send(String? order) => client.rpc(
        'raise_sos',
        params: {'p_order': order, 'p_lat': position?.latitude, 'p_lng': position?.longitude, 'p_note': note.trim()},
      );
      dynamic result;
      try {
        result = await send(orderId);
      } on PostgrestException {
        // raise_sos refuses a booking that's no longer this partner's
        // (reassigned meanwhile); an emergency must still get through.
        if (orderId == null) rethrow;
        result = await send(null);
      }
      final alert = SosAlert.tryFromRow(result);
      if (alert == null) throw const SosException('ALLCURO did not confirm the alert. Call the care desk.');
      return alert;
    } on PostgrestException catch (e) {
      debugPrint('[sos] raise failed: ${e.code} ${e.message}');
      throw SosException(e.message);
    } on SosException {
      rethrow;
    } catch (e) {
      debugPrint('[sos] raise failed: $e');
      throw const SosException('Could not reach ALLCURO. Call 112 or the care desk now.');
    }
  }

  /// The user's latest alert from the last 12 hours that isn't resolved, so
  /// reopening the SOS sheet shows its status instead of raising another.
  static Future<SosAlert?> latestActive({String? orderId}) async {
    final client = supabaseOrNull;
    final uid = PhoneAuth.currentUserId;
    if (client == null || uid == null) return null;
    try {
      final since = DateTime.now().toUtc().subtract(const Duration(hours: 12)).toIso8601String();
      var query = client.from('sos_alerts').select().eq('raised_by', uid).neq('status', 'resolved').gte('created_at', since);
      if (orderId != null) query = query.eq('order_id', orderId);
      final rows = await query.order('created_at', ascending: false).limit(1);
      return rows.isEmpty ? null : SosAlert.tryFromRow(rows.first);
    } catch (e) {
      debugPrint('[sos] latest failed: $e');
      return null;
    }
  }

  /// Live status changes (acknowledged / resolved) for one alert.
  static RealtimeChannel? watch(String alertId, void Function(SosAlert alert) onChange) {
    final client = supabaseOrNull;
    if (client == null) return null;
    return client
        .channel('sos-$alertId')
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'sos_alerts',
          filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'id', value: alertId),
          callback: (payload) {
            final alert = SosAlert.tryFromRow(payload.newRecord);
            if (alert != null) onChange(alert);
          },
        )
        .subscribe();
  }

  static Future<void> unwatch(RealtimeChannel channel) async {
    try {
      await supabaseOrNull?.removeChannel(channel);
    } catch (_) {}
  }
}
