import '../../partners/data/nearby.dart';
import '../../partners/data/partners_source.dart';
import 'models/nurse.dart';
import 'models/shift_option.dart';

/// Maps approved individual partners (nurses, doctors, physiotherapists,
/// caregivers) from `partners_public` + `partner_offerings_public` into
/// [Nurse]s. Empty when there are no approved partners or no Supabase.
class NursesService {
  final Future<PartnerRows> Function() _load;

  NursesService(this._load);

  Future<List<Nurse>> fetchAll() async {
    final rows = await _load();
    return [
      for (final p in rows.partners)
        if (rowText(p, 'kind') != 'centre')
          nurseFromRow(
            p,
            rows.offeringsByPartner[rowText(p, 'id')] ?? const [],
            windows: rows.windowsByPartner[rowText(p, 'id')] ?? const [],
          ),
    ];
  }
}

Nurse nurseFromRow(
  Map<String, dynamic> p,
  List<Map<String, dynamic>> offers, {
  List<AvailabilityWindow> windows = const [],
}) {
  final available = p['is_available'] as bool? ?? true;
  final headline = rowText(p, 'headline');
  final city = rowText(p, 'city');
  // Customers see only basic info: no bio, languages, skills, highlights,
  // locality or contact details (see the profile screen).
  final cityKey = rowText(p, 'city_key');
  return Nurse(
    id: rowText(p, 'slug').isNotEmpty ? rowText(p, 'slug') : rowText(p, 'id'),
    partnerId: rowText(p, 'id'),
    kind: rowText(p, 'kind').isEmpty ? 'nurse' : rowText(p, 'kind'),
    name: rowText(p, 'display_name'),
    photo: rowText(p, 'photo_url'),
    allcuroId: rowText(p, 'allcuro_code'),
    level: headline.isNotEmpty ? headline : rowText(p, 'qualification'),
    experience: rowInt(p, 'experience_years'),
    city: city,
    languages: const [],
    tags: rowList(p, 'specialisations'),
    rating: rowDouble(p, 'rating'),
    reviews: rowInt(p, 'review_count'),
    highlights: const [],
    available: available,
    cityKey: cityKey.isNotEmpty ? cityKey : cityKeyLocal(city),
    isFreelance: p['is_freelance'] == true,
    windows: windows,
    shifts: [
      for (final o in offers)
        ShiftOption(
          label: rowText(o, 'label'),
          unit: rowText(o, 'unit'),
          serviceId: o['service_id'] as String?,
          offeringId: rowText(o, 'id'),
          mrp: rowInt(o, 'price'),
          price: rowInt(o, 'final_price'),
          available: available,
          subServiceIds: [for (final x in (o['sub_service_ids'] as List?) ?? const []) '$x'],
        ),
    ],
    employment: switch (rowText(p, 'employment_type').toLowerCase()) {
      'part-time' => Employment.partTime,
      'live-in' => Employment.liveIn,
      'freelance' => Employment.freelance,
      _ => Employment.fullTime,
    },
  );
}
