import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/partner_remote.dart';
import '../../../core/provider_role.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/ui/admin_note_card.dart';
import '../../../core/ui/pick_photo.dart';
import '../../../core/ui/screen_header.dart';
import '../../../core/ui/surface.dart';
import '../../auth/presentation/auth_view_model.dart';
import '../../auth/presentation/onboarding_view_model.dart';
import '../data/offerings_remote.dart';
import 'doctor_service_picker.dart';

// What families see on the customer site and app — the app's twin of the web
// portal's PublicProfilePage.tsx. Written to `public.partners`, shown only
// after an admin approves it. Prices and discounts are the admin's; partners
// pick which catalog services they offer (`public.partner_offerings`).

const _languages = [
  'English', 'Hindi', 'Kannada', 'Tamil', 'Telugu', 'Malayalam', 'Marathi', 'Bengali', 'Gujarati', 'Punjabi', 'Urdu', //
];
const _nurseSkills = [
  'Injections & IV', 'Wound & Dressing', 'Catheter Care', "Ryle's Tube", 'Tracheostomy', 'ICU / Critical Care', //
  'Ventilator', 'Post-Op', 'Diabetic Care', 'Elderly Care', 'Palliative Care', 'Mother & Baby', 'Physiotherapy', //
  'Bed Bath', 'Mobility Support', 'Companionship',
];
const _centreServices = [
  '24/7 Nursing', 'Doctor on call', 'Physiotherapy', 'Diabetic meals', 'Home-style meals', 'Ambulance tie-up', //
  'CCTV monitored', 'Palliative care', 'Family visiting hours', 'Day care',
];
const _roomTypes = ['Private AC Room', 'Private Non-AC Room', 'Semi-Private Room', 'Shared Ward', 'ICU Step-Down'];
const _employment = ['Freelance', 'Full-time', 'Part-time', 'Live-in'];

/// Catalog categories each kind usually works in (shown first in the picker).
const _kindCategories = {
  'nurse': ['Nursing Care', 'Elder Care', 'Mother & Baby Care', 'Caregivers'],
  'doctor': ['Doctor Care'],
  'physiotherapist': ['Physiotherapy'],
  'caregiver': ['Caregivers', 'Elder Care', 'Hospital Companion'],
};

List<String> _strs(Object? v) => v is List ? v.whereType<String>().toList() : <String>[];

String _inr(num v) {
  final s = v.round().toString();
  if (s.length <= 3) return '₹$s';
  final last3 = s.substring(s.length - 3);
  var rest = s.substring(0, s.length - 3);
  final parts = <String>[];
  while (rest.length > 2) {
    parts.insert(0, rest.substring(rest.length - 2));
    rest = rest.substring(0, rest.length - 2);
  }
  if (rest.isNotEmpty) parts.insert(0, rest);
  return '₹${parts.join(',')},$last3';
}

class PublicProfileScreen extends ConsumerStatefulWidget {
  final VoidCallback onBack;

  const PublicProfileScreen({super.key, required this.onBack});

  @override
  ConsumerState<PublicProfileScreen> createState() => _PublicProfileScreenState();
}

class _PublicProfileScreenState extends ConsumerState<PublicProfileScreen> {
  Map<String, dynamic>? _row;
  bool _loading = true;
  String _error = '';
  bool _busy = false;

  List<CatalogService> _catalog = const [];
  List<PartnerOffering> _offerings = const [];
  List<String> _picked = [];

  /// Doctors: services → areas ticked (their whole list; [_picked] for everyone else).
  ServicePicks _picks = {};
  bool get _isDoctor => '${_row?['kind'] ?? ''}' == 'doctor';
  List<CatalogService> get _doctorCatalog => _catalog.where((s) => s.inCategory(doctorCategory)).toList();

  final _name = TextEditingController();
  final _headline = TextEditingController();
  final _bio = TextEditingController();
  final _city = TextEditingController();
  final _locality = TextEditingController();
  final _experience = TextEditingController();
  final _highlights = TextEditingController();
  final _staffRatio = TextEditingController();
  final _licence = TextEditingController();
  final _publicPhone = TextEditingController();
  final _foodMenu = TextEditingController();
  final _email = TextEditingController();

