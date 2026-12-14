import 'package:flutter/foundation.dart';

/// One row of `public.orders` (supabase/orders.sql) — every booking the
/// customer paid for: nurse/doctor visits, centre admissions, equipment
/// rentals and medicine orders. Rows are written by the `payments` Edge
/// Function and the partner/admin RPCs; the app only reads them.
enum OrderType { visit, centre, equipment, medicine }

OrderType _typeOf(String s) => switch (s) {
      'centre' => OrderType.centre,
      'equipment' => OrderType.equipment,
      'medicine' => OrderType.medicine,
      _ => OrderType.visit,
    };

String _text(Object? v) => v is String ? v : (v == null ? '' : '$v');
num _num(Object? v) => v is num ? v : (num.tryParse(_text(v)) ?? 0);
double? _double(Object? v) => v is num ? v.toDouble() : double.tryParse(_text(v));
DateTime? _date(Object? v) => v is String && v.isNotEmpty ? DateTime.tryParse(v)?.toLocal() : null;
Map<String, dynamic> _map(Object? v) => v is Map ? Map<String, dynamic>.from(v) : const {};
List<String> _strings(Object? v) => v is List ? [for (final e in v) if (_text(e).isNotEmpty) _text(e)] : const [];

@immutable
class OrderLine {
  final String label;
  final num amount;

  const OrderLine({required this.label, required this.amount});

  factory OrderLine.fromJson(Map<String, dynamic> j) => OrderLine(label: _text(j['label']), amount: _num(j['amount']));
}

List<OrderLine> orderLinesFrom(Object? v) =>
    v is List ? [for (final e in v) if (e is Map) OrderLine.fromJson(Map<String, dynamic>.from(e))] : const [];

@immutable
class OrderPatient {
  final String name;
  final int? age;
  final String gender;
  final String notes;

  const OrderPatient({this.name = '', this.age, this.gender = '', this.notes = ''});

  factory OrderPatient.fromJson(Map<String, dynamic> j) => OrderPatient(
        name: _text(j['name']),
        age: j['age'] is num ? (j['age'] as num).toInt() : int.tryParse(_text(j['age'])),
        gender: _text(j['gender']),
        notes: _text(j['notes']),
      );

  /// "Asha (72y, Female)".
  String get summary {
    final bits = [if (age != null) '${age}y', if (gender.isNotEmpty) gender];
    return [name.isEmpty ? 'Patient' : name, if (bits.isNotEmpty) '(${bits.join(', ')})'].join(' ');
  }
}

/// One set of readings in the visit report. Values are the text the partner
/// typed ('' = not taken), as in `allcuro_web/src/partner/nurse/visitReport.ts`.
@immutable
class VitalReading {
  final String bloodPressure;
  final String pulse;
  final String pulseRhythm;
  final String spo2;
  final String bloodSugar;
  final String sugarContext;
  final String respiratoryRate;
  final String temperature;
  final String tempUnit;
  final String pain;

  const VitalReading({
    this.bloodPressure = '',
    this.pulse = '',
    this.pulseRhythm = '',
    this.spo2 = '',
    this.bloodSugar = '',
    this.sugarContext = '',
    this.respiratoryRate = '',
    this.temperature = '',
    this.tempUnit = 'F',
    this.pain = '',
  });

  factory VitalReading.fromJson(Map<String, dynamic> j) => VitalReading(
        bloodPressure: _text(j['bloodPressure']).trim(),
        pulse: _text(j['pulse']).trim(),
        pulseRhythm: _text(j['pulseRhythm']),
        spo2: _text(j['spo2']).trim(),
        bloodSugar: _text(j['bloodSugar']).trim(),
        sugarContext: _text(j['sugarContext']),
        respiratoryRate: _text(j['respiratoryRate']).trim(),
        temperature: _text(j['temperature']).trim(),
        tempUnit: _text(j['tempUnit']).isEmpty ? 'F' : _text(j['tempUnit']),
        pain: _text(j['pain']).trim(),
      );

  bool get isEmpty => rows.isEmpty;

  /// (label, value) for every reading that was taken, in the report's order.
  List<(String, String)> get rows => [
        if (bloodPressure.isNotEmpty) ('Blood pressure', '$bloodPressure mmHg'),
        if (pulse.isNotEmpty) ('Pulse', '$pulse BPM${pulseRhythm.isNotEmpty ? ' · $pulseRhythm' : ''}'),
        if (spo2.isNotEmpty) ('SpO₂', '$spo2 %'),
        if (bloodSugar.isNotEmpty) ('Blood sugar', '$bloodSugar mg/dL${sugarContext.isNotEmpty ? ' · $sugarContext' : ''}'),
        if (respiratoryRate.isNotEmpty) ('Respiratory rate', '$respiratoryRate /min'),
        if (temperature.isNotEmpty) ('Temperature', '$temperature °$tempUnit'),
        if (pain.isNotEmpty) ('Pain', '$pain / 10'),
      ];
}

