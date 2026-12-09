import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/partner_remote.dart';
import '../../../core/provider_role.dart';
import '../../../core/ui/pick_photo.dart';
import '../../../core/verification_status.dart';
import '../../centre/data/centre_inventory_remote.dart';
import '../../centre/data/models/bed_slot.dart';
import '../../centre/data/models/equipment_item.dart';
import '../../centre/data/models/room.dart';
import '../../centre/data/models/staff_member.dart';
import '../../identity/presentation/identity_verification_view_model.dart'
    show nursingCertificateDocId, physioCertificateDocId;
import 'auth_view_model.dart';

class BankAccountInfo {
  final String bankName;
  final String accountNumber;
  final String ifscCode;
  final String accountHolderName;
  final String accountType; // 'Current' | 'Savings'
  final String panNumber;
  final bool isVerified;

  const BankAccountInfo({
    this.bankName = '',
    this.accountNumber = '',
    this.ifscCode = '',
    this.accountHolderName = '',
    this.accountType = 'Current Account',
    this.panNumber = '',
    this.isVerified = false,
  });

  static const empty = BankAccountInfo(
    bankName: '',
    accountNumber: '',
    ifscCode: '',
    accountHolderName: '',
    accountType: 'Current Account',
    panNumber: '',
    isVerified: false,
  );

  bool get isConfigured =>
      accountNumber.trim().isNotEmpty &&
      ifscCode.trim().isNotEmpty &&
      accountHolderName.trim().isNotEmpty;
}

class ComplianceDocItem {
  final String id;
  final String title;
  final String docType;
  final String fileName;
  final String expiry;
  final bool isUploaded;
  final bool isVerified;

  /// A required document type the partner hasn't uploaded yet. The titles
  /// are reference content; upload / verification state starts false.
  const ComplianceDocItem({
    required this.id,
    required this.title,
    required this.docType,
    this.fileName = '',
    this.expiry = 'Not uploaded yet',
    this.isUploaded = false,
    this.isVerified = false,
  });
}

/// Nurse / doctor document ids — [PartnerOnboardingState] derives setup
/// progress from them. Same ids as the web portal (`src/partner/nurse/data.ts`),
/// since both write `partners.details.documents`.
const nurseDegreeDocId = 'nd-3';
const nurseMedicalDocId = 'nd-med';

/// Required document types (reference content) — all start not uploaded.
const _centreRequiredDocs = [
  ComplianceDocItem(id: 'cd-1', title: 'Clinical Establishment Act Licence (CEA)', docType: 'cea_license'),
  ComplianceDocItem(id: 'cd-2', title: 'Fire Safety NOC Certificate', docType: 'fire_noc'),
  ComplianceDocItem(id: 'cd-3', title: 'Biomedical Waste Authorisation', docType: 'biowaste_noc'),
  ComplianceDocItem(id: 'cd-4', title: 'Building & Ward Inspection Photos', docType: 'facility_photos'),
];

// Aadhaar and NUID / council registration are verified at sign-up (the
// registration certificate uploaded there is listed with these once loaded —
// see [_signupCertificateIds]). Both of these are optional for review.
const _nurseOptionalDocs = [
  ComplianceDocItem(id: nurseDegreeDocId, title: 'Nursing Degree / GNM Diploma Certificate', docType: 'degree_certificate'),
  ComplianceDocItem(id: nurseMedicalDocId, title: 'Medical Fitness & TB Screening Report', docType: 'medical_fitness'),
];

/// Registration certificates uploaded during sign-up (state-council nurses,
/// physiotherapists). Shown in the Documents section once loaded.
const _signupCertificateIds = [nursingCertificateDocId, physioCertificateDocId];

class PartnerOnboardingState {
  final BankAccountInfo bankAccount;
  final List<Room> rooms;
  final List<StaffMember> staffMembers;
  final List<EquipmentItem> equipmentList;
  final List<ComplianceDocItem> centreComplianceDocs;
  final List<ComplianceDocItem> nurseDocs;
  final List<String> nurseSkills;
  final double nurseHourlyRate;
  final double nurseDailyRate;
  final bool nursePoliceConsentDone;

  const PartnerOnboardingState({
    required this.bankAccount,
    required this.rooms,
    required this.staffMembers,
    required this.equipmentList,
    required this.centreComplianceDocs,
    required this.nurseDocs,
    required this.nurseSkills,
    required this.nurseHourlyRate,
    required this.nurseDailyRate,
    required this.nursePoliceConsentDone,
  });

