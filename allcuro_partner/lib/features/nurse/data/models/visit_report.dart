import 'package:flutter/foundation.dart';

/// The ALLCURO "Doctor & Nurse Vital Signs & Visit Report" a partner fills in
/// during a home visit, after the patient's start OTP. Mirrors the web
/// portal's `src/partner/nurse/visitReport.ts` — keep the two in sync.
///
/// Readings are kept as the text the partner typed (never prefilled); the
/// helpers below validate them for the completion check.
enum VitalInterval {
  arrival('1. Arrival baseline', 'Arrival', optional: false),
  mid('2. Mid-visit check', 'Mid-visit', optional: true),
  departure('3. Post-checkup / departure', 'Departure', optional: false);

  final String title;
  final String short;
  final bool optional;

  const VitalInterval(this.title, this.short, {required this.optional});
}

enum VitalField {
  bloodPressure('Blood pressure', 'mmHg', '120/80', core: true),
  pulse('Heart rate / pulse', 'BPM', '72', core: true),
  spo2('Oxygen saturation', 'SpO2 %', '98', core: true),
  bloodSugar('Blood sugar', 'mg/dL', '110', core: false),
  respiratoryRate('Respiratory rate', 'breaths/min', '16', core: false),
  temperature('Body temp', '°F / °C', '98.6', core: true),
  pain('Pain level', 'scale 0–10', '0–10', core: false);

  final String label;
  final String unit;
  final String hint;

  /// Required at arrival and departure.
  final bool core;

  const VitalField(this.label, this.unit, this.hint, {required this.core});
}

const pulseRhythms = ['Regular', 'Irregular'];
const sugarContexts = ['Fasting', 'Random', 'Post-meal'];

/// 'F' or 'C'.
const tempUnits = ['F', 'C'];

const servicesRendered = [
  'Doctor consultation / physical exam',
  'Medication prescribed / administered',
  'Wound care & dressing',
  'IV / injection / blood sample',
  'Catheter / stoma / tube care',
  'Post-op / elderly care check',
  'Diagnostic assessment / ECG',
  'General health & vitals monitoring',
];

/// `alert` rows are highlighted — they need follow-up by ALLCURO.
const patientConditions = [
  (label: 'Stable & comfortable', alert: false),
  (label: 'Alert & oriented x3', alert: false),
  (label: 'Dizzy / weakness', alert: false),
  (label: 'Lethargic / drowsy', alert: false),
  (label: 'Specialist referral recommended', alert: true),
  (label: 'Emergency contact / family notified', alert: true),
];

const visitAcknowledgment =
    'I confirm that the vital signs and clinical services detailed above were accurately recorded during the '
    'home visit, and a copy of this report has been provided to the patient/caregiver.';

/// One set of readings. Every value is the raw text typed; '' = not taken.
@immutable
class VitalReading {
  final Map<VitalField, String> values;
  final String pulseRhythm;
  final String sugarContext;
  final String tempUnit;

  const VitalReading({
    this.values = const {},
    this.pulseRhythm = 'Regular',
    this.sugarContext = 'Random',
    this.tempUnit = 'F',
  });

  String operator [](VitalField f) => values[f] ?? '';

  VitalReading withValue(VitalField f, String v) => copyWith(values: {...values, f: v});

  VitalReading copyWith({
    Map<VitalField, String>? values,
    String? pulseRhythm,
    String? sugarContext,
    String? tempUnit,
  }) {
    return VitalReading(
      values: values ?? this.values,
      pulseRhythm: pulseRhythm ?? this.pulseRhythm,
      sugarContext: sugarContext ?? this.sugarContext,
      tempUnit: tempUnit ?? this.tempUnit,
    );
  }

  /// The web's `VitalReading` shape: every field key, plus rhythm / context / unit.
  Map<String, dynamic> toJson() => {
    for (final f in VitalField.values) f.name: this[f],
    'pulseRhythm': pulseRhythm,
    'sugarContext': sugarContext,
    'tempUnit': tempUnit,
  };