/// The partner's vital signs & visit report (`orders.report`).
@immutable
class VisitReport {
  final VitalReading arrival;
  final VitalReading mid;
  final VitalReading departure;
  final List<String> services;
  final List<String> conditions;
  final String notes;
  final String partnerSignature;
  final DateTime? partnerSignedAt;
  final String patientSignature;
  final DateTime? patientSignedAt;

  const VisitReport({
    this.arrival = const VitalReading(),
    this.mid = const VitalReading(),
    this.departure = const VitalReading(),
    this.services = const [],
    this.conditions = const [],
    this.notes = '',
    this.partnerSignature = '',
    this.partnerSignedAt,
    this.patientSignature = '',
    this.patientSignedAt,
  });

  static DateTime? _epoch(Object? v) {
    if (v is num) return DateTime.fromMillisecondsSinceEpoch(v.toInt());
    return _date(v);
  }

  factory VisitReport.fromJson(Map<String, dynamic> j) {
    final vitals = _map(j['vitals']);
    return VisitReport(
      arrival: VitalReading.fromJson(_map(vitals['arrival'])),
      mid: VitalReading.fromJson(_map(vitals['mid'])),
      departure: VitalReading.fromJson(_map(vitals['departure'])),
      services: _strings(j['services']),
      conditions: _strings(j['conditions']),
      notes: _text(j['notes']).trim(),
      partnerSignature: _text(j['partnerSignature']).trim(),
      partnerSignedAt: _epoch(j['partnerSignedAt']),
      patientSignature: _text(j['patientSignature']).trim(),
      patientSignedAt: _epoch(j['patientSignedAt']),
    );
  }
}

@immutable
class Order {
  final String id;
  final String code;
  final OrderType type;

  /// Visits: 'nurse' | 'doctor' | 'physiotherapist'.
  final String visitKind;
  final String title;
  final Map<String, dynamic> item;
  final String slot;
  final bool isInstant;
  final int? durationMinutes;
  final OrderPatient patient;
  final String contactName;
  final String contactPhone;
  final String address;
  final String locality;
  final String city;
  final double? lat;
  final double? lng;
  final List<OrderLine> lines;
  final num subtotal;
  final num discount;
  final num amount;

  /// 'pending' | 'paid' | 'failed' | 'refunded'.
  final String paymentStatus;
  final String paymentMethod;

  /// Cashfree order id / payment id — shown on the payment receipt.
  final String cfOrderId;
  final String cfPaymentId;

  /// See [OrderStatus].
  final String status;
  final String? partnerId;
  final DateTime? paidAt;
  final DateTime? assignedAt;
  final DateTime? enRouteAt;
  final DateTime? arrivedAt;
  final DateTime? startedAt;
  final DateTime? endsAt;
  final DateTime? completedAt;
  final VisitReport? report;
  final int? rating;
  final String review;
  final String cancelReason;

  /// Centre admissions: the centre's answer (`orders.centre_response`) —
  /// '' (not yet), 'accepted', 'declined' or 'waitlisted' — and its note.
  final String centreResponse;
  final String centreResponseNote;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const Order({
    required this.id,
    required this.code,
    required this.type,
    this.visitKind = '',
    required this.title,
    this.item = const {},
    this.slot = '',
    this.isInstant = false,
    this.durationMinutes,
    this.patient = const OrderPatient(),
    this.contactName = '',
    this.contactPhone = '',
    this.address = '',
    this.locality = '',
    this.city = '',
    this.lat,
    this.lng,
    this.lines = const [],
    this.subtotal = 0,
    this.discount = 0,
    required this.amount,
    this.paymentStatus = 'pending',
    this.paymentMethod = '',
    this.cfOrderId = '',
    this.cfPaymentId = '',
    required this.status,
    this.partnerId,
    this.paidAt,
    this.assignedAt,
    this.enRouteAt,
    this.arrivedAt,
    this.startedAt,
    this.endsAt,
    this.completedAt,
    this.report,
    this.rating,
    this.review = '',
    this.cancelReason = '',
    this.centreResponse = '',
    this.centreResponseNote = '',
    this.createdAt,
    this.updatedAt,
  });

