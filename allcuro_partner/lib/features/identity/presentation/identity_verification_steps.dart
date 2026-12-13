import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/ui/pick_photo.dart';
import '../../../core/ui/wizard_scaffold.dart';
import '../data/identity_service.dart';
import 'identity_verification_view_model.dart';

/// Step 1: nurses pick NUID (checked against INC NRTS) or State Nursing
/// Council registration (council, type, number + certificate photo, checked
/// by ALLCURO); doctors enter name + registration number (+ optional State
/// Medical Council and year), checked against the NMC Indian Medical
/// Register; physiotherapists enter their name and upload their registration
/// certificate (checked by ALLCURO). Shows what the register holds.
class RegistrationStep extends ConsumerStatefulWidget {
  const RegistrationStep({super.key});

  @override
  ConsumerState<RegistrationStep> createState() => _RegistrationStepState();
}

class _RegistrationStepState extends ConsumerState<RegistrationStep> {
  late final TextEditingController _name;
  late final TextEditingController _number;
  late final TextEditingController _otherCouncil;
  late final TextEditingController _otherType;

  @override
  void initState() {
    super.initState();
    final data = ref.read(identityVerificationViewModelProvider).data;
    _name = TextEditingController(text: data.registeredName);
    _number = TextEditingController(text: data.registrationNumber);
    _otherCouncil = TextEditingController(text: data.otherCouncilName);
    _otherType = TextEditingController(text: data.otherRegistrationType);
  }

  @override
  void dispose() {
    _name.dispose();
    _number.dispose();
    _otherCouncil.dispose();
    _otherType.dispose();
    super.dispose();
  }

  void _chooseMethod(IdentityVerificationViewModel vm, NurseVerifyMethod method) {
    if (ref.read(identityVerificationViewModelProvider).data.nurseMethod == method) return;
    _number.clear();
    vm.setNurseMethod(method);
  }

  Future<void> _pickNursingCouncil(IdentityVerificationViewModel vm) async {
    final picked = await _showOptions<NursingCouncil>(
      context,
      title: 'State Nursing Council',
      options: [for (final c in stateNursingCouncils) (c, c.name)],
      searchable: true,
    );
    if (picked == null) return;
    vm.editRegistration((d) => d.nursingCouncil = picked.$1);
  }

  Future<void> _pickRegistrationType(IdentityVerificationViewModel vm) async {
    final picked = await _showOptions<NurseRegistrationType>(
      context,
      title: 'Type of registration',
      options: [for (final t in nurseRegistrationTypes) (t, t.display)],
    );
    if (picked == null) return;
    vm.editRegistration((d) => d.registrationType = picked.$1);
  }

  Future<void> _pickCertificate(IdentityVerificationViewModel vm) async {
    final photo = await pickPhoto(context, title: 'Registration certificate');
    if (photo != null) vm.setCertificate(photo);
  }

  Future<void> _pickCouncil(IdentityVerificationState state, IdentityVerificationViewModel vm) async {
    final picked = await _showOptions<MedicalCouncil?>(
      context,
      title: 'State Medical Council',
      options: [(null, 'Any council'), for (final c in state.councils) (c, c.name)],
      searchable: true,
    );
    if (picked == null) return;
    vm.editRegistration((d) => d.council = picked.$1);
  }

  Future<void> _pickYear(IdentityVerificationState state, IdentityVerificationViewModel vm) async {
    final picked = await _showOptions<int?>(
      context,
      title: 'Year of registration',
      options: [(null, 'Any year'), for (final y in state.years) (y, '$y')],
    );
    if (picked == null) return;
    vm.editRegistration((d) => d.year = picked.$1);
  }

