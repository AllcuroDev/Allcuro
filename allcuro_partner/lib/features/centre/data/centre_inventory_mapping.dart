/// Row ↔ model mappings for `centre_rooms`, `centre_staff` and
/// `centre_equipment` (see `supabase/FEATURES_API.md`). Enum values are
/// stored by their Dart `name` (e.g. 'gnmNurse', 'hospitalBeds', 'brandNew').
/// `*ToRow` leaves out `id` (the database generates it) — pass the
/// returned row back through `*FromRow`.
library;

import 'models/bed_slot.dart';
import 'models/equipment_item.dart';
import 'models/room.dart';
import 'models/staff_member.dart';

double _num(Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;

String _str(Object? v) => v == null ? '' : '$v';

T _enumByName<T extends Enum>(List<T> values, Object? raw, T fallback) {
  for (final v in values) {
    if (v.name == raw) return v;
  }
  return fallback;
}

/// '₹1,500/day' → 1500. Unparseable → 0.
double rateFromLabel(String label) {
  final match = RegExp(r'\d+(\.\d+)?').firstMatch(label.replaceAll(',', ''));
  return match == null ? 0 : double.parse(match.group(0)!);
}

/// 1500 → '₹1500/day', 1500.5 → '₹1500.50/day'.
String rateLabel(double rate) =>
    '₹${rate == rate.roundToDouble() ? rate.toInt().toString() : rate.toStringAsFixed(2)}/day';

// ---------------------------------------------------------------- rooms

BedSlot bedFromJson(Object? json, int index) {
  final m = json is Map ? json : const {};
  return BedSlot(
    id: _str(m['id']).isEmpty ? 'bed-${index + 1}' : _str(m['id']),
    label: _str(m['label']).isEmpty ? 'Bed ${index + 1}' : _str(m['label']),
    occupied: m['occupied'] == true,
  );
}

Map<String, dynamic> bedToJson(BedSlot bed) => {'id': bed.id, 'label': bed.label, 'occupied': bed.occupied};

List<Map<String, dynamic>> bedsToJson(List<BedSlot> beds) => [for (final b in beds) bedToJson(b)];

Room roomFromRow(Map<String, dynamic> row) {
  final beds = row['beds'] is List ? row['beds'] as List : const [];
  final amenities = row['amenities'] is List ? row['amenities'] as List : const [];
  return Room(
    id: _str(row['id']),
    ward: _str(row['ward']),
    roomNumber: _str(row['room_number']),
    ratePerDay: rateLabel(_num(row['rate_per_day'])),
    beds: [for (var i = 0; i < beds.length; i++) bedFromJson(beds[i], i)],
    amenities: [for (final a in amenities) '$a'],
  );
}

Map<String, dynamic> roomToRow(Room room, {required String partnerId, int? sortOrder}) => {
  'partner_id': partnerId,
  'ward': room.ward,
  'room_number': room.roomNumber,
  'rate_per_day': rateFromLabel(room.ratePerDay),
  'amenities': room.amenities,
  'beds': bedsToJson(room.beds),
  'sort_order': ?sortOrder,
};

// ---------------------------------------------------------------- staff

StaffMember staffFromRow(Map<String, dynamic> row) => StaffMember(
  id: _str(row['id']),
  name: _str(row['name']),
  roleType: _enumByName(StaffRoleType.values, row['role_type'], StaffRoleType.careAttendant),
  qualification: _str(row['qualification']),
  experienceYears: _num(row['experience_years']).toInt(),
  ratio: _str(row['ratio']),
  shiftRate: _num(row['shift_rate']),
  isCertified: row['is_certified'] == true,
  certificateExpiring: row['certificate_expiring'] == true,
);

Map<String, dynamic> staffToRow(StaffMember s, {required String partnerId}) => {
  'partner_id': partnerId,
  'name': s.name,
  'role_type': s.roleType.name,
  'qualification': s.qualification,
  'experience_years': s.experienceYears < 0 ? 0 : s.experienceYears,
  'ratio': s.ratio,
  'shift_rate': s.shiftRate,
  'is_certified': s.isCertified,
  'certificate_expiring': s.certificateExpiring,
};

// ---------------------------------------------------------------- equipment

EquipmentItem equipmentFromRow(Map<String, dynamic> row) => EquipmentItem(
  id: _str(row['id']),
  title: _str(row['title']),
  category: _enumByName(EquipmentCategory.values, row['category'], EquipmentCategory.mobility),
  condition: _enumByName(EquipmentCondition.values, row['condition'], EquipmentCondition.brandNew),
  dailyRate: _num(row['daily_rate']),
  monthlyRate: _num(row['monthly_rate']),
  depositAmount: _num(row['deposit_amount']),
  stockQuantity: _num(row['stock_quantity']).toInt(),
  specifications: _str(row['specifications']),
  isAvailable: row['is_available'] != false,
);

Map<String, dynamic> equipmentToRow(EquipmentItem e, {required String partnerId}) => {
  'partner_id': partnerId,
  'title': e.title,
  'category': e.category.name,
  'condition': e.condition.name,
  'daily_rate': e.dailyRate,
  'monthly_rate': e.monthlyRate,
  'deposit_amount': e.depositAmount,
  'stock_quantity': e.stockQuantity < 0 ? 0 : e.stockQuantity,
  'specifications': e.specifications,
  'is_available': e.isAvailable,
};