  String? _photoUrl;
  String _employmentType = 'Full-time';
  bool _isAvailable = true;
  bool? _whatsapp; // null = not known
  List<String> _languagesSel = [];
  List<String> _skills = [];
  List<String> _servicesIncluded = [];
  List<String> _roomTypesSel = [];
  List<String> _photos = [];

  ProviderRole? get _role => ref.read(authViewModelProvider).valueOrNull?.role;
  bool get _isCentre => _role == ProviderRole.centre;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [
      _name, _headline, _bio, _city, _locality, _experience, _highlights, _staffRatio, _licence, _publicPhone, _foodMenu, _email, //
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final role = _role;
    if (role == null) return;
    final row = await PartnerRemote.fetch(role);
    if (!mounted) return;
    if (row == null) {
      setState(() => _loading = false);
      return;
    }
    final partnerId = '${row['id']}';
    final whatsapp = PartnerRemote.whatsappOptIn();
    final results = await Future.wait([OfferingsRemote.catalog(), OfferingsRemote.offerings(partnerId)]);
    final optedIn = await whatsapp;
    if (!mounted) return;
    final offerings = results[1] as List<PartnerOffering>;
    setState(() {
      _row = row;
      _loading = false;
      _catalog = results[0] as List<CatalogService>;
      _offerings = offerings;
      _picked = [for (final o in offerings) ?o.serviceId];
      _picks = {for (final o in offerings) if (o.serviceId != null) o.serviceId!: o.subServiceIds};
      _name.text = '${row['display_name'] ?? ''}';
      _headline.text = '${(role == ProviderRole.centre ? row['centre_type'] : row['headline']) ?? ''}';
      _bio.text = '${row['bio'] ?? ''}';
      _city.text = '${row['city'] ?? ''}';
      _locality.text = '${row['locality'] ?? ''}';
      _experience.text = '${row['experience_years'] ?? 0}';
      _highlights.text = _strs(row['highlights']).join('\n');
      _staffRatio.text = '${row['staff_ratio'] ?? ''}';
      _licence.text = '${row['licence_no'] ?? ''}';
      _publicPhone.text = '${row['public_phone'] ?? ''}';
      _foodMenu.text = '${row['food_menu'] ?? ''}';
      _email.text = '${row['email'] ?? ''}';
      _whatsapp = optedIn;
      _photoUrl = row['photo_url'] as String?;
      _employmentType = '${row['employment_type'] ?? 'Full-time'}';
      _isAvailable = row['is_available'] != false;
      _languagesSel = _strs(row['languages']);
      _skills = _strs(row['skills']);
      _servicesIncluded = _strs(row['services_included']);
      _roomTypesSel = _strs(row['room_types']);
      _photos = _strs(row['photos']);
    });
  }