  /// Nurse, NUID path: the NUID (plus name if NRTS is down) and the result card.
  List<Widget> _nuidFields(IdentityVerificationState state, IdentityVerificationViewModel vm) {
    final data = state.data;
    final registry = data.registry;
    return [
      if (data.portalDown) ...[
        WizardTextField(
          key: const ValueKey('registered-name'),
          controller: _name,
          label: 'Full name (as registered)',
          hint: 'As on your nursing council registration',
          locked: registry != null,
          onChanged: (v) => vm.editRegistration((d) => d.registeredName = v),
        ),
        const SizedBox(height: 14),
      ],
      WizardTextField(
        key: const ValueKey('nuid'),
        controller: _number,
        label: 'NUID (Nurse Unique ID)',
        hint: 'e.g. ABC123456',
        locked: registry != null,
        inputFormatters: [
          FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9]')),
          LengthLimitingTextInputFormatter(12),
        ],
        onChanged: (v) => vm.editRegistration((d) => d.registrationNumber = v),
      ),
      if (state.error != null) ...[const SizedBox(height: 14), _ErrorBanner(state.error!)],
      if (data.portalDown && registry == null) ...[
        const SizedBox(height: 10),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: state.isBusy ? null : vm.continueWithoutCheck,
            icon: const Icon(Icons.arrow_forward_rounded, size: 18, color: AppColors.primarySoft),
            label: const Text(
              'Continue — ALLCURO will verify manually',
              style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.primarySoft),
            ),
          ),
        ),
      ],
      if (registry != null) ...[
        const SizedBox(height: 20),
        WizardVerifiedCard(
          title: registry.autoVerified ? 'NUID verified with INC' : 'Saved — ALLCURO will verify',
          rows: registry.fields,
        ),
        const SizedBox(height: 10),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: state.isBusy ? null : () => vm.editRegistration((_) {}),
            child: const Text(
              'Not you? Edit details',
              style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.primarySoft),
            ),
          ),
        ),
      ],
    ];
  }

  /// Nurse, State Nursing Council path: name, council, registration type,
  /// number, then the certificate photo. Nothing is looked up online.
  List<Widget> _stateCouncilFields(IdentityVerificationState state, IdentityVerificationViewModel vm) {
    final data = state.data;
    final council = data.nursingCouncil;
    final type = data.registrationType;
    return [
      WizardTextField(
        key: const ValueKey('snc-name'),
        controller: _name,
        label: 'Full name (as on certificate)',
        hint: 'Exactly as printed on your registration certificate',
        onChanged: (v) => vm.editRegistration((d) => d.registeredName = v),
      ),
      const SizedBox(height: 14),
      _SelectField(
        label: 'State Nursing Council',
        value: council?.name,
        placeholder: 'Choose your council',
        onTap: state.isBusy ? null : () => _pickNursingCouncil(vm),
      ),
      if (council?.isOther ?? false) ...[
        const SizedBox(height: 14),
        WizardTextField(
          key: const ValueKey('snc-other'),
          controller: _otherCouncil,
          label: 'Council name',
          hint: 'As printed on your certificate',
          onChanged: (v) => vm.editRegistration((d) => d.otherCouncilName = v),
        ),
      ],
      const SizedBox(height: 14),
      _SelectField(
        label: 'Type of registration',
        value: type?.display,
        placeholder: 'GNM, ANM, B.Sc Nursing…',
        onTap: state.isBusy ? null : () => _pickRegistrationType(vm),
      ),
      if (type?.isOther ?? false) ...[
        const SizedBox(height: 14),
        WizardTextField(
          key: const ValueKey('snc-other-type'),
          controller: _otherType,
          label: 'Your registration type / qualification',
          hint: 'As printed on your certificate',
          onChanged: (v) => vm.editRegistration((d) => d.otherRegistrationType = v),
        ),
      ],
      const SizedBox(height: 14),
      WizardTextField(
        key: const ValueKey('snc-number'),
        controller: _number,
        label: 'Registration number',
        hint: 'As printed on your certificate',
        inputFormatters: [
          FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9/\-. ]')),
          LengthLimitingTextInputFormatter(30),
        ],
        onChanged: (v) => vm.editRegistration((d) => d.registrationNumber = v),
      ),
      const SizedBox(height: 18),
      const WizardSectionLabel('Registration certificate'),
      _PhotoSlot(
        label: 'Certificate photo (required)',
        photo: data.certificate,
        uploading: false,
        onTap: state.isBusy ? null : () => _pickCertificate(vm),
      ),
      const SizedBox(height: 8),
      Text(
        'A clear photo of the full certificate, with your name, registration number and the '
        "council's seal readable. ALLCURO verifies it before your profile goes live.",
        style: TextStyle(fontSize: 12.5, height: 1.35, color: AppColors.primaryForeground.withValues(alpha: 0.75)),
      ),
      if (state.error != null) ...[const SizedBox(height: 14), _ErrorBanner(state.error!)],
    ];
  }

  /// Physiotherapist: name + registration certificate photo. No number, no
  /// online register — ALLCURO checks the certificate during review.
  Widget _physioFields(IdentityVerificationState state, IdentityVerificationViewModel vm) {
    final data = state.data;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const WizardStepHeader(
          title: 'Upload your registration certificate',
          subtitle:
              'Your State Physiotherapy Council / IAP registration certificate. ALLCURO checks it by hand '
              'before your profile goes live.',
        ),
        WizardTextField(
          key: const ValueKey('physio-name'),
          controller: _name,
          label: 'Full name (as on certificate)',
          hint: 'Exactly as printed on your registration certificate',
          onChanged: (v) => vm.editRegistration((d) => d.registeredName = v),
        ),
        const SizedBox(height: 18),
        const WizardSectionLabel('Registration certificate'),
        _PhotoSlot(
          label: 'Certificate photo (required)',
          photo: data.certificate,
          uploading: false,
          onTap: state.isBusy ? null : () => _pickCertificate(vm),
        ),
        const SizedBox(height: 8),
        Text(
          'A clear photo of the full certificate with your name and the issuing council readable.',
          style: TextStyle(fontSize: 12.5, height: 1.35, color: AppColors.primaryForeground.withValues(alpha: 0.75)),
        ),
        if (state.error != null) ...[const SizedBox(height: 14), _ErrorBanner(state.error!)],
        const SizedBox(height: 24),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(identityVerificationViewModelProvider);
    final vm = ref.read(identityVerificationViewModelProvider.notifier);
    final data = state.data;
    final registry = data.registry;

    if (vm.isPhysio) return _physioFields(state, vm);

    if (vm.isNurse) {
      final method = data.nurseMethod;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const WizardStepHeader(
            title: 'Verify your nursing registration',
            subtitle:
                'Choose how you want to verify. Most nurses have a State Nursing Council '
                'registration; an NUID is only issued once you are on the INC NRTS register.',
          ),
          _MethodCard(
            icon: Icons.badge_outlined,
            title: 'I have an NUID',
            subtitle: 'Nurse Unique ID from INC NRTS — verified instantly.',
            selected: method == NurseVerifyMethod.nuid,
            onTap: state.isBusy ? null : () => _chooseMethod(vm, NurseVerifyMethod.nuid),
          ),
          const SizedBox(height: 10),
          _MethodCard(
            icon: Icons.account_balance_outlined,
            title: 'State Nursing Council registration',
            subtitle: 'Registration number + certificate — checked by ALLCURO.',
            selected: method == NurseVerifyMethod.stateCouncil,
            onTap: state.isBusy ? null : () => _chooseMethod(vm, NurseVerifyMethod.stateCouncil),
          ),
          const SizedBox(height: 22),
          if (method == NurseVerifyMethod.nuid) ..._nuidFields(state, vm),
          if (method == NurseVerifyMethod.stateCouncil) ..._stateCouncilFields(state, vm),
          if (method == null && state.error != null) _ErrorBanner(state.error!),
          const SizedBox(height: 24),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        WizardStepHeader(
          title: 'Verify your NMC registration',
          subtitle:
              'We check your name and registration number against the National Medical Commission\'s '
              'Indian Medical Register.',
        ),
        ...[
          WizardTextField(
            key: const ValueKey('registered-name'),
            controller: _name,
            label: 'Full name (as registered)',
            hint: 'As on your NMC / council registration',
            locked: registry != null,
            onChanged: (v) => vm.editRegistration((d) => d.registeredName = v),
          ),
          const SizedBox(height: 14),
        ],
        WizardTextField(
          key: const ValueKey('registration-number'),
          controller: _number,
          label: 'Medical registration number',
          hint: 'Exactly as on your registration certificate',
          locked: registry != null,
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9/\-]')),
            LengthLimitingTextInputFormatter(20),
          ],
          onChanged: (v) => vm.editRegistration((d) => d.registrationNumber = v),
        ),
        ...[
          const SizedBox(height: 14),
          _SelectField(
            label: 'State Medical Council (optional)',
            value: data.council?.name,
            placeholder: state.councils.isNotEmpty
                ? 'Any council'
                : state.optionsFailed
                ? 'Couldn’t load list — leave blank'
                : 'Loading councils…',
            onTap: registry != null || state.councils.isEmpty ? null : () => _pickCouncil(state, vm),
          ),
          const SizedBox(height: 14),
          _SelectField(
            label: 'Year of registration (optional)',
            value: data.year?.toString(),
            placeholder: state.years.isNotEmpty
                ? 'Any year'
                : state.optionsFailed
                ? 'Couldn’t load list — leave blank'
                : 'Loading years…',
            onTap: registry != null || state.years.isEmpty ? null : () => _pickYear(state, vm),
          ),
        ],
        if (state.error != null) ...[const SizedBox(height: 14), _ErrorBanner(state.error!)],
        if (data.portalDown && registry == null) ...[
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: state.isBusy ? null : vm.continueWithoutCheck,
              icon: const Icon(Icons.arrow_forward_rounded, size: 18, color: AppColors.primarySoft),
              label: const Text(
                'Continue — ALLCURO will verify manually',
                style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.primarySoft),
              ),
            ),
          ),
        ],
        if (registry != null) ...[
          const SizedBox(height: 20),
          WizardVerifiedCard(
            title: registry.autoVerified ? 'Found in the Indian Medical Register' : 'Saved — ALLCURO will verify',
            rows: registry.fields,
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: state.isBusy ? null : () => vm.editRegistration((_) {}),
              child: const Text(
                'Not you? Edit details',
                style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.primarySoft),
              ),
            ),
          ),
        ],
        const SizedBox(height: 24),
      ],
    );
  }
}

