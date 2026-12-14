/// One admission booked (and paid) with this homecare centre, waiting for the
/// centre to accept, decline or waitlist it — an `orders` row with
/// `type = 'centre'` and `item->>'partnerId'` = this centre.
class PlacementRequestSummary {
  final String id;
  final String careType;
  final String familyContact;
  final String preference;
  final String duration;

  /// `orders.centre_response`: null (not answered yet) or 'waitlisted'.
  final String? response;

  const PlacementRequestSummary({
    required this.id,
    required this.careType,
    required this.familyContact,
    required this.preference,
    required this.duration,
    this.response,
  });

  bool get isWaitlisted => response == 'waitlisted';

  static PlacementRequestSummary fromOrder(Map<String, dynamic> o) {
    final item = (o['item'] as Map?)?.cast<String, dynamic>() ?? const {};
    final patient = (o['patient'] as Map?)?.cast<String, dynamic>() ?? const {};
    String text(Object? v) => (v ?? '').toString().trim();

    final room = text(item['roomType']);
    final days = (item['days'] as num?)?.toInt();
    final patientBits = [
      text(patient['name']),
      if (text(patient['age']).isNotEmpty) '${text(patient['age'])} yrs',
      text(patient['gender']),
    ].where((s) => s.isNotEmpty).join(' · ');
    final notes = text(patient['notes']);
    // Only the family's name: phone numbers aren't shared — the care desk connects you.
    final contact = text(o['contact_name']);

    return PlacementRequestSummary(
      id: text(o['id']),
      careType: [text(o['code']), room.isEmpty ? text(o['title']) : room].where((s) => s.isNotEmpty).join(' · '),
      familyContact: contact.isEmpty ? 'Family — via the ALLCURO care desk' : '$contact · via the ALLCURO care desk',
      preference: [patientBits, notes].where((s) => s.isNotEmpty).join(' — ').ifEmpty('No patient notes'),
      duration: [if (days != null) '$days days', text(o['slot'])].where((s) => s.isNotEmpty).join(' · '),
      response: o['centre_response'] as String?,
    );
  }
}

extension on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}