  factory Order.fromRow(Map<String, dynamic> r) {
    final report = r['report'];
    final partner = _text(r['partner_id']);
    return Order(
      id: _text(r['id']),
      code: _text(r['code']),
      type: _typeOf(_text(r['type'])),
      visitKind: _text(r['visit_kind']),
      title: _text(r['title']),
      item: _map(r['item']),
      slot: _text(r['slot']),
      isInstant: r['is_instant'] == true,
      durationMinutes: (r['duration_minutes'] as num?)?.toInt(),
      patient: OrderPatient.fromJson(_map(r['patient'])),
      contactName: _text(r['contact_name']),
      contactPhone: _text(r['contact_phone']),
      address: _text(r['address']),
      locality: _text(r['locality']),
      city: _text(r['city']),
      lat: _double(r['lat']),
      lng: _double(r['lng']),
      lines: orderLinesFrom(r['lines']),
      subtotal: _num(r['subtotal']),
      discount: _num(r['discount']),
      amount: _num(r['amount']),
      paymentStatus: _text(r['payment_status']).isEmpty ? 'pending' : _text(r['payment_status']),
      paymentMethod: _text(r['payment_method']),
      cfOrderId: _text(r['cf_order_id']),
      cfPaymentId: _text(r['cf_payment_id']),
      status: _text(r['status']),
      partnerId: partner.isEmpty ? null : partner,
      paidAt: _date(r['paid_at']),
      assignedAt: _date(r['assigned_at']),
      enRouteAt: _date(r['en_route_at']),
      arrivedAt: _date(r['arrived_at']),
      startedAt: _date(r['started_at']),
      endsAt: _date(r['ends_at']),
      completedAt: _date(r['completed_at']),
      report: report is Map ? VisitReport.fromJson(Map<String, dynamic>.from(report)) : null,
      rating: (r['rating'] as num?)?.toInt(),
      review: _text(r['review']),
      cancelReason: _text(r['cancel_reason']),
      centreResponse: _text(r['centre_response']),
      centreResponseNote: _text(r['centre_response_note']).trim(),
      createdAt: _date(r['created_at']),
      updatedAt: _date(r['updated_at']),
    );
  }

  bool get isVisit => type == OrderType.visit;
  bool get isPaid => paymentStatus == 'paid';
  bool get isRefunded => paymentStatus == 'refunded';

  /// Money was taken at some point (refunded orders were paid first).
  bool get wasPaid => isPaid || isRefunded;

  /// A payment receipt exists once money was taken (paid, or paid then refunded).
  bool get hasReceipt => wasPaid && paidAt != null;

  /// Active & upcoming (web `isActive`): paid…in progress.
  bool get isActive => OrderStatus.active.contains(status);
  bool get isClosed => OrderStatus.closed.contains(status);

  /// An OTP is readable (rpc my_order_otp) in these states: the START code
  /// until the visit begins, then the END code while it is in progress.
  bool get showsOtp => isVisit && OrderStatus.otpVisible.contains(status);

  /// While in progress, my_order_otp returns the code that finishes the visit.
  bool get showsEndOtp => isVisit && status == OrderStatus.inProgress;

  /// The assigned partner shares their location from assignment until the visit ends.
  bool get isTrackable => isVisit && partnerId != null && OrderStatus.tracking.contains(status);

  /// 'nurse' → 'nurse', 'physiotherapist' → 'physiotherapist'… for copy.
  String get professional => switch (visitKind) {
        'doctor' => 'doctor',
        'physiotherapist' => 'physiotherapist',
        _ => 'nurse',
      };

  String get fullAddress => [address, if (!address.contains(locality)) locality, if (!address.contains(city)) city]
      .where((s) => s.trim().isNotEmpty)
      .join(', ');

  /// Medicine orders: `item.items` rows {name, pack, qty, price}.
  List<Map<String, dynamic>> get medicineItems {
    final items = item['items'];
    return items is List ? [for (final e in items) if (e is Map) Map<String, dynamic>.from(e)] : const [];
  }
}

/// Order statuses (orders.status) and the customer-facing copy for each.
abstract final class OrderStatus {
  static const awaitingPayment = 'awaiting_payment';
  static const paymentFailed = 'payment_failed';
  static const paid = 'paid';
  static const assigned = 'assigned';
  static const confirmed = 'confirmed';
  static const enRoute = 'en_route';
  static const arrived = 'arrived';
  static const inProgress = 'in_progress';
  static const completed = 'completed';
  static const cancelled = 'cancelled';