  /// A partner who hasn't added anything yet.
  static const initial = PartnerOnboardingState(
    bankAccount: BankAccountInfo.empty,
    rooms: [],
    staffMembers: [],
    equipmentList: [],
    centreComplianceDocs: _centreRequiredDocs,
    nurseDocs: _nurseOptionalDocs,
    nurseSkills: [],
    nurseHourlyRate: 0,
    nurseDailyRate: 0,
    nursePoliceConsentDone: false,
  );

  bool _nurseDocUploaded(String id) => nurseDocs.any((d) => d.id == id && d.isUploaded);

  // Calculate Centre Steps
  bool get centreEntityDone => true; // Finished at initial 3-step signup
  bool get centreDocsDone => centreComplianceDocs.where((d) => d.isUploaded).length >= 3;
  bool get centreBankDone => bankAccount.isConfigured;
  bool get centreRoomsDone => rooms.isNotEmpty;
  bool get centreStaffDone => staffMembers.isNotEmpty;
  bool get centreEquipmentDone => equipmentList.isNotEmpty;

  int get centreCompletedStepsCount {
    int c = 0;
    if (centreEntityDone) c++;
    if (centreDocsDone) c++;
    if (centreBankDone) c++;
    if (centreRoomsDone) c++;
    if (centreStaffDone) c++;
    if (centreEquipmentDone) c++;
    return c;
  }

  double get centreCompletionPercentage => centreCompletedStepsCount / 6.0;

  bool get canSubmitCentreForReview =>
      centreEntityDone && centreDocsDone && centreBankDone && centreRoomsDone;

  // Calculate Nurse Steps
  bool get nurseProfileDone => true; // Finished at initial 3-step signup
  /// Optional: any document on file — the registration certificate from
  /// sign-up, degree / diploma, or the medical fitness & TB report (all in the
  /// one Documents step).
  bool get nurseDocsDone =>
      _nurseDocUploaded(nurseDegreeDocId) ||
      _nurseDocUploaded(nurseMedicalDocId) ||
      _signupCertificateIds.any(_nurseDocUploaded);
  bool get nurseBankDone => bankAccount.isConfigured;
  bool get nurseSkillsDone => nurseSkills.isNotEmpty;
  bool get nursePoliceDone => nursePoliceConsentDone;

  int get nurseCompletedStepsCount {
    int c = 0;
    if (nurseProfileDone) c++;
    if (nurseDocsDone) c++;
    if (nurseBankDone) c++;
    if (nurseSkillsDone) c++;
    if (nursePoliceDone) c++;
    return c;
  }

  /// Steps on the nurse checklist: identity, bank, documents, skills, police.
  static const nurseStepCount = 5;

  double get nurseCompletionPercentage => nurseCompletedStepsCount / nurseStepCount;

  /// Only identity (done at sign-up) and bank details are required; documents,
  /// medical fitness, skills / availability and the police check are optional.
  bool get canSubmitNurseForReview => nurseProfileDone && nurseBankDone;

  PartnerOnboardingState copyWith({
    BankAccountInfo? bankAccount,
    List<Room>? rooms,
    List<StaffMember>? staffMembers,
    List<EquipmentItem>? equipmentList,
    List<ComplianceDocItem>? centreComplianceDocs,
    List<ComplianceDocItem>? nurseDocs,
    List<String>? nurseSkills,
    double? nurseHourlyRate,
    double? nurseDailyRate,
    bool? nursePoliceConsentDone,
  }) {
    return PartnerOnboardingState(
      bankAccount: bankAccount ?? this.bankAccount,
      rooms: rooms ?? this.rooms,
      staffMembers: staffMembers ?? this.staffMembers,
      equipmentList: equipmentList ?? this.equipmentList,
      centreComplianceDocs: centreComplianceDocs ?? this.centreComplianceDocs,
      nurseDocs: nurseDocs ?? this.nurseDocs,
      nurseSkills: nurseSkills ?? this.nurseSkills,
      nurseHourlyRate: nurseHourlyRate ?? this.nurseHourlyRate,
      nurseDailyRate: nurseDailyRate ?? this.nurseDailyRate,
      nursePoliceConsentDone: nursePoliceConsentDone ?? this.nursePoliceConsentDone,
    );
  }
}

