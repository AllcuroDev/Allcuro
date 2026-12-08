import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/network/partner_remote.dart';
import '../../../../core/provider_role.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/ui/pick_photo.dart';
import '../../../../core/ui/screen_header.dart';
import '../../../../core/ui/surface.dart';
import '../../../profile/presentation/public_profile_screen.dart' show CentrePhotoGallery;

/// The centre's listing preferences, saved on its `public.partners` row like
/// the web portal: suggested price → `details.suggestedPricePerDay`, ratio →
/// `staff_ratio` (+ `details.staffRatio`), accepting placements →
/// `is_available` (+ `details.acceptingPlacements`). Photos upload to the
/// public `centre-photos` bucket and are kept in `partners.photos`. ALLCURO
/// sets the final published price. Pushed from the centre home tools grid.
class ListingManagementScreen extends StatefulWidget {
  final VoidCallback onBack;

  const ListingManagementScreen({super.key, required this.onBack});

  @override
  State<ListingManagementScreen> createState() => _ListingManagementScreenState();
}

class _ListingManagementScreenState extends State<ListingManagementScreen> {
  late final _price = TextEditingController();
  late final _ratio = TextEditingController();
  List<String> _photos = [];
  bool _accepting = true;
  bool _loading = true;
  bool _busy = false;
  bool _tried = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final row = await PartnerRemote.fetch(ProviderRole.centre);
    if (!mounted) return;
    final details = (row?['details'] as Map?)?.cast<String, dynamic>() ?? const {};
    setState(() {
      _loading = false;
      final price = details['suggestedPricePerDay'];
      _price.text = price is String ? price : (price is num ? '${price.round()}' : '');
      // The columns are the truth (the public profile edits them directly);
      // details.staffRatio / acceptingPlacements mirror them for the web portal.
      final column = '${row?['staff_ratio'] ?? ''}'.trim();
      final ratio = details['staffRatio'];
      _ratio.text = column.isNotEmpty ? column : (ratio is String ? ratio : '');
      _accepting = row?['is_available'] is bool
          ? row!['is_available'] as bool
          : details['acceptingPlacements'] != false;
      _photos = (row?['photos'] as List?)?.whereType<String>().toList() ?? [];
    });
  }

  String? get _priceError => _price.text.trim().isEmpty ? 'Enter a price per day' : null;
  String? get _ratioError => RegExp(r'^\d+\s*:\s*\d+$').hasMatch(_ratio.text.trim()) ? null : 'Use a ratio like 1:4';

  Future<void> _addPhoto() async {
    final photo = await pickPhoto(context, title: 'Add a centre photo');
    if (photo == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final url = await PartnerRemote.uploadPublicImage(
        bucket: 'centre-photos',
        bytes: photo.bytes,
        fileName: photo.fileName,
      );
      if (mounted) setState(() => _photos = [..._photos, url]);
    } on PartnerSaveException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.message), backgroundColor: AppColors.destructive));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    setState(() => _tried = true);
    if (_priceError != null || _ratioError != null) return;
    final price = _price.text.trim();
    final ratio = _ratio.text.replaceAll(RegExp(r'\s'), '');
    setState(() => _busy = true);
    try {
      await PartnerRemote.save(
        ProviderRole.centre,
        fields: {'staff_ratio': ratio, 'is_available': _accepting, 'photos': _photos},
        details: {'suggestedPricePerDay': price, 'staffRatio': ratio, 'acceptingPlacements': _accepting},
      );
      if (!mounted) return;
      _ratio.text = ratio;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Listing updated'), backgroundColor: AppColors.success));
    } on PartnerSaveException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.message), backgroundColor: AppColors.destructive));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _price.dispose();
    _ratio.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.card,
      body: SafeArea(
        child: Column(
          children: [
            ScreenHeader(
              title: 'Listing management',
              subtitle: 'What families see on your public listing',
              onBack: widget.onBack,
            ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator(color: AppColors.primary))
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                      children: [
                        _LabeledField(
                          label: 'Your suggested price (₹/day)',
                          controller: _price,
                          keyboardType: TextInputType.number,
                          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                          error: _tried ? _priceError : null,
                          helper: 'ALLCURO confirms the final listed price',
                          onChanged: (_) => setState(() {}),
                        ),
                        const SizedBox(height: 16),
                        _LabeledField(
                          label: 'Staff-to-patient ratio',
                          controller: _ratio,
                          hint: '1:4',
                          error: _tried ? _ratioError : null,
                          onChanged: (_) => setState(() {}),
                        ),
                        const SizedBox(height: 16),
                        const _FieldLabel('Photos'),
                        CentrePhotoGallery(
                          photos: _photos,
                          busy: _busy,
                          onAdd: _addPhoto,
                          onRemove: (url) => setState(() => _photos = _photos.where((p) => p != url).toList()),
                        ),
                        const SizedBox(height: 16),
                        const _FieldLabel('Availability'),
                        Surface(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'Accepting new placements',
                                  style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.ink),
                                ),
                              ),
                              Switch(
                                value: _accepting,
                                activeThumbColor: AppColors.primary,
                                onChanged: (v) => setState(() => _accepting = v),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 24),
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton(
                            onPressed: _busy ? null : _save,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.accent,
                              foregroundColor: AppColors.accentForeground,
                              padding: const EdgeInsets.symmetric(vertical: 16),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.pill)),
                              elevation: 0,
                            ),
                            child: Text(
                              _busy ? 'Saving…' : 'Save changes',
                              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FieldLabel extends StatelessWidget {
  final String label;

  const _FieldLabel(this.label);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        label,
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.3,
          color: AppColors.mutedForeground,
        ),
      ),
    );
  }
}

/// Local text-field wrapper matching the house style (label above, hairline
/// border, [AppRadius.lg] corners) without pulling in the sign-up wizard's
/// `WizardTextField`, since this screen isn't part of a wizard flow.
class _LabeledField extends StatelessWidget {
  final String label;
  final TextEditingController controller;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final String? hint;
  final String? helper;
  final String? error;
  final ValueChanged<String>? onChanged;

  const _LabeledField({
    required this.label,
    required this.controller,
    this.keyboardType,
    this.inputFormatters,
    this.hint,
    this.helper,
    this.error,
    this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _FieldLabel(label),
        TextField(
          controller: controller,
          keyboardType: keyboardType,
          inputFormatters: inputFormatters,
          onChanged: onChanged,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.ink),
          decoration: InputDecoration(
            hintText: hint,
            helperText: helper,
            errorText: error,
            filled: true,
            fillColor: AppColors.card,
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppRadius.lg),
              borderSide: const BorderSide(color: AppColors.border),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppRadius.lg),
              borderSide: const BorderSide(color: AppColors.border),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppRadius.lg),
              borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
            ),
          ),
        ),
      ],
    );
  }
}