  static VitalReading fromJson(Object? json) {
    if (json is! Map) return const VitalReading();
    String pick(String key, List<String> allowed) {
      final v = json[key];
      return allowed.contains(v) ? v as String : allowed.first;
    }

    return VitalReading(
      values: {
        for (final f in VitalField.values)
          if (json[f.name] != null && '${json[f.name]}'.isNotEmpty) f: '${json[f.name]}',
      },
      pulseRhythm: pick('pulseRhythm', pulseRhythms),
      sugarContext: pick('sugarContext', const ['Random', 'Fasting', 'Post-meal']),
      tempUnit: pick('tempUnit', tempUnits),
    );
  }

  /// Why the reading for [f] isn't plausible, or null when it's fine (or empty).
  String? errorFor(VitalField f) => vitalError(f, this[f], tempUnit: tempUnit);

  /// Every filled-in reading is plausible.
  bool get isValid => VitalField.values.every((f) => errorFor(f) == null);

  /// BP, pulse, SpO2 and temperature are taken (and everything filled is plausible).
  bool get isCoreComplete => isValid && VitalField.values.where((f) => f.core).every((f) => this[f].trim().isNotEmpty);

  /// "120/80", "72 • Regular", "98.6 °F" … for the read-only report; '—' when not taken.
  String formatted(VitalField f) {
    final v = this[f].trim();
    if (v.isEmpty) return '—';
    return switch (f) {
      VitalField.pulse => '$v • $pulseRhythm',
      VitalField.spo2 => '$v%',
      VitalField.bloodSugar => '$v ($sugarContext)',
      VitalField.temperature => '$v °$tempUnit',
      VitalField.pain => '$v / 10',
      _ => v,
    };
  }
}

double? _num(String s) => RegExp(r'^\d+(\.\d+)?$').hasMatch(s) ? double.parse(s) : null;

bool _int(String s, int lo, int hi) {
  final v = _num(s);
  return v != null && v == v.roundToDouble() && v >= lo && v <= hi;
}

/// Why [value] isn't a plausible reading for [field], or null when it's fine (or empty).
String? vitalError(VitalField field, String value, {String tempUnit = 'F'}) {
  final s = value.trim();
  if (s.isEmpty) return null;
  switch (field) {
    case VitalField.bloodPressure:
      final m = RegExp(r'^(\d{2,3})\s*/\s*(\d{2,3})$').firstMatch(s);
      if (m == null) return 'Use systolic/diastolic, e.g. 120/80';
      final sys = int.parse(m[1]!);
      final dia = int.parse(m[2]!);
      if (sys < 60 || sys > 260 || dia < 30 || dia > 160 || sys <= dia) return 'Check the reading';
      return null;
    case VitalField.pulse:
      return _int(s, 30, 220) ? null : '30–220 bpm';
    case VitalField.spo2:
      return _int(s, 50, 100) ? null : '50–100 %';
    case VitalField.bloodSugar:
      return _int(s, 20, 600) ? null : '20–600 mg/dL';
    case VitalField.respiratoryRate:
      return _int(s, 5, 60) ? null : '5–60 / min';
    case VitalField.temperature:
      final v = _num(s);
      if (tempUnit == 'F') return v != null && v >= 90 && v <= 110 ? null : '90–110 °F';
      return v != null && v >= 32 && v <= 43.5 ? null : '32–43.5 °C';
    case VitalField.pain:
      return _int(s, 0, 10) ? null : '0–10';
  }
}

@immutable
class VisitReport {
  final Map<VitalInterval, VitalReading> vitals;
  final Set<String> services;
  final Set<String> conditions;
  final String notes;

  /// Typed name of the attending doctor / nurse / physio, and when it was signed.
  final String partnerSignature;
  final DateTime? partnerSignedAt;

  /// Typed name of the patient / caregiver, and when it was signed.
  final String patientSignature;
  final DateTime? patientSignedAt;
  final DateTime? updatedAt;

  const VisitReport({
    this.vitals = const {},
    this.services = const {},
    this.conditions = const {},
    this.notes = '',
    this.partnerSignature = '',
    this.partnerSignedAt,
    this.patientSignature = '',
    this.patientSignedAt,
    this.updatedAt,
  });