/// Step 2: Aadhaar KYC — the Aadhaar number plus a photo of the card (front
/// required, back optional), reviewed by ALLCURO before approval.
class AadhaarStep extends ConsumerStatefulWidget {
  const AadhaarStep({super.key});

  @override
  ConsumerState<AadhaarStep> createState() => _AadhaarStepState();
}

class _AadhaarStepState extends ConsumerState<AadhaarStep> {
  late final TextEditingController _aadhaar;

  @override
  void initState() {
    super.initState();
    _aadhaar = TextEditingController(
      text: _AadhaarFormatter.group(ref.read(identityVerificationViewModelProvider).data.aadhaar),
    );
  }

  @override
  void dispose() {
    _aadhaar.dispose();
    super.dispose();
  }

  Future<void> _pick(IdentityVerificationViewModel vm, {required bool front}) async {
    final photo = await pickPhoto(context, title: front ? 'Aadhaar card — front' : 'Aadhaar card — back');
    if (photo != null) vm.setAadhaarPhoto(front: front, photo: photo);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(identityVerificationViewModelProvider);
    final vm = ref.read(identityVerificationViewModelProvider.notifier);
    final data = state.data;
    final registry = data.registry;
    final invalid = data.aadhaar.length == 12 && !IdentityService.isValidAadhaar(data.aadhaar);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const WizardStepHeader(
          title: 'Aadhaar KYC',
          subtitle:
              'Enter your Aadhaar number and upload a clear photo of your Aadhaar card. ALLCURO '
              'matches it with your registration before your profile goes live.',
        ),
        if (registry != null) ...[
          _InfoPill(text: 'KYC for ${registry.registeredName.isEmpty ? data.registeredName : registry.registeredName}'),
          const SizedBox(height: 16),
        ],
        WizardTextField(
          controller: _aadhaar,
          label: 'Aadhaar number',
          hint: 'XXXX XXXX XXXX',
          keyboardType: TextInputType.number,
          inputFormatters: [_AadhaarFormatter()],
          onChanged: (v) {
            data.aadhaar = v.replaceAll(' ', '');
            vm.touch();
          },
        ),
        if (invalid) ...[
          const SizedBox(height: 8),
          const Text(
            'This doesn\'t look like a valid Aadhaar number. Check the digits.',
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.warning),
          ),
        ],
        const SizedBox(height: 18),
        const WizardSectionLabel('Aadhaar card photo'),
        _PhotoSlot(
          label: 'Front side (required)',
          photo: data.aadhaarFront,
          uploading: state.isBusy && data.aadhaarFront != null,
          onTap: state.isBusy ? null : () => _pick(vm, front: true),
        ),
        const SizedBox(height: 10),
        _PhotoSlot(
          label: 'Back side (optional — has your address)',
          photo: data.aadhaarBack,
          uploading: state.isBusy && data.aadhaarBack != null,
          onTap: state.isBusy ? null : () => _pick(vm, front: false),
        ),
        const SizedBox(height: 16),
        _ConsentTile(
          checked: data.aadhaarConsent,
          onTap: () {
            data.aadhaarConsent = !data.aadhaarConsent;
            vm.touch();
          },
        ),
        if (state.error != null) ...[const SizedBox(height: 14), _ErrorBanner(state.error!)],
        const SizedBox(height: 24),
      ],
    );
  }
}

