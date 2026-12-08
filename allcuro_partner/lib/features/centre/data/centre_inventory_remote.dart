import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/network/partner_remote.dart';
import '../../../core/network/supabase_config.dart';
import '../../../core/provider_role.dart';
import 'centre_inventory_mapping.dart';
import 'models/bed_slot.dart';
import 'models/equipment_item.dart';
import 'models/room.dart';
import 'models/staff_member.dart';

/// Everything a centre has listed, as loaded from Supabase.
class CentreInventory {
  final List<Room> rooms;
  final List<StaffMember> staff;
  final List<EquipmentItem> equipment;

  const CentreInventory({required this.rooms, required this.staff, required this.equipment});
}

/// `centre_rooms` / `centre_staff` / `centre_equipment` for the centre's
/// `partners` row (RLS: the centre manages its own rows). Every call is a
/// no-op / null in demo builds without Supabase keys; failures are logged and
/// surface as null / false so the local list keeps working.
class CentreInventoryRemote {
  CentreInventoryRemote._();

  static bool get isAvailable => supabaseOrNull != null;

  /// The centre's `partners.id`, or null (no row yet / demo build).
  static Future<String?> partnerId() async {
    if (!isAvailable) return null;
    final row = await PartnerRemote.fetch(ProviderRole.centre);
    return row?['id'] as String?;
  }

  static Future<CentreInventory?> load(String partnerId) async {
    final client = supabaseOrNull;
    if (client == null) return null;
    try {
      final results = await Future.wait([
        client.from('centre_rooms').select().eq('partner_id', partnerId).order('sort_order').order('created_at'),
        client.from('centre_staff').select().eq('partner_id', partnerId).order('created_at'),
        client.from('centre_equipment').select().eq('partner_id', partnerId).order('created_at'),
      ]);
      return CentreInventory(
        rooms: [for (final r in results[0]) roomFromRow(r)],
        staff: [for (final r in results[1]) staffFromRow(r)],
        equipment: [for (final r in results[2]) equipmentFromRow(r)],
      );
    } catch (e) {
      debugPrint('[centre] load inventory failed: $e');
      return null;
    }
  }

  /// Inserts and returns the new row's id.
  static Future<String?> insertRoom(String partnerId, Room room, int sortOrder) =>
      _insert('centre_rooms', roomToRow(room, partnerId: partnerId, sortOrder: sortOrder));

  static Future<String?> insertStaff(String partnerId, StaffMember staff) =>
      _insert('centre_staff', staffToRow(staff, partnerId: partnerId));

  static Future<String?> insertEquipment(String partnerId, EquipmentItem item) =>
      _insert('centre_equipment', equipmentToRow(item, partnerId: partnerId));

  static Future<bool> updateBeds(String roomId, List<BedSlot> beds) =>
      _run('update centre_rooms', (c) => c.from('centre_rooms').update({'beds': bedsToJson(beds)}).eq('id', roomId));

  /// Edits (web `patchRoom` / `patchStaff` / `patchEquipment`): the row as it
  /// is now, without `partner_id` / `sort_order`, scoped to the centre's rows.
  static Future<bool> updateRoom(String partnerId, String roomId, Room room) =>
      _update('centre_rooms', partnerId, roomId, roomToRow(room, partnerId: partnerId));

  static Future<bool> updateStaff(String partnerId, String staffId, StaffMember staff) =>
      _update('centre_staff', partnerId, staffId, staffToRow(staff, partnerId: partnerId));

  static Future<bool> updateEquipment(String partnerId, String itemId, EquipmentItem item) =>
      _update('centre_equipment', partnerId, itemId, equipmentToRow(item, partnerId: partnerId));

  static Future<bool> _update(String table, String partnerId, String id, Map<String, dynamic> row) {
    final patch = Map<String, dynamic>.from(row)
      ..remove('partner_id')
      ..remove('sort_order');
    return _run('update $table', (c) => c.from(table).update(patch).eq('id', id).eq('partner_id', partnerId));
  }

  static Future<bool> delete(String table, String id) =>
      _run('delete $table', (c) => c.from(table).delete().eq('id', id));

  static Future<String?> _insert(String table, Map<String, dynamic> row) async {
    final client = supabaseOrNull;
    if (client == null) return null;
    try {
      final inserted = await client.from(table).insert(row).select('id').single();
      return inserted['id'] as String?;
    } catch (e) {
      debugPrint('[centre] insert $table failed: $e');
      return null;
    }
  }

  static Future<bool> _run(String what, Future<void> Function(SupabaseClient client) op) async {
    final client = supabaseOrNull;
    if (client == null) return false;
    try {
      await op(client);
      return true;
    } catch (e) {
      debugPrint('[centre] $what failed: $e');
      return false;
    }
  }
}