  static const otpVisible = {paid, assigned, enRoute, arrived, inProgress};
  static const tracking = {assigned, enRoute, arrived, inProgress};
  static const closed = {completed, cancelled, paymentFailed};
  static const active = {paid, assigned, confirmed, enRoute, arrived, inProgress};

  /// Short label for a badge / list row. [partnerName] is the assigned
  /// partner's display name, when known.
  static String label(Order o, {String? partnerName}) {
    final who = (partnerName ?? '').trim();
    if (!o.isVisit && !{awaitingPayment, paymentFailed, cancelled}.contains(o.status)) {
      return _nonVisitLabels[o.type]?[o.status] ?? 'Confirmed';
    }
    return switch (o.status) {
      awaitingPayment => 'Payment pending',
      paymentFailed => 'Payment failed',
      paid => o.isVisit ? 'Finding your ${o.professional}' : 'Paid · being confirmed',
      assigned => who.isNotEmpty ? '$who assigned' : '${_cap(o.professional)} assigned',
      confirmed => 'Confirmed',
      enRoute => 'On the way',
      arrived => 'Arrived',
      inProgress => o.isVisit ? 'Visit in progress' : 'In progress',
      completed => 'Completed',
      cancelled => 'Cancelled',
      _ => _cap(o.status.replaceAll('_', ' ')),
    };
  }

  /// Web `NON_VISIT_LABELS` (allcuro_web/src/state/orders.ts).
  static const _nonVisitLabels = <OrderType, Map<String, String>>{
    OrderType.centre: {paid: 'Booking received', confirmed: 'Admission confirmed', inProgress: 'Admitted', completed: 'Discharged'},
    OrderType.equipment: {paid: 'Order received', confirmed: 'Confirmed', inProgress: 'Delivered · Active rental', completed: 'Returned'},
    OrderType.medicine: {paid: 'Order placed', confirmed: 'Pharmacist verified', inProgress: 'Out for delivery', completed: 'Delivered'},
  };

  static String _cap(String s) => s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';
}

/// One row of `order_events` — the status history of an order.
@immutable
class OrderEvent {
  final String status;
  final String actor;
  final String note;
  final DateTime? createdAt;

  const OrderEvent({required this.status, this.actor = '', this.note = '', this.createdAt});

  factory OrderEvent.fromRow(Map<String, dynamic> r) => OrderEvent(
        status: _text(r['status']),
        actor: _text(r['actor']),
        note: _text(r['note']),
        createdAt: _date(r['created_at']),
      );
}

/// The assigned partner, from `partners_public`.
@immutable
class PartnerInfo {
  final String id;
  final String name;
  final String kind;
  final String photoUrl;
  final String qualification;
  final String headline;
  final int experienceYears;
  final double? rating;
  final int reviewCount;
  final String phone;

  const PartnerInfo({
    required this.id,
    required this.name,
    this.kind = '',
    this.photoUrl = '',
    this.qualification = '',
    this.headline = '',
    this.experienceYears = 0,
    this.rating,
    this.reviewCount = 0,
    this.phone = '',
  });

  factory PartnerInfo.fromRow(Map<String, dynamic> r) => PartnerInfo(
        id: _text(r['id']),
        name: _text(r['display_name']),
        kind: _text(r['kind']),
        photoUrl: _text(r['photo_url']),
        qualification: _text(r['qualification']),
        headline: _text(r['headline']),
        experienceYears: _num(r['experience_years']).toInt(),
        rating: _double(r['rating']),
        reviewCount: _num(r['review_count']).toInt(),
        // Never shown: customers reach partners through ALLCURO's care desk.
        phone: '',
      );

  String get subtitle => [
        if (qualification.isNotEmpty) qualification else if (headline.isNotEmpty) headline,
        if (experienceYears > 0) '$experienceYears yrs experience',
      ].join(' · ');
}

/// Latest GPS fix of the partner on a visit (`partner_locations`).
@immutable
class PartnerLocation {
  final double lat;
  final double lng;
  final double? heading;
  final DateTime? updatedAt;

  const PartnerLocation({required this.lat, required this.lng, this.heading, this.updatedAt});

  static PartnerLocation? fromRow(Map<String, dynamic> r) {
    final lat = _double(r['lat']);
    final lng = _double(r['lng']);
    if (lat == null || lng == null) return null;
    return PartnerLocation(lat: lat, lng: lng, heading: _double(r['heading']), updatedAt: _date(r['updated_at']));
  }
}