/// One of the two nurse verification options (NUID / State Council).
class _MethodCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback? onTap;

  const _MethodCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final fg = AppColors.primaryForeground;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: fg.withValues(alpha: selected ? 0.18 : 0.08),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          side: BorderSide(
            color: selected ? AppColors.primarySoft : fg.withValues(alpha: 0.25),
            width: selected ? 1.6 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Icon(icon, color: selected ? AppColors.primarySoft : fg.withValues(alpha: 0.7)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5, color: fg),
                      ),
                      const SizedBox(height: 2),
                      Text(subtitle, style: TextStyle(fontSize: 12.5, color: fg.withValues(alpha: 0.75))),
                    ],
                  ),
                ),
                Icon(
                  selected ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                  color: selected ? AppColors.primarySoft : fg.withValues(alpha: 0.5),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A picked Aadhaar photo with a thumbnail, or an upload row before one is picked.
class _PhotoSlot extends StatelessWidget {
  final String label;
  final PickedPhoto? photo;
  final bool uploading;
  final VoidCallback? onTap;

  const _PhotoSlot({required this.label, required this.photo, required this.uploading, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final picked = photo;
    if (picked == null) return WizardUploadTile(label: label, onTap: onTap);
    return Material(
      color: AppColors.primaryForeground.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(AppRadius.xl),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.md),
                child: Image.memory(picked.bytes, width: 88, height: 56, fit: BoxFit.cover),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.primaryForeground),
                    ),
                    Text(
                      picked.fileName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: AppColors.primaryForeground.withValues(alpha: 0.75)),
                    ),
                  ],
                ),
              ),
              if (uploading)
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2.2, color: AppColors.primaryForeground),
                )
              else
                const Text(
                  'Replace',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.primarySoft),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A read-only field that opens a picker — styled like [WizardTextField].