  void _toast(String text, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), backgroundColor: error ? AppColors.destructive : AppColors.success),
    );
  }

  Future<void> _addPhoto({required bool centre}) async {
    final photo = await pickPhoto(context, title: centre ? 'Add a centre photo' : 'Profile photo');
    if (photo == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final url = await PartnerRemote.uploadPublicImage(
        bucket: centre ? 'centre-photos' : 'avatars',
        bytes: photo.bytes,
        fileName: photo.fileName,
      );
      if (!mounted) return;
      setState(() {
        if (centre) {
          _photos = [..._photos, url];
        } else {
          _photoUrl = url;
        }
      });
    } on PartnerSaveException catch (e) {
      if (mounted) _toast(e.message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save({required bool submit}) async {
    final row = _row;
    if (row == null) return;
    if (_name.text.trim().isEmpty) return setState(() => _error = 'Add the name families will see.');
    if (_city.text.trim().isEmpty) {
      return setState(() => _error = 'Add your city — families in that city will see you.');
    }
    final email = _email.text.trim().toLowerCase();
    if (email.isNotEmpty && !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      return setState(() => _error = 'Enter a valid email address, or leave it empty.');
    }
    final doctorCatalog = _isDoctor ? _doctorCatalog : const <CatalogService>[];
    if (doctorCatalog.isNotEmpty) {
      final problem = picksProblem(doctorCatalog, _picks);
      if (problem != null) return setState(() => _error = problem);
    }
    setState(() {
      _error = '';
      _busy = true;
    });
    final isCentre = _isCentre;
    final partnerId = '${row['id']}';
    // Same editable columns as the web portal; the trigger guards the rest.
    final patch = <String, dynamic>{
      'display_name': _name.text.trim(),
      'photo_url': _photoUrl,
      'headline': isCentre ? row['headline'] ?? '' : _headline.text.trim(),
      'bio': _bio.text.trim(),
      'city': _city.text.trim(),
      'locality': _locality.text.trim(),
      'languages': _languagesSel,
      'skills': _skills,
      'highlights': _highlights.text.split('\n').map((x) => x.trim()).where((x) => x.isNotEmpty).toList(),
      'experience_years': int.tryParse(_experience.text.replaceAll(RegExp(r'\D'), '')) ?? 0,
      'employment_type': _employmentType,
      'is_available': _isAvailable,
      'centre_type': isCentre ? _headline.text.trim() : row['centre_type'] ?? '',
      'staff_ratio': _staffRatio.text.trim(),
      'services_included': _servicesIncluded,
      'room_types': _roomTypesSel,
      'photos': _photos,
      'food_menu': _foodMenu.text.trim(),
      'licence_no': _licence.text.trim(),
      'public_phone': _publicPhone.text.trim(),
      'email': email,
      // Doctors' tags for families = the areas they ticked.
      if (doctorCatalog.isNotEmpty) 'specialisations': picksToTags(doctorCatalog, _picks),
    };
    try {
      await PartnerRemote.update(partnerId, patch);
      if (!isCentre) {
        final saved = doctorCatalog.isNotEmpty
            ? await OfferingsRemote.setServices(partnerId, _picks)
            : await OfferingsRemote.sync(partnerId: partnerId, current: _offerings, picked: _picked);
        if (mounted) {
          setState(() {
            _offerings = saved;
            _picked = [for (final o in saved) ?o.serviceId];
            _picks = {for (final o in saved) if (o.serviceId != null) o.serviceId!: o.subServiceIds};
          });
        }
      }
      final auth = ref.read(authViewModelProvider.notifier);
      if (isCentre) await auth.saveCentreName(_name.text.trim());
      if (submit) {
        final onboarding = ref.read(partnerOnboardingProvider.notifier);
        await (isCentre ? onboarding.submitCentreForReview() : onboarding.submitNurseForReview());
      }
      await auth.refreshFromServer();
      if (!mounted) return;
      final status = await PartnerRemote.fetch(_role ?? ProviderRole.nurse);
      if (mounted && status != null) setState(() => _row = {...row, 'status': status['status']});
      _toast(submit ? 'Submitted for approval' : 'Profile saved');
    } on PartnerSaveException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on Object {
      if (mounted) setState(() => _error = 'Could not save. Please try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final row = _row;
    final status = '${row?['status'] ?? ''}';
    final (badge, badgeColor, badgeBg) = switch (status) {
      'approved' => ('Live — visible to families', AppColors.success, AppColors.successSoft),
      'under_review' => ('Under review', AppColors.primary, AppColors.primarySoft),
      'site_visit_scheduled' => ('Site visit scheduled', AppColors.primary, AppColors.primarySoft),
      'rejected' => ('Changes requested', AppColors.warning, AppColors.warningSoft),
      'suspended' => ('Suspended', AppColors.destructive, AppColors.sosRedSoft),
      _ => ('Not yet submitted', AppColors.warning, AppColors.warningSoft),
    };
    final canSubmit = status == 'onboarding' || status == 'incomplete' || status == 'rejected';
    final adminNote = '${row?['admin_note'] ?? ''}'.trim();

    return Scaffold(
      backgroundColor: AppColors.card,
      body: SafeArea(
        child: Column(
          children: [
            ScreenHeader(
              title: 'Public profile',
              subtitle: 'What families see once ALLCURO approves you',
              onBack: widget.onBack,
            ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator(color: AppColors.primary))
                  : row == null
                      ? const Padding(
                          padding: EdgeInsets.all(20),
                          child: Surface(
                            padding: EdgeInsets.all(16),
                            child: Text(
                              'Finish sign-up first — your public profile is created from it.',
                              style: TextStyle(color: AppColors.mutedForeground),
                            ),
                          ),
                        )
                      : ListView(
                          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                          children: [
                            Align(
                              alignment: Alignment.centerLeft,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                decoration: BoxDecoration(
                                  color: badgeBg,
                                  borderRadius: BorderRadius.circular(AppRadius.pill),
                                ),
                                child: Text(
                                  badge,
                                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: badgeColor),
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            if (adminNote.isNotEmpty && (status == 'rejected' || status == 'suspended')) ...[
                              AdminNoteCard(suspended: status == 'suspended', note: adminNote),
                              const SizedBox(height: 16),
                            ],
                            ..._detailsSection(),
                            const SizedBox(height: 16),
                            _contactSection(),
                            const SizedBox(height: 16),
                            if (!_isCentre) ..._practitionerSection() else ..._centreSection(),
                            const SizedBox(height: 16),
                            _pricingSection(row),
                            if (_error.isNotEmpty) ...[
                              const SizedBox(height: 14),
                              Text(
                                _error,
                                style: const TextStyle(
                                  color: AppColors.destructive,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12.5,
                                ),
                              ),
                            ],
                            const SizedBox(height: 20),
                            SizedBox(
                              width: double.infinity,
                              child: OutlinedButton(
                                onPressed: _busy ? null : () => _save(submit: false),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: AppColors.primary,
                                  side: const BorderSide(color: AppColors.border),
                                  padding: const EdgeInsets.symmetric(vertical: 14),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.pill)),
                                ),
                                child: Text(
                                  _busy ? 'Saving…' : 'Save',
                                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                                ),
                              ),
                            ),
                            if (canSubmit) ...[
                              const SizedBox(height: 10),
                              SizedBox(
                                width: double.infinity,
                                child: ElevatedButton(
                                  onPressed: _busy ? null : () => _save(submit: true),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: AppColors.accent,
                                    foregroundColor: AppColors.accentForeground,
                                    padding: const EdgeInsets.symmetric(vertical: 15),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(AppRadius.pill),
                                    ),
                                    elevation: 0,
                                  ),
                                  child: const Text(
                                    'Save & submit for approval',
                                    style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _detailsSection() {
    final isCentre = _isCentre;
    return [
      Surface(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _SectionTitle(isCentre ? 'Centre details' : 'About you'),
            if (!isCentre) ...[
              Row(
                children: [
                  Container(
                    width: 64,
                    height: 64,
                    alignment: Alignment.center,
                    clipBehavior: Clip.antiAlias,
                    decoration: const BoxDecoration(color: AppColors.primarySoft, shape: BoxShape.circle),
                    child: _photoUrl == null
                        ? const Icon(Icons.person_outline_rounded, color: AppColors.primary, size: 28)
                        : Image.network(
                            _photoUrl!,
                            width: 64,
                            height: 64,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) =>
                                const Icon(Icons.person_outline_rounded, color: AppColors.primary, size: 28),
                          ),
                  ),
                  const SizedBox(width: 14),
                  OutlinedButton.icon(
                    onPressed: _busy ? null : () => _addPhoto(centre: false),
                    icon: const Icon(Icons.photo_camera_outlined, size: 16),
                    label: Text(_photoUrl == null ? 'Upload photo' : 'Change photo'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.primary,
                      side: const BorderSide(color: AppColors.border),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.pill)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
            ],
            _Field(label: isCentre ? 'Centre name' : 'Name shown to families', controller: _name),
            _Field(
              label: isCentre ? 'Centre type' : 'Qualification / title',
              hint: isCentre ? 'e.g. Rehab & recovery' : 'e.g. B.Sc Nursing, GNM, BPT Physiotherapist',
              controller: _headline,
            ),
            _Field(label: isCentre ? 'About the centre' : 'Short bio', controller: _bio, maxLines: 4),
            Row(
              children: [
                Expanded(child: _Field(label: 'Area / locality', hint: 'e.g. Indiranagar', controller: _locality)),
                const SizedBox(width: 12),
                Expanded(child: _Field(label: 'City *', hint: 'e.g. Bengaluru', controller: _city)),
              ],
            ),
            const Padding(
              padding: EdgeInsets.only(bottom: 14),
              child: Text(
                'Families in this city will see you. Families in other cities won’t.',
                style: TextStyle(fontSize: 11.5, color: AppColors.mutedForeground),
              ),
            ),
            if (!isCentre) ...[
              _Field(
                label: 'Years of experience',
                controller: _experience,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              ),
              const _FieldLabel('Employment'),
              _Chips(
                options: {..._employment, _employmentType}.toList(),
                selected: [_employmentType],
                onToggle: (v) => setState(() => _employmentType = v),
              ),
              const SizedBox(height: 10),
            ],
            Row(
              children: [
                Expanded(
                  child: Text(
                    isCentre ? 'Accepting admissions' : 'Available for bookings',
                    style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.ink),
                  ),
                ),
                Switch.adaptive(
                  value: _isAvailable,
                  onChanged: (v) => setState(() => _isAvailable = v),
                  activeTrackColor: AppColors.success,
                ),
              ],
            ),
          ],
        ),
      ),
    ];
  }

  void _toggle(List<String> list, String v, void Function(List<String>) set) {
    setState(() => set(list.contains(v) ? list.where((x) => x != v).toList() : [...list, v]));
  }

  Future<void> _setWhatsapp(bool on) async {
    final before = _whatsapp;
    setState(() => _whatsapp = on);
    try {
      await PartnerRemote.setWhatsappOptIn(on);
      if (mounted) _toast(on ? 'WhatsApp updates are on' : 'WhatsApp updates are off');
    } on PartnerSaveException catch (e) {
      if (!mounted) return;
      setState(() => _whatsapp = before);
      _toast(e.message, error: true);
    }
  }

  /// How ALLCURO reaches the partner. Families never see this.
  Widget _contactSection() => Surface(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _SectionTitle('How we reach you'),
            _Field(
              label: 'Email address',
              hint: 'you@example.com',
              controller: _email,
              keyboardType: TextInputType.emailAddress,
            ),
            const Text(
              'For visit reports, payouts and account updates. Families don’t see it.',
              style: TextStyle(fontSize: 12, color: AppColors.mutedForeground),
            ),
            if (_whatsapp case final on?)
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Get updates on WhatsApp',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.ink),
                    ),
                  ),
                  Switch.adaptive(value: on, onChanged: _setWhatsapp, activeTrackColor: AppColors.success),
                ],
              ),
          ],
        ),
      );

  List<Widget> _practitionerSection() => [
        Surface(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const _SectionTitle('Languages'),
              _Chips(
                options: {..._languages, ..._languagesSel}.toList(),
                selected: _languagesSel,
                onToggle: (v) => _toggle(_languagesSel, v, (x) => _languagesSel = x),
              ),
              const SizedBox(height: 16),
              const _SectionTitle('Skills'),
              _Chips(
                options: {..._nurseSkills, ..._skills}.toList(),
                selected: _skills,
                onToggle: (v) => _toggle(_skills, v, (x) => _skills = x),
              ),
              const SizedBox(height: 16),
              _Field(
                label: 'Highlights (one per line)',
                hint: 'e.g. Ex-Manipal Hospital ICU',
                controller: _highlights,
                maxLines: 3,
              ),
            ],
          ),
        ),
      ];

  List<Widget> _centreSection() {
    final row = _row!;
    return [
      Surface(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _SectionTitle('Beds, rooms & facilities'),
            Row(
              children: [
                Expanded(child: _ReadOnlyStat(label: 'Total beds', value: '${row['total_beds'] ?? 0}')),
                const SizedBox(width: 12),
                Expanded(child: _ReadOnlyStat(label: 'Beds available now', value: '${row['beds_available'] ?? 0}')),
              ],
            ),
            const SizedBox(height: 4),
            const Text(
              'Updated from Rooms & beds when you mark beds occupied / vacant.',
              style: TextStyle(fontSize: 11, color: AppColors.mutedForeground),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(child: _Field(label: 'Staff-to-patient ratio', hint: 'e.g. 1:4', controller: _staffRatio)),
                const SizedBox(width: 12),
                Expanded(child: _Field(label: 'Licence / CEA no.', controller: _licence)),
              ],
            ),
            _Field(
              label: 'Front-desk phone (ALLCURO only)',
              hint: 'Not shown to families — they reach you through the ALLCURO care desk',
              controller: _publicPhone,
              keyboardType: TextInputType.phone,
            ),
            const _SectionTitle('Room types'),
            _Chips(
              options: {..._roomTypes, ..._roomTypesSel}.toList(),
              selected: _roomTypesSel,
              onToggle: (v) => _toggle(_roomTypesSel, v, (x) => _roomTypesSel = x),
            ),
            const SizedBox(height: 16),
            const _SectionTitle('Services included'),
            _Chips(
              options: {..._centreServices, ..._servicesIncluded}.toList(),
              selected: _servicesIncluded,
              onToggle: (v) => _toggle(_servicesIncluded, v, (x) => _servicesIncluded = x),
            ),
            const SizedBox(height: 16),
            _Field(label: 'Food menu', controller: _foodMenu, maxLines: 2),
            const _SectionTitle('Photos'),
            CentrePhotoGallery(
              photos: _photos,
              busy: _busy,
              onAdd: () => _addPhoto(centre: true),
              onRemove: (url) => setState(() => _photos = _photos.where((p) => p != url).toList()),
            ),
          ],
        ),
      ),
    ];
  }

  Widget _pricingSection(Map<String, dynamic> row) {
    final isCentre = _isCentre;
    final kind = '${row['kind'] ?? ''}';
    final relevant = isCentre ? const <String>[] : (_kindCategories[kind] ?? const <String>[]);
    final services = [..._catalog]
      ..sort((a, b) => (relevant.contains(a.categoryId) ? 0 : 1) - (relevant.contains(b.categoryId) ? 0 : 1));
    final custom = _offerings.where((o) => o.serviceId == null).toList();
    final pricePerDay = (row['price_per_day'] as num?)?.toDouble();
    final pricePerMonth = (row['price_per_month'] as num?)?.toDouble();
    final discount = (row['discount_percent'] as num?)?.toDouble() ?? 0;

    return Surface(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionTitle(isCentre ? 'Pricing' : 'Services you offer'),
          const Text(
            'Prices and discounts are set by ALLCURO. You’ll see them here once added.',
            style: TextStyle(fontSize: 12, color: AppColors.mutedForeground, height: 1.35),
          ),
          const SizedBox(height: 10),
          if (isCentre)
            Text(
              pricePerDay == null
                  ? 'Not priced yet'
                  : [
                      '${_inr(pricePerDay)} / day',
                      if (pricePerMonth != null) '${_inr(pricePerMonth)} / month',
                      if (discount > 0) '${discount.toStringAsFixed(discount % 1 == 0 ? 0 : 1)}% off',
                    ].join(' · '),
              style: TextStyle(
                fontWeight: pricePerDay == null ? FontWeight.w500 : FontWeight.w800,
                color: pricePerDay == null ? AppColors.mutedForeground : AppColors.ink,
              ),
            )
          else ...[
            if (_isDoctor && _doctorCatalog.isNotEmpty) ...[
              const Text(
                'Tick the services you offer and the areas of specialisation under each. Families see you only for these.',
                style: TextStyle(fontSize: 12, color: AppColors.mutedForeground, height: 1.35),
              ),
              const SizedBox(height: 10),
              DoctorServicePicker(
                catalog: _doctorCatalog,
                picks: _picks,
                onChanged: (next) => setState(() => _picks = next),
              ),
            ] else ...[
              if (services.isEmpty)
                const Text('No services available yet.', style: TextStyle(color: AppColors.mutedForeground)),
              for (final s in services) _serviceRow(s),
            ],
            if (custom.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Text(
                'Shift rates set by ALLCURO',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: AppColors.ink),
              ),
              const SizedBox(height: 6),
              for (final o in custom)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${o.label} · ${o.unit}',
                          style: const TextStyle(fontSize: 13, color: AppColors.ink),
                        ),
                      ),
                      Text(
                        o.price != null ? _inr(o.price!) : 'Not priced',
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.ink),
                      ),
                    ],
                  ),
                ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _serviceRow(CatalogService s) {
    final on = _picked.contains(s.id);
    final o = _offerings.where((x) => x.serviceId == s.id).firstOrNull;
    final price = o?.price ?? s.priceFrom;
    final pct = o?.discountPercent ?? s.discountPercent;
    return InkWell(
      onTap: () => setState(() => _picked = on ? _picked.where((x) => x != s.id).toList() : [..._picked, s.id]),
      borderRadius: BorderRadius.circular(AppRadius.sm),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            Checkbox(
              value: on,
              activeColor: AppColors.primary,
              onChanged: (_) =>
                  setState(() => _picked = on ? _picked.where((x) => x != s.id).toList() : [..._picked, s.id]),
            ),
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(text: s.name),
                    TextSpan(
                      text: ' · ${s.categoryId}',
                      style: const TextStyle(color: AppColors.mutedForeground, fontSize: 11.5),
                    ),
                  ],
                ),
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.ink),
              ),
            ),
            Text(
              price != null ? _inr(price * (1 - pct / 100)) : '—',
              style: const TextStyle(fontSize: 12.5, color: AppColors.mutedForeground),
            ),
          ],
        ),
      ),
    );
  }
}

