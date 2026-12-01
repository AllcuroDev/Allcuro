import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/network/supabase_config.dart';
import 'models/user_address.dart';

/// What the device remembers between launches.
class AddressCache {
  final List<UserAddress> saved;
  final String? currentId;

  const AddressCache({this.saved = const [], this.currentId});
}

/// Saved care addresses: `public.customer_addresses` (supabase/features.sql)
/// for the signed-in customer, with a SharedPreferences copy so the list and
/// the current address show instantly and work signed out / offline.
///
/// Without Supabase keys or a session every remote call is a no-op.
class AddressesSource {
  const AddressesSource();

  static const _savedKey = 'location.saved_addresses';
  static const _currentKey = 'location.current_address_id';

  String? get userId => supabaseOrNull?.auth.currentUser?.id;

  bool get canSync => supabaseOrNull != null && userId != null;

  // ---- local cache ----

  Future<AddressCache> readCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_savedKey);
      final list = <UserAddress>[];
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          for (final e in decoded) {
            if (e is Map) list.add(UserAddress.fromJson(Map<String, dynamic>.from(e)));
          }
        }
      }
      return AddressCache(saved: list, currentId: prefs.getString(_currentKey));
    } catch (e) {
      debugPrint('Addresses: cache not read — $e');
      return const AddressCache();
    }
  }

  Future<void> writeCache(List<UserAddress> saved, String? currentId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      // The GPS fix is re-detected each launch; only real addresses are kept.
      final keep = saved.where((a) => a.id != 'gps' && a.id != 'unset').map((a) => a.toJson()).toList();
      await prefs.setString(_savedKey, jsonEncode(keep));
      if (currentId == null || currentId == 'gps' || currentId == 'unset') {
        await prefs.remove(_currentKey);
      } else {
        await prefs.setString(_currentKey, currentId);
      }
    } catch (e) {
      debugPrint('Addresses: cache not written — $e');
    }
  }

  // ---- Supabase ----

  /// The customer's rows, default first, then newest.
  Future<List<UserAddress>> fetchMine() async {
    final client = supabaseOrNull;
    final uid = userId;
    if (client == null || uid == null) return const [];
    final rows = await client
        .from('customer_addresses')
        .select('*')
        .eq('user_id', uid)
        .order('created_at', ascending: false);
    return sortSavedAddresses([for (final r in rows) UserAddress.fromRow(r)]);
  }

  Future<UserAddress> insert(UserAddress a, {bool isDefault = false}) async {
    final client = supabaseOrNull!;
    final row = await client
        .from('customer_addresses')
        .insert({...a.toRow(), 'user_id': userId, 'is_default': isDefault})
        .select()
        .single();
    return UserAddress.fromRow(row);
  }

  Future<UserAddress> update(UserAddress a) async {
    final client = supabaseOrNull!;
    final row = await client.from('customer_addresses').update(a.toRow()).eq('id', a.id).select().single();
    return UserAddress.fromRow(row);
  }

  Future<void> delete(String id) async {
    await supabaseOrNull!.from('customer_addresses').delete().eq('id', id);
  }

  /// Makes [id] the default; the database clears the others.
  Future<void> makeDefault(String id) async {
    await supabaseOrNull!.from('customer_addresses').update({'is_default': true}).eq('id', id);
  }
}

final addressesSourceProvider = Provider<AddressesSource>((ref) => const AddressesSource());