class _SelectField extends StatelessWidget {
  final String label;
  final String? value;
  final String placeholder;
  final VoidCallback? onTap;

  const _SelectField({required this.label, required this.value, required this.placeholder, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final fg = AppColors.primaryForeground;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.3,
            color: fg.withValues(alpha: 0.7),
          ),
        ),
        const SizedBox(height: 8),
        Material(
          color: fg.withValues(alpha: onTap == null ? 0.06 : 0.12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.lg),
            side: BorderSide(color: fg.withValues(alpha: 0.25)),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      value ?? placeholder,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: value == null ? FontWeight.w400 : FontWeight.w600,
                        color: fg.withValues(alpha: value == null ? 0.5 : 1),
                      ),
                    ),
                  ),
                  Icon(Icons.expand_more_rounded, color: fg.withValues(alpha: 0.6)),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Bottom-sheet list picker. Returns a 1-tuple so "Any" (null) can be told
/// apart from a dismissed sheet.
Future<(T,)?> _showOptions<T>(
  BuildContext context, {
  required String title,
  required List<(T, String)> options,
  bool searchable = false,
}) {
  return showModalBottomSheet<(T,)>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.card,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl))),
    builder: (ctx) {
      var query = '';
      return StatefulBuilder(
        builder: (ctx, setSheet) {
          final shown = options.where((o) => o.$2.toLowerCase().contains(query.toLowerCase())).toList();
          return Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
            child: SafeArea(
              child: SizedBox(
                height: MediaQuery.of(ctx).size.height * 0.7,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
                      child: Text(
                        title,
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: AppColors.ink),
                      ),
                    ),
                    if (searchable)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                        child: TextField(
                          decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'Search'),
                          onChanged: (v) => setSheet(() => query = v),
                        ),
                      ),
                    Expanded(
                      child: ListView.builder(
                        itemCount: shown.length,
                        itemBuilder: (_, i) => ListTile(
                          title: Text(shown[i].$2, style: const TextStyle(fontWeight: FontWeight.w600)),
                          onTap: () => Navigator.pop(ctx, (shown[i].$1,)),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    },
  );
}

class _InfoPill extends StatelessWidget {
  final String text;

  const _InfoPill({required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.primaryForeground.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.verified_user_outlined, size: 16, color: AppColors.primarySoft),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              text,
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.primaryForeground),
            ),
          ),
        ],
      ),
    );
  }
}