/// Centre photo grid with remove buttons and an "Add photo" tile — shared by
/// the public profile and the listing screen (both write `partners.photos`).
class CentrePhotoGallery extends StatelessWidget {
  final List<String> photos;
  final bool busy;
  final VoidCallback onAdd;
  final ValueChanged<String> onRemove;

  const CentrePhotoGallery({
    super.key,
    required this.photos,
    required this.busy,
    required this.onAdd,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final url in photos)
          Stack(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.md),
                child: Image.network(
                  url,
                  width: 96,
                  height: 96,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => Container(
                    width: 96,
                    height: 96,
                    color: AppColors.secondary,
                    child: const Icon(Icons.broken_image_outlined, color: AppColors.mutedForeground),
                  ),
                ),
              ),
              Positioned(
                top: 4,
                right: 4,
                child: Material(
                  color: Colors.black54,
                  shape: const CircleBorder(),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: busy ? null : () => onRemove(url),
                    child: const Padding(
                      padding: EdgeInsets.all(4),
                      child: Icon(Icons.close_rounded, size: 14, color: Colors.white),
                    ),
                  ),
                ),
              ),
            ],
          ),
        Material(
          color: AppColors.secondary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.md),
            side: const BorderSide(color: AppColors.border),
          ),
          child: InkWell(
            onTap: busy ? null : onAdd,
            borderRadius: BorderRadius.circular(AppRadius.md),
            child: SizedBox(
              width: 96,
              height: 96,
              child: Center(
                child: busy
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2))
                    : const Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.add_a_photo_outlined, color: AppColors.primary),
                          SizedBox(height: 4),
                          Text(
                            'Add photo',
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.primary),
                          ),
                        ],
                      ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String text;

  const _SectionTitle(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text(text, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.ink)),
      );
}

