import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

import '../../../core/network/supabase_config.dart';

/// One `public.sos_alerts` row (supabase/features.sql).
@immutable
class SosAlert {
  final String id;
  final String? orderId;
  final String status; // 'open' | 'acknowledged' | 'resolved'
  final String note;
  final String resolutionNote;
  final DateTime createdAt;
  final DateTime? acknowledgedAt;
  final DateTime? resolvedAt;

  const SosAlert({
    required this.id,
    required this.orderId,
    required this.status,
    required this.note,
    required this.resolutionNote,
    required this.createdAt,
    this.acknowledgedAt,
    this.resolvedAt,
  });

  bool get isOpen => status == 'open';
  bool get isAcknowledged => status == 'acknowledged';
  bool get isResolved => status == 'resolved';

  factory SosAlert.fromRow(Map<String, dynamic> row) {
    String s(String k) => (row[k] ?? '').toString();
    DateTime? t(String k) => DateTime.tryParse(s(k))?.toLocal();
    final orderId = s('order_id');
    return SosAlert(
      id: s('id'),
      orderId: orderId.isEmpty ? null : orderId,
      status: s('status').isEmpty ? 'open' : s('status'),
      note: s('note'),
      resolutionNote: s('resolution_note'),
      createdAt: t('created_at') ?? DateTime.now(),
      acknowledgedAt: t('acknowledged_at'),
      resolvedAt: t('resolved_at'),
    );
  }
}

/// Customer SOS during a visit: `raise_sos` and the customer's own
/// `sos_alerts` rows, live (the admin acknowledges / resolves them).
class SosSource {
  const SosSource();

  bool get isAvailable => supabaseOrNull?.auth.currentUser != null;

  Future<SosAlert> raise(String orderId, {double? lat, double? lng, String note = ''}) async {
    final client = supabaseOrNull;
    if (client == null || client.auth.currentUser == null) {
      throw StateError('SOS needs you to be signed in and online. Call 112 or the care desk instead.');
    }
    final row = await client.rpc<dynamic>(
      'raise_sos',
      params: {'p_order': orderId, 'p_lat': lat, 'p_lng': lng, 'p_note': note},
    );
    final map = row is List ? (row.isEmpty ? null : row.first) : row;
    if (map is! Map) throw StateError('The SOS could not be confirmed. Please call instead.');
    return SosAlert.fromRow(Map<String, dynamic>.from(map));
  }

  /// The latest alert this customer raised on [orderId], live.
  Stream<SosAlert?> watchLatest(String orderId) {
    final client = supabaseOrNull;
    final uid = client?.auth.currentUser?.id;
    if (client == null || uid == null) return Stream.value(null);
    return client
        .from('sos_alerts')
        .stream(primaryKey: ['id'])
        .eq('order_id', orderId)
        .map((rows) {
          final mine = [
            for (final r in rows)
              if (r['raised_by'] == null || r['raised_by'] == uid) SosAlert.fromRow(r),
          ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
          return mine.isEmpty ? null : mine.first;
        });
  }

  /// The phone's position, only when location permission is already granted
  /// (never prompts) and only if it comes quickly — an SOS never waits on GPS.
  static Future<({double lat, double lng})?> quickPosition() async {
    try {
      final permission = await Geolocator.checkPermission();
      if (permission != LocationPermission.always && permission != LocationPermission.whileInUse) return null;
      if (!await Geolocator.isLocationServiceEnabled()) return null;
      Position? pos;
      try {
        pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 4)),
        );
      } catch (_) {
        if (!kIsWeb) pos = await Geolocator.getLastKnownPosition();
      }
      return pos == null ? null : (lat: pos.latitude, lng: pos.longitude);
    } catch (_) {
      return null;
    }
  }
}

final sosSourceProvider = Provider<SosSource>((ref) => const SosSource());

/// The latest SOS the customer raised on a booking, live (null = none).
final orderSosProvider = StreamProvider.autoDispose.family<SosAlert?, String>((ref, orderId) {
  return ref.watch(sosSourceProvider).watchLatest(orderId);
});