class _ConsentTile extends StatelessWidget {
  final bool checked;
  final VoidCallback onTap;

  const _ConsentTile({required this.checked, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.primaryForeground.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(AppRadius.lg),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            border: Border.all(color: AppColors.primaryForeground.withValues(alpha: 0.25)),
            borderRadius: BorderRadius.circular(AppRadius.lg),
          ),
          child: Row(
            children: [
              Icon(
                checked ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded,
                color: checked ? AppColors.accent : AppColors.primaryForeground.withValues(alpha: 0.5),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Text(
                  'I consent to ALLCURO storing my Aadhaar card photo and the last 4 digits of my '
                  'Aadhaar number to verify my identity.',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.primaryForeground),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  final String message;

  const _ErrorBanner(this.message);

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.destructive.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: AppColors.destructive.withValues(alpha: 0.5)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.error_outline_rounded, size: 18, color: AppColors.primaryForeground),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(fontSize: 13, height: 1.35, color: AppColors.primaryForeground),
            ),
          ),
        ],
      ),
    );
  }
}

/// Digits only, max 12, shown in groups of four ("1234 5678 9012").
class _AadhaarFormatter extends TextInputFormatter {
  static String group(String digits) {
    final buffer = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && i % 4 == 0) buffer.write(' ');
      buffer.write(digits[i]);
    }
    return buffer.toString();
  }

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    var digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    if (digits.length > 12) digits = digits.substring(0, 12);
    final text = group(digits);
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}
