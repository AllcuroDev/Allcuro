import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/ui/pick_photo.dart';
import '../../../../core/ui/screen_header.dart';
import '../../../../core/ui/surface.dart';
import '../../../../core/ui/tappable.dart';
import '../../../auth/presentation/onboarding_view_model.dart';

/// Statutory clearances needed before ALLCURO's site visit. Each upload goes
/// to the private `kyc-documents` bucket and is recorded in
/// `partners.details.documents` for the admin (same as the web portal).
class ComplianceScreen extends ConsumerStatefulWidget {
  final VoidCallback onBack;

  const ComplianceScreen({super.key, required this.onBack});

  @override
  ConsumerState<ComplianceScreen> createState() => _ComplianceScreenState();
}

class _ComplianceScreenState extends ConsumerState<ComplianceScreen> {
  String? _uploadingId;

  Future<void> _upload(ComplianceDocItem doc) async {
    final file = await pickPhoto(context, title: 'Upload ${doc.title.split('(').first.trim()}');
    if (file == null || !mounted) return;
    setState(() => _uploadingId = doc.id);
    try {
      await ref.read(partnerOnboardingProvider.notifier).uploadCentreDoc(doc, file);
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Uploaded ${doc.title}'), backgroundColor: AppColors.success));
      }
    } on Object catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$e'), backgroundColor: AppColors.destructive));
      }
    } finally {
      if (mounted) setState(() => _uploadingId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(partnerOnboardingProvider);
    final docs = state.centreComplianceDocs;
    final uploadedCount = docs.where((d) => d.isUploaded).length;
    final allUploaded = uploadedCount == docs.length;

    return Scaffold(
      backgroundColor: AppColors.card,
      body: SafeArea(
        child: Column(
          children: [
            ScreenHeader(
              title: 'Regulatory & KYC Compliance',
              subtitle: 'Mandatory statutory clearances to activate facility beds',
              onBack: widget.onBack,
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: allUploaded ? AppColors.successSoft : AppColors.warningSoft,
                      borderRadius: BorderRadius.circular(AppRadius.lg),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          allUploaded ? Icons.verified_outlined : Icons.error_outline_rounded,
                          size: 18,
                          color: allUploaded ? AppColors.success : AppColors.warning,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            allUploaded
                                ? 'All $uploadedCount regulatory compliance documents uploaded'
                                : '$uploadedCount of ${docs.length} documents uploaded. Complete remaining for site visit.',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: allUploaded ? AppColors.success : AppColors.warning,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  for (final doc in docs)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Surface(
                        padding: const EdgeInsets.all(16),
                        child: Row(
                          children: [
                            Container(
                              width: 40,
                              height: 40,
                              alignment: Alignment.center,
                              decoration: const BoxDecoration(color: AppColors.primarySoft, shape: BoxShape.circle),
                              child: const Icon(Icons.description_outlined, size: 20, color: AppColors.primary),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    doc.title,
                                    style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.ink),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    doc.isUploaded ? '${doc.fileName} · ${doc.expiry}' : 'Not uploaded yet',
                                    style: const TextStyle(fontSize: 12, color: AppColors.mutedForeground),
                                  ),
                                  if (doc.isUploaded && !doc.isVerified)
                                    const Text(
                                      'Awaiting ALLCURO verification',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.warning,
                                      ),
                                    ),
                                  const SizedBox(height: 6),
                                  if (_uploadingId == doc.id)
                                    const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(strokeWidth: 2),
                                    )
                                  else
                                    Tappable(
                                      onTap: _uploadingId == null ? () => _upload(doc) : () {},
                                      borderRadius: BorderRadius.circular(AppRadius.sm),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(vertical: 2),
                                        child: Text(
                                          doc.isUploaded ? 'Re-upload / Update' : 'Upload Document',
                                          style: const TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w800,
                                            color: AppColors.primary,
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                color: doc.isUploaded ? AppColors.successSoft : AppColors.warningSoft,
                                borderRadius: BorderRadius.circular(AppRadius.pill),
                              ),
                              child: Text(
                                doc.isVerified ? 'Verified' : (doc.isUploaded ? 'Uploaded' : 'Pending'),
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: doc.isUploaded ? AppColors.success : AppColors.warning,
                                ),
                              ),
                            ),
                          ],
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