  /// Same keys as the web's `VisitReport` (`allcuro_web/src/partner/nurse/visitReport.ts`):
  /// timestamps are epoch milliseconds or null. Stored in `orders.report`.
  Map<String, dynamic> toJson() => {
    'vitals': {for (final i in VitalInterval.values) i.name: reading(i).toJson()},
    'services': services.toList(),
    'conditions': conditions.toList(),
    'notes': notes,
    'partnerSignature': partnerSignature,
    'partnerSignedAt': partnerSignedAt?.millisecondsSinceEpoch,
    'patientSignature': patientSignature,
    'patientSignedAt': patientSignedAt?.millisecondsSinceEpoch,
    'updatedAt': updatedAt?.millisecondsSinceEpoch,
  };

  /// Reads `orders.report` (null / malformed → an empty report).
  static VisitReport fromJson(Object? json) {
    if (json is! Map) return const VisitReport();
    final vitals = json['vitals'] is Map ? json['vitals'] as Map : const {};
    Set<String> strings(Object? v) => v is List ? {for (final e in v) if (e is String) e} : <String>{};
    return VisitReport(
      vitals: {
        for (final i in VitalInterval.values)
          if (vitals[i.name] is Map) i: VitalReading.fromJson(vitals[i.name]),
      },
      services: strings(json['services']),
      conditions: strings(json['conditions']),
      notes: json['notes'] is String ? json['notes'] as String : '',
      partnerSignature: json['partnerSignature'] is String ? json['partnerSignature'] as String : '',
      partnerSignedAt: _epoch(json['partnerSignedAt']),
      patientSignature: json['patientSignature'] is String ? json['patientSignature'] as String : '',
      patientSignedAt: _epoch(json['patientSignedAt']),
      updatedAt: _epoch(json['updatedAt']),
    );
  }

  static DateTime? _epoch(Object? v) => v is num ? DateTime.fromMillisecondsSinceEpoch(v.toInt()) : null;

  VitalReading reading(VitalInterval i) => vitals[i] ?? const VitalReading();

  VisitReport withReading(VitalInterval i, VitalReading r) => copyWith(vitals: {...vitals, i: r});

  /// Signing with an empty name clears the timestamp.
  VisitReport signedByPartner(String name) => VisitReport(
    vitals: vitals,
    services: services,
    conditions: conditions,
    notes: notes,
    partnerSignature: name,
    partnerSignedAt: name.trim().isEmpty ? null : DateTime.now(),
    patientSignature: patientSignature,
    patientSignedAt: patientSignedAt,
    updatedAt: updatedAt,
  );

  VisitReport signedByPatient(String name) => VisitReport(
    vitals: vitals,
    services: services,
    conditions: conditions,
    notes: notes,
    partnerSignature: partnerSignature,
    partnerSignedAt: partnerSignedAt,
    patientSignature: name,
    patientSignedAt: name.trim().isEmpty ? null : DateTime.now(),
    updatedAt: updatedAt,
  );

  VisitReport copyWith({
    Map<VitalInterval, VitalReading>? vitals,
    Set<String>? services,
    Set<String>? conditions,
    String? notes,
    DateTime? updatedAt,
  }) {
    return VisitReport(
      vitals: vitals ?? this.vitals,
      services: services ?? this.services,
      conditions: conditions ?? this.conditions,
      notes: notes ?? this.notes,
      partnerSignature: partnerSignature,
      partnerSignedAt: partnerSignedAt,
      patientSignature: patientSignature,
      patientSignedAt: patientSignedAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  /// What still blocks "Complete visit", in the order the form shows it. Empty = ready.
  List<String> get missing => [
    if (!reading(VitalInterval.arrival).isCoreComplete) 'Arrival vitals (BP, pulse, SpO2, temperature)',
    if (!reading(VitalInterval.mid).isValid) 'Fix the mid-visit readings',
    if (!reading(VitalInterval.departure).isCoreComplete) 'Departure vitals (BP, pulse, SpO2, temperature)',
    if (services.isEmpty) 'At least one service rendered',
    if (conditions.isEmpty) 'Patient condition',
    if (partnerSignature.trim().length < 2) 'Your name (attending signature)',
    if (patientSignature.trim().length < 2) 'Patient / caregiver name',
  ];

  bool get isComplete => missing.isEmpty;
}