final partnerOnboardingProvider =
    StateNotifierProvider<PartnerOnboardingNotifier, PartnerOnboardingState>((ref) {
  // A new sign-in or role starts fresh and re-loads from that role's row.
  ref.watch(authViewModelProvider.select((s) => (s.valueOrNull?.isLoggedIn, s.valueOrNull?.role)));
  return PartnerOnboardingNotifier(ref);
});

class PartnerOnboardingNotifier extends StateNotifier<PartnerOnboardingState> {
  final Ref ref;

  /// Everything partner-entered (rooms, staff, equipment, documents, bank,
  /// skills) starts empty / not uploaded — the partner adds it. For nurses and
  /// doctors it's then filled from their `public.partners` row, and every
  /// change is written back to it. A centre's rooms, staff and equipment load
  /// from `centre_rooms` / `centre_staff` / `centre_equipment` and every add,
  /// remove and bed toggle is written through (local only in demo builds).
  PartnerOnboardingNotifier(this.ref) : super(PartnerOnboardingState.initial) {
    unawaited(_hydrate());
    if (_isCentre) _syncInventory(_hydrateCentre);
  }

  // ---- centre inventory write-through ------------------------------------

  String? _centrePartnerId;

  /// Local id (e.g. 'r-1733…' from the add dialog) → the row's uuid once
  /// inserted, so queued removes / toggles reach the right row.
  final Map<String, String> _remoteIds = {};

  /// Inventory writes run one at a time, in order.
  Future<void> _inventoryChain = Future.value();

  static final _uuid = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$', caseSensitive: false);

  bool get _isCentre => ref.read(authViewModelProvider).valueOrNull?.role == ProviderRole.centre;

  String? _remoteIdOf(String id) => _remoteIds[id] ?? (_uuid.hasMatch(id) ? id : null);

  void _syncInventory(Future<void> Function(String partnerId) op) {
    if (!_isCentre || !CentreInventoryRemote.isAvailable) return;
    _inventoryChain = _inventoryChain
        .then((_) async {
          final partnerId = _centrePartnerId ??= await CentreInventoryRemote.partnerId();
          if (partnerId == null || !mounted) return;
          await op(partnerId);
        })
        .catchError((Object e) => debugPrint('[centre] inventory sync failed: $e'));
  }

  /// Loads the centre's saved rooms / staff / equipment, keeping anything
  /// added locally that isn't saved yet.
  Future<void> _hydrateCentre(String partnerId) async {
    final inventory = await CentreInventoryRemote.load(partnerId);
    if (inventory == null || !mounted) return;
    List<T> merge<T>(List<T> loaded, List<T> local, String Function(T) id) {
      final ids = {for (final x in loaded) id(x)};
      return [...loaded, ...local.where((x) => !ids.contains(id(x)))];
    }

    state = state.copyWith(
      rooms: merge(inventory.rooms, state.rooms, (r) => r.id),
      staffMembers: merge(inventory.staff, state.staffMembers, (s) => s.id),
      equipmentList: merge(inventory.equipment, state.equipmentList, (e) => e.id),
    );
  }

  Timer? _rateDebounce;

  /// The active visit-based role (nurse / doctor), or null for a centre.
  ProviderRole? get _practitionerRole {
    final role = ref.read(authViewModelProvider).valueOrNull?.role;
    return role != null && role.usesNurseShell ? role : null;
  }

  /// The active role (nurse / doctor / centre), or null before one is picked.
  ProviderRole? get _activeRole => ref.read(authViewModelProvider).valueOrNull?.role;

  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  /// The required document, marked uploaded from what was actually uploaded
  /// (`partners.details.documents[id]`) — like the web portal's `centreDocs`.
  static ComplianceDocItem _withUpload(ComplianceDocItem d, Map<String, dynamic> docs) {
    final up = UploadedDoc.fromJson(docs[d.id]);
    if (up == null) return d;
    final when = up.uploadedAt.toLocal();
    return ComplianceDocItem(
      id: d.id,
      title: d.title,
      docType: d.docType,
      fileName: up.fileName,
      expiry: 'Uploaded ${when.day} ${_months[when.month - 1]} ${when.year}',
      isUploaded: true,
    );
  }

