/// Reference lists for nurses who verify with their State Nursing Council
/// registration instead of an NUID. Mirrors `allcuro_web/src/partner/auth/data.ts`
/// (`STATE_NURSING_COUNCILS`, `NURSE_REGISTRATION_TYPES`) — keep them in sync.
library;

/// How a nurse proves their registration at sign-up.
enum NurseVerifyMethod {
  /// Nurse Unique ID, looked up live in the INC NRTS register.
  nuid,

  /// State Nursing Council registration number + certificate, checked by hand.
  stateCouncil,
}

class NursingCouncil {
  /// State / UT code, e.g. "KA". `OTHER` = not in the list (name typed in).
  final String code;
  final String name;

  const NursingCouncil(this.code, this.name);

  bool get isOther => code == otherCode;

  static const otherCode = 'OTHER';
}

/// The State Nursing / Nurses & Midwives Registration Councils recognised by
/// the Indian Nursing Council. UTs without their own council (Chandigarh,
/// Ladakh, Andaman & Nicobar, DNH & DD, Lakshadweep) register with a
/// neighbouring state's council, so they pick that council or "Other".
const stateNursingCouncils = <NursingCouncil>[
  NursingCouncil('AP', 'Andhra Pradesh Nurses & Midwives Council'),
  NursingCouncil('AR', 'Arunachal Pradesh Nursing Council'),
  NursingCouncil('AS', "Assam Nurses', Midwives' & Health Visitors' Council"),
  NursingCouncil('BR', 'Bihar Nurses Registration Council'),
  NursingCouncil('CG', 'Chhattisgarh Nursing Council'),
  NursingCouncil('DL', 'Delhi Nursing Council'),
  NursingCouncil('GA', 'Goa Nursing Council'),
  NursingCouncil('GJ', 'Gujarat Nursing Council'),
  NursingCouncil('HR', 'Haryana Nurses & Nurse-Midwives Council'),
  NursingCouncil('HP', 'Himachal Pradesh Nurses Registration Council'),
  NursingCouncil('JK', 'Jammu & Kashmir Nursing Council'),
  NursingCouncil('JH', 'Jharkhand Nurses Registration Council'),
  NursingCouncil('KA', 'Karnataka State Nursing Council'),
  NursingCouncil('KL', 'Kerala Nurses & Midwives Council'),
  NursingCouncil('MP', 'Madhya Pradesh Nurses Registration Council'),
  NursingCouncil('MH', 'Maharashtra Nursing Council'),
  NursingCouncil('MN', 'Manipur Nursing Council'),
  NursingCouncil('ML', 'Meghalaya Nursing Council'),
  NursingCouncil('MZ', 'Mizoram Nursing Council'),
  NursingCouncil('NL', 'Nagaland Nursing Council'),
  NursingCouncil('OD', 'Odisha Nurses & Midwives Council'),
  NursingCouncil('PY', 'Puducherry Nursing Council'),
  NursingCouncil('PB', 'Punjab Nurses Registration Council'),
  NursingCouncil('RJ', 'Rajasthan Nursing Council'),
  NursingCouncil('SK', 'Sikkim Nursing Council'),
  NursingCouncil('TN', 'Tamil Nadu Nurses & Midwives Council'),
  NursingCouncil('TS', 'Telangana Nursing Council'),
  NursingCouncil('TR', 'Tripura Nursing Council'),
  NursingCouncil('UP', 'Uttar Pradesh Nurses & Midwives Council'),
  NursingCouncil('UK', 'Uttarakhand Nurses & Midwives Council'),
  NursingCouncil('WB', 'West Bengal Nursing Council'),
  NursingCouncil(NursingCouncil.otherCode, 'Other council (not listed)'),
];

/// A nursing qualification and the register category a State Council enters
/// it under (INC: RN & RM for GNM / B.Sc, RANM for ANM, RLHV for LHV).
class NurseRegistrationType {
  final String code;

  /// Short label, also stored as the nurse's qualification — e.g. "GNM".
  final String label;
  final String description;

  /// Register category printed on the certificate, e.g. "RN & RM".
  final String category;

  const NurseRegistrationType(this.code, this.label, this.description, this.category);

  /// "Other": the nurse types their registration type / qualification.
  bool get isOther => code == otherCode;

  static const otherCode = 'OTHER';

  String get display => isOther ? '$label — $description' : '$label — $description ($category)';
}

const nurseRegistrationTypes = <NurseRegistrationType>[
  NurseRegistrationType('ANM', 'ANM', 'Auxiliary Nurse Midwife', 'RANM'),
  NurseRegistrationType('GNM', 'GNM', 'General Nursing & Midwifery', 'RN & RM'),
  NurseRegistrationType('BSC', 'B.Sc Nursing', 'Bachelor of Science in Nursing', 'RN & RM'),
  NurseRegistrationType('PBBSC', 'Post Basic B.Sc Nursing', 'Post Basic B.Sc (after GNM)', 'RN & RM'),
  NurseRegistrationType('MSC', 'M.Sc Nursing', 'Master of Science in Nursing', 'RN & RM'),
  NurseRegistrationType('LHV', 'LHV', 'Lady Health Visitor', 'RLHV'),
  NurseRegistrationType(NurseRegistrationType.otherCode, 'Other', 'not listed, type it in', ''),
];
