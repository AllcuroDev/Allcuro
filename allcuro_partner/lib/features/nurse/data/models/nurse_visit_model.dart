import 'package:flutter/foundation.dart';

import 'visit_report.dart';

export 'visit_report.dart';

/// Where an assigned home visit is (`orders.status`, visits only — see
/// `supabase/BOOKING_FLOW.md`). The admin assigns; the partner moves it along
/// through the RPCs: en route → arrived → (patient OTP) in progress → completed.
enum VisitStatus {
  assigned('assigned', 'Assigned'),
  enRoute('en_route', 'En route'),
  arrived('arrived', 'Arrived'),
  inProgress('in_progress', 'In progress'),
  completed('completed', 'Completed'),
  cancelled('cancelled', 'Cancelled');

  final String db;
  final String label;

  const VisitStatus(this.db, this.label);

  /// Null for order statuses a partner never sees (awaiting payment…).
  static VisitStatus? fromDb(Object? value) {
    final s = '${value ?? ''}';
    if (s == 'paid') return VisitStatus.assigned; // only reachable with a partner_id mid-reassignment
    for (final v in values) {
      if (v.db == s) return v;
    }
    return null;
  }

  /// Not started yet (the "Upcoming" bucket).
  bool get isUpcoming => this == assigned || this == enRoute || this == arrived;

  bool get isFinished => this == completed || this == cancelled;

  /// While the partner's live GPS is shared with the customer. The server also
  /// accepts fixes while `assigned`, but tracking only starts on "Start travel".
  bool get sharesLocation => this == enRoute || this == arrived || this == inProgress;
}

/// A home visit assigned to this partner — one `orders` row (`type = 'visit'`).
@immutable
class NurseVisit {
  final String id;

  /// 'ALC-NUR-48213', shown to everyone.
  final String code;
  final String title;

  /// nurse | doctor | physiotherapist
  final String visitKind;
  final String slot;
  final bool isInstant;

  /// Booked length of the visit; the timer runs from the OTP.
  final int durationMinutes;

  final String patientName;
  final int? patientAge;
  final String patientGender;
  final String patientNotes;
  final String contactName;
  final String contactPhone;
  final String address;
  final String locality;
  final String city;
  final double? lat;
  final double? lng;

  final VisitStatus status;
  final DateTime? createdAt;
  final DateTime? assignedAt;
  final DateTime? enRouteAt;
  final DateTime? arrivedAt;
  final DateTime? startedAt;
  final DateTime? endsAt;
  final DateTime? completedAt;
  final String? earlyFinishReason;

  /// Vital signs & visit report, filled in after the start OTP.
  final VisitReport report;
  final int? rating;
  final String review;

  const NurseVisit({
    required this.id,
    required this.code,
    required this.title,
    this.visitKind = 'nurse',
    this.slot = '',
    this.isInstant = false,
    this.durationMinutes = 60,
    this.patientName = '',
    this.patientAge,
    this.patientGender = '',
    this.patientNotes = '',
    this.contactName = '',
    this.contactPhone = '',
    this.address = '',
    this.locality = '',
    this.city = '',
    this.lat,
    this.lng,
    this.status = VisitStatus.assigned,
    this.createdAt,
    this.assignedAt,
    this.enRouteAt,
    this.arrivedAt,
    this.startedAt,
    this.endsAt,
    this.completedAt,
    this.earlyFinishReason,
    this.report = const VisitReport(),
    this.rating,
    this.review = '',
  });

  /// Maps an `orders` row (as selected, returned by an RPC or sent by
  /// realtime). Null when it isn't a visit this app can show.
  static NurseVisit? tryFromOrder(Map<String, dynamic> row) {
    final id = row['id'];
    final status = VisitStatus.fromDb(row['status']);
    if (id is! String || status == null) return null;
    if (row['type'] != null && row['type'] != 'visit') return null;
    final patient = row['patient'] is Map ? Map<String, dynamic>.from(row['patient'] as Map) : const {};
    return NurseVisit(
      id: id,
      code: _str(row['code']),
      title: _str(row['title'], 'Home visit'),
      visitKind: _str(row['visit_kind'], 'nurse'),
      slot: _str(row['slot']),
      isInstant: row['is_instant'] == true,
      durationMinutes: _int(row['duration_minutes']) ?? 60,
      patientName: _str(patient['name']),
      patientAge: _int(patient['age']),
      patientGender: _str(patient['gender']),
      patientNotes: _str(patient['notes']),
      contactName: _str(row['contact_name']),
      contactPhone: _str(row['contact_phone']),
      address: _str(row['address']),
      locality: _str(row['locality']),
      city: _str(row['city']),
      lat: _double(row['lat']),
      lng: _double(row['lng']),
      status: status,
      createdAt: _date(row['created_at']),
      assignedAt: _date(row['assigned_at']),
      enRouteAt: _date(row['en_route_at']),
      arrivedAt: _date(row['arrived_at']),
      startedAt: _date(row['started_at']),
      endsAt: _date(row['ends_at']),
      completedAt: _date(row['completed_at']),
      earlyFinishReason: row['early_finish_reason'] as String?,
      report: VisitReport.fromJson(row['report']),
      rating: _int(row['rating']),
      review: _str(row['review']),
    );
  }