  static BankAccountInfo? _bankFrom(Object? raw) {
    final bank = (raw as Map?)?.cast<String, dynamic>();
    if (bank == null) return null;
    return BankAccountInfo(
      bankName: '${bank['bankName'] ?? ''}',
      accountNumber: '${bank['account'] ?? ''}',
      ifscCode: '${bank['ifsc'] ?? ''}',
      accountHolderName: '${bank['holder'] ?? ''}',
      accountType: '${bank['accountType'] ?? 'Savings Account'}',
      panNumber: '${bank['pan'] ?? ''}',
    );
  }

  /// Loads bank and uploaded documents from the row — plus skills, rate and
  /// consent for nurses / doctors, and compliance documents for a centre.
  Future<void> _hydrate() async {
    final role = _activeRole;
    if (role == null) return;
    final row = await PartnerRemote.fetch(role);
    if (row == null || !mounted) return;
    final details = (row['details'] as Map?)?.cast<String, dynamic>() ?? const {};
    final docs = (details['documents'] as Map?)?.cast<String, dynamic>() ?? const {};
    if (!role.usesNurseShell) {
      state = state.copyWith(
        bankAccount: _bankFrom(row['bank']),
        centreComplianceDocs: [for (final d in state.centreComplianceDocs) _withUpload(d, docs)],
      );
      return;
    }
    final skills = (row['skills'] as List?)?.whereType<String>().toList() ?? const <String>[];

    state = state.copyWith(
      nurseSkills: skills.isEmpty ? null : List.unmodifiable(skills),
      nurseDailyRate: (details['dailyRate'] as num?)?.toDouble(),
      nursePoliceConsentDone: details['policeConsent'] == true || details['backgroundConsent'] == true,
      bankAccount: _bankFrom(row['bank']),
      nurseDocs: [
        for (final id in _signupCertificateIds)
          if (UploadedDoc.fromJson(docs[id]) case final up?)
            ComplianceDocItem(
              id: id,
              title: 'Registration Certificate (added at sign-up)',
              docType: 'registration_certificate',
              fileName: up.fileName,
              expiry: 'Uploaded',
              isUploaded: true,
            ),
        for (final d in _nurseOptionalDocs)
          if (UploadedDoc.fromJson(docs[d.id]) case final up?)
            ComplianceDocItem(
              id: d.id,
              title: d.title,
              docType: d.docType,
              fileName: up.fileName,
              expiry: 'Uploaded',
              isUploaded: true,
            )
          else
            d,
      ],
    );
  }

  @override
  void dispose() {
    _rateDebounce?.cancel();
    super.dispose();
  }

  void setNurseSkills(List<String> skills) {
    state = state.copyWith(nurseSkills: List.unmodifiable(skills));
    final role = _practitionerRole;
    if (role != null) {
      unawaited(PartnerRemote.saveQuietly(role, fields: {'skills': skills}, details: {'skills': skills}));
    }
  }

  /// The partner's expected daily rate — a hint for the admin, who sets the
  /// actual customer price. Saved after typing pauses.
  void setNurseDailyRate(double rate) {
    state = state.copyWith(nurseDailyRate: rate);
    final role = _practitionerRole;
    if (role == null) return;
    _rateDebounce?.cancel();
    _rateDebounce = Timer(const Duration(milliseconds: 800), () {
      unawaited(PartnerRemote.saveQuietly(role, details: {'dailyRate': rate}));
    });
  }

  void setNursePoliceConsent(bool consented) {
    state = state.copyWith(nursePoliceConsentDone: consented);
    final role = _practitionerRole;
    if (role != null) unawaited(PartnerRemote.saveQuietly(role, details: {'policeConsent': consented}));
  }

  /// Bank update — saved to `partners.bank` for every role (centres too, like
  /// the web portal).
  void updateBankAccount(BankAccountInfo bank) {
    state = state.copyWith(bankAccount: bank);
    final role = _activeRole;
    if (role == null) return;
    unawaited(
      PartnerRemote.saveQuietly(
        role,
        fields: {
          'bank': {
            'holder': bank.accountHolderName,
            'account': bank.accountNumber,
            'ifsc': bank.ifscCode,
            'bankName': bank.bankName,
            'accountType': bank.accountType,
            'pan': bank.panNumber,
          },
        },
      ),
    );
  }