class _FieldLabel extends StatelessWidget {
  final String text;

  const _FieldLabel(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(
          text,
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.mutedForeground),
        ),
      );
}

class _ReadOnlyStat extends StatelessWidget {
  final String label;
  final String value;

  const _ReadOnlyStat({required this.label, required this.value});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: AppColors.secondary, borderRadius: BorderRadius.circular(AppRadius.md)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(value, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.ink)),
            Text(label, style: const TextStyle(fontSize: 11, color: AppColors.mutedForeground)),
          ],
        ),
      );
}

/// Labelled text field in the light-screen style of the bank account form.
class _Field extends StatelessWidget {
  final String label;
  final String? hint;
  final TextEditingController controller;
  final int maxLines;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;

  const _Field({
    required this.label,
    required this.controller,
    this.hint,
    this.maxLines = 1,
    this.keyboardType,
    this.inputFormatters,
  });

  @override
  Widget build(BuildContext context) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppRadius.lg),
      borderSide: const BorderSide(color: AppColors.border),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _FieldLabel(label),
          TextField(
            controller: controller,
            maxLines: maxLines,
            keyboardType: keyboardType,
            inputFormatters: inputFormatters,
            style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: AppColors.ink),
            decoration: InputDecoration(
              hintText: hint,
              hintStyle: const TextStyle(color: AppColors.mutedForeground, fontSize: 13),
              filled: true,
              fillColor: AppColors.card,
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              border: border,
              enabledBorder: border,
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppRadius.lg),
                borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Multi-select pills, styled like the room dialog's amenity chips.
class _Chips extends StatelessWidget {
  final List<String> options;
  final List<String> selected;
  final ValueChanged<String> onToggle;

  const _Chips({required this.options, required this.selected, required this.onToggle});

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final o in options)
          FilterChip(
            label: Text(
              o,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: selected.contains(o) ? FontWeight.w800 : FontWeight.w600,
                color: selected.contains(o) ? AppColors.primary : AppColors.ink,
              ),
            ),
            selected: selected.contains(o),
            selectedColor: AppColors.primarySoft,
            backgroundColor: AppColors.secondary,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.pill),
              side: BorderSide(color: selected.contains(o) ? AppColors.primary : AppColors.border),
            ),
            showCheckmark: false,
            onSelected: (_) => onToggle(o),
          ),
      ],
    );
  }
}