  String get displayPatientName => patientName.trim().isEmpty ? 'Patient' : patientName.trim();

  /// "62 yrs · Female", or '' when neither is known.
  String get patientSummary => [
    if (patientAge != null) '$patientAge yrs',
    if (patientGender.trim().isNotEmpty) patientGender.trim(),
  ].join(' · ');

  /// Address, locality and city, without repeats or blanks.
  String get fullAddress {
    final parts = <String>[];
    for (final p in [address, locality, city]) {
      final t = p.trim();
      if (t.isNotEmpty && !parts.any((x) => x.toLowerCase().contains(t.toLowerCase()))) parts.add(t);
    }
    return parts.join(', ');
  }

  String get area => locality.trim().isNotEmpty ? locality.trim() : city.trim();

  String get durationLabel {
    final h = durationMinutes ~/ 60;
    final m = durationMinutes % 60;
    if (h == 0) return '$m min';
    return m == 0 ? '$h hr${h == 1 ? '' : 's'}' : '$h hr $m min';
  }

  bool get hasCoordinates => lat != null && lng != null;

  /// The day it sits on in the schedule: when it started, else when it was
  /// assigned / booked (orders keep the slot as text, not a date).
  DateTime? get scheduleDate => (startedAt ?? assignedAt ?? createdAt)?.toLocal();

  /// Finishing before [endsAt] needs a reason (flagged to the admin).
  bool isEarlyAt(DateTime now) => endsAt != null && now.isBefore(endsAt!);

  static const minEarlyReasonLength = 10;

  static bool isValidEarlyReason(String? reason) => (reason ?? '').trim().length >= minEarlyReasonLength;

  /// Why "Complete visit" can't go through right now ([earlyReason] is what the
  /// partner typed, if anything), or null when it can. Same rules as the
  /// `complete_visit` RPC.
  String? completionBlocker(DateTime now, {String? earlyReason}) {
    if (status != VisitStatus.inProgress) return "Start the visit with the patient's OTP first.";
    if (!report.isComplete) return 'Complete the visit report first.';
    if (isEarlyAt(now) && !isValidEarlyReason(earlyReason)) {
      return 'The booked time isn’t over yet. Give a reason (at least $minEarlyReasonLength characters) to finish early.';
    }
    return null;
  }

  NurseVisit copyWith({VisitStatus? status, VisitReport? report}) {
    return NurseVisit(
      id: id,
      code: code,
      title: title,
      visitKind: visitKind,
      slot: slot,
      isInstant: isInstant,
      durationMinutes: durationMinutes,
      patientName: patientName,
      patientAge: patientAge,
      patientGender: patientGender,
      patientNotes: patientNotes,
      contactName: contactName,
      contactPhone: contactPhone,
      address: address,
      locality: locality,
      city: city,
      lat: lat,
      lng: lng,
      status: status ?? this.status,
      createdAt: createdAt,
      assignedAt: assignedAt,
      enRouteAt: enRouteAt,
      arrivedAt: arrivedAt,
      startedAt: startedAt,
      endsAt: endsAt,
      completedAt: completedAt,
      earlyFinishReason: earlyFinishReason,
      report: report ?? this.report,
      rating: rating,
      review: review,
    );
  }
}

String _str(Object? v, [String fallback = '']) {
  final s = v == null ? '' : '$v'.trim();
  return s.isEmpty ? fallback : s;
}

int? _int(Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}'.trim());

double? _double(Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}'.trim());

DateTime? _date(Object? v) => v == null ? null : DateTime.tryParse('$v');