  /// Uploads a nurse / doctor document to the private `kyc-documents` bucket
  /// and records it on the partner row for the admin. Throws
  /// [PartnerSaveException] if the upload or save fails.
  Future<void> uploadPractitionerDoc(ComplianceDocItem doc, PickedPhoto file) async {
    final role = _practitionerRole;
    if (role == null) return;
    final uploaded = await PartnerRemote.uploadDocument(
      role: role,
      docId: doc.id,
      bytes: file.bytes,
      fileName: file.fileName,
    );
    await PartnerRemote.save(role, details: {
      'documents': {doc.id: uploaded.toJson()},
    });
    markDocUploaded(docId: doc.id, isCentre: false, fileName: file.fileName);
  }

  /// Uploads a centre compliance document to the private `kyc-documents`
  /// bucket and records it in `partners.details.documents[doc.id]` for the
  /// admin (web: `uploadPartnerDocument`). Throws [PartnerSaveException].
  Future<void> uploadCentreDoc(ComplianceDocItem doc, PickedPhoto file) async {
    final uploaded = await PartnerRemote.uploadDocument(
      role: ProviderRole.centre,
      docId: doc.id,
      bytes: file.bytes,
      fileName: file.fileName,
    );
    await PartnerRemote.save(ProviderRole.centre, details: {
      'documents': {doc.id: uploaded.toJson()},
    });
    if (!mounted) return;
    state = state.copyWith(
      centreComplianceDocs: [
        for (final d in state.centreComplianceDocs)
          d.id == doc.id ? _withUpload(d, {doc.id: uploaded.toJson()}) : d,
      ],
    );
  }

  // Room additions & edits
  void addRoom(Room room) {
    final sortOrder = state.rooms.length;
    state = state.copyWith(rooms: [...state.rooms, room]);
    _syncInventory((partnerId) async {
      final id = await CentreInventoryRemote.insertRoom(partnerId, room, sortOrder);
      if (id == null || !mounted) return;
      _remoteIds[room.id] = id;
      state = state.copyWith(rooms: [for (final r in state.rooms) r.id == room.id ? r.copyWith(id: id) : r]);
    });
  }

  /// Saves an edited room (ward, number, rate, amenities, beds).
  void updateRoom(Room room) {
    state = state.copyWith(rooms: [for (final r in state.rooms) r.id == room.id ? room : r]);
    _syncInventory((partnerId) async {
      final id = _remoteIdOf(room.id);
      if (id == null) return;
      final current = state.rooms.where((r) => r.id == id || r.id == room.id).firstOrNull;
      if (current != null) await CentreInventoryRemote.updateRoom(partnerId, id, current);
    });
  }

  void removeRoom(String roomId) {
    state = state.copyWith(
      rooms: state.rooms.where((r) => r.id != roomId).toList(),
    );
    _syncInventory((_) async {
      final id = _remoteIdOf(roomId);
      if (id != null) await CentreInventoryRemote.delete('centre_rooms', id);
    });
  }

  void toggleBedStatus(String roomId, String bedId) {
    final updatedRooms = state.rooms.map((room) {
      if (room.id != roomId) return room;
      final updatedBeds = room.beds.map((bed) {
        if (bed.id != bedId) return bed;
        return BedSlot(id: bed.id, label: bed.label, occupied: !bed.occupied);
      }).toList();
      return room.copyWith(beds: updatedBeds);
    }).toList();
    state = state.copyWith(rooms: updatedRooms);
    _syncInventory((_) async {
      final id = _remoteIdOf(roomId);
      if (id == null) return;
      // Send the beds as they are now, so quick successive taps end in the right state.
      final room = state.rooms.where((r) => r.id == id || r.id == roomId).firstOrNull;
      if (room != null) await CentreInventoryRemote.updateBeds(id, room.beds);
    });
  }

  // Staff additions & edits
  void addStaffMember(StaffMember staff) {
    state = state.copyWith(staffMembers: [...state.staffMembers, staff]);
    _syncInventory((partnerId) async {
      final id = await CentreInventoryRemote.insertStaff(partnerId, staff);
      if (id == null || !mounted) return;
      _remoteIds[staff.id] = id;
      state = state.copyWith(
        staffMembers: [for (final s in state.staffMembers) s.id == staff.id ? s.copyWith(id: id) : s],
      );
    });
  }

  void updateStaffMember(StaffMember staff) {
    state = state.copyWith(staffMembers: [for (final s in state.staffMembers) s.id == staff.id ? staff : s]);
    _syncInventory((partnerId) async {
      final id = _remoteIdOf(staff.id);
      if (id == null) return;
      final current = state.staffMembers.where((s) => s.id == id || s.id == staff.id).firstOrNull;
      if (current != null) await CentreInventoryRemote.updateStaff(partnerId, id, current);
    });
  }

  void removeStaffMember(String staffId) {
    state = state.copyWith(
      staffMembers: state.staffMembers.where((s) => s.id != staffId).toList(),
    );
    _syncInventory((_) async {
      final id = _remoteIdOf(staffId);
      if (id != null) await CentreInventoryRemote.delete('centre_staff', id);
    });
  }

  // Equipment additions & edits
  void addEquipmentItem(EquipmentItem item) {
    state = state.copyWith(equipmentList: [...state.equipmentList, item]);
    _syncInventory((partnerId) async {
      final id = await CentreInventoryRemote.insertEquipment(partnerId, item);
      if (id == null || !mounted) return;
      _remoteIds[item.id] = id;
      state = state.copyWith(
        equipmentList: [for (final e in state.equipmentList) e.id == item.id ? e.copyWith(id: id) : e],
      );
    });
  }

  void updateEquipmentItem(EquipmentItem item) {
    state = state.copyWith(equipmentList: [for (final e in state.equipmentList) e.id == item.id ? item : e]);
    _syncInventory((partnerId) async {
      final id = _remoteIdOf(item.id);
      if (id == null) return;
      final current = state.equipmentList.where((e) => e.id == id || e.id == item.id).firstOrNull;
      if (current != null) await CentreInventoryRemote.updateEquipment(partnerId, id, current);
    });
  }

  /// "Available for rent" ↔ "Paused" (`centre_equipment.is_available`).
  void toggleEquipmentAvailable(String itemId) {
    final item = state.equipmentList.where((e) => e.id == itemId).firstOrNull;
    if (item != null) updateEquipmentItem(item.copyWith(isAvailable: !item.isAvailable));
  }

  void removeEquipmentItem(String itemId) {
    state = state.copyWith(
      equipmentList: state.equipmentList.where((e) => e.id != itemId).toList(),
    );
    _syncInventory((_) async {
      final id = _remoteIdOf(itemId);
      if (id != null) await CentreInventoryRemote.delete('centre_equipment', id);
    });
  }

  // Compliance doc upload simulation
  void markDocUploaded({required String docId, required bool isCentre, required String fileName}) {
    if (isCentre) {
      final updated = state.centreComplianceDocs.map((d) {
        if (d.id != docId) return d;
        return ComplianceDocItem(
          id: d.id,
          title: d.title,
          docType: d.docType,
          fileName: fileName,
          expiry: 'Uploaded just now',
          isUploaded: true,
          isVerified: false,
        );
      }).toList();
      state = state.copyWith(centreComplianceDocs: updated);
    } else {
      final updated = state.nurseDocs.map((d) {
        if (d.id != docId) return d;
        return ComplianceDocItem(
          id: d.id,
          title: d.title,
          docType: d.docType,
          fileName: fileName,
          expiry: 'Uploaded just now',
          isUploaded: true,
          isVerified: false,
        );
      }).toList();
      state = state.copyWith(nurseDocs: updated);
    }
  }

  // Submit Centre for review — ALLCURO schedules the site visit afterwards.
  // Throws [PartnerSaveException] if it couldn't be saved.
  Future<void> submitCentreForReview() async {
    await PartnerRemote.save(ProviderRole.centre, fields: {'status': 'under_review'});
    await ref
        .read(authViewModelProvider.notifier)
        .setCentreVerificationStatus(CentreVerificationStatus.pendingReview);
    // partners_guard silently keeps a status a partner may not leave
    // (approved, suspended, already under review…): show what was stored.
    await ref.read(authViewModelProvider.notifier).refreshFromServer();
  }

  /// Submit a nurse / doctor for admin review: the row moves to
  /// `under_review` and shows up in the admin's approval queue. Throws
  /// [PartnerSaveException] if it couldn't be saved.
  Future<void> submitNurseForReview() async {
    final role = _practitionerRole;
    if (role != null) await PartnerRemote.save(role, fields: {'status': 'under_review'});
    await ref
        .read(authViewModelProvider.notifier)
        .setPractitionerVerificationStatus(NurseVerificationStatus.underReview);
    // As above: the stored status is the truth.
    await ref.read(authViewModelProvider.notifier).refreshFromServer();
  }
}
