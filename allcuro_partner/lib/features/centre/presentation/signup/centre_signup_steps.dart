import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/ui/wizard_scaffold.dart';
import 'centre_signup_view_model.dart';

const centreTypeOptions = ['Elderly care', 'Rehab', 'Day-care', 'Physiotherapy', 'Palliative'];
const ownershipTypeOptions = ['Individual', 'Partnership', 'Trust', 'Company'];

/// Web `CentreSignupPage`'s year check: null when empty or valid.
String? yearEstablishedError(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return null;
  final year = int.tryParse(text) ?? 0;
  return year < 1900 || year > DateTime.now().year ? 'Enter a year between 1900 and this year' : null;
}

/// Step 2: business email (mobile + OTP already happened globally).
class BusinessEmailStep extends ConsumerStatefulWidget {
  const BusinessEmailStep({super.key});

  @override
  ConsumerState<BusinessEmailStep> createState() => _BusinessEmailStepState();
}

class _BusinessEmailStepState extends ConsumerState<BusinessEmailStep> {
  late final _email = TextEditingController(text: _data.businessEmail);

  CentreSignupData get _data => ref.read(centreSignupViewModelProvider).data;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(centreSignupViewModelProvider).data;
    final notifier = ref.read(centreSignupViewModelProvider.notifier);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const WizardStepHeader(
          title: "What's your business email?",
          subtitle: "We'll send verification updates and settlement statements here.",
        ),
        WizardTextField(
          controller: _email,
          label: 'Business email',
          hint: 'ops@yourcentre.com',
          keyboardType: TextInputType.emailAddress,
          onChanged: (v) {
            data.businessEmail = v;
            notifier.touch();
          },
        ),
      ],
    );
  }
}

/// Step 1: centre name, type, year established, experience, ownership type.
class EntityDetailsStep extends ConsumerStatefulWidget {
  const EntityDetailsStep({super.key});

  @override
  ConsumerState<EntityDetailsStep> createState() => _EntityDetailsStepState();
}

class _EntityDetailsStepState extends ConsumerState<EntityDetailsStep> {
  late final _name = TextEditingController(text: _data.centreName);
  late final _year = TextEditingController(text: _data.yearEstablished);
  late final _experience = TextEditingController(text: _data.experienceYears);

  CentreSignupData get _data => ref.read(centreSignupViewModelProvider).data;

  @override
  void dispose() {
    _name.dispose();
    _year.dispose();
    _experience.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(centreSignupViewModelProvider).data;
    final notifier = ref.read(centreSignupViewModelProvider.notifier);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const WizardStepHeader(title: 'Tell us about your centre'),
        WizardTextField(
          controller: _name,
          label: 'Centre name',
          onChanged: (v) {
            data.centreName = v;
            notifier.touch();
          },
        ),
        const SizedBox(height: 16),
        const WizardSectionLabel('Centre type'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: centreTypeOptions.map((t) {
            return WizardChoiceChip(
              label: t,
              selected: data.centreType == t,
              onTap: () {
                data.centreType = t;
                notifier.touch();
              },
            );
          }).toList(),
        ),
        const SizedBox(height: 16),
        WizardTextField(
          controller: _year,
          label: 'Year established',
          hint: 'e.g. 2018',
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
          onChanged: (v) {
            data.yearEstablished = v;
            notifier.touch();
          },
        ),
        if (yearEstablishedError(data.yearEstablished) case final error?) ...[
          const SizedBox(height: 6),
          Text(error, style: const TextStyle(fontSize: 12, color: AppColors.destructive)),
        ],
        const SizedBox(height: 16),
        WizardTextField(
          key: const ValueKey('centre-experience'),
          controller: _experience,
          label: 'Years of experience in care',
          hint: 'Including before this centre, e.g. 8',
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(2)],
          onChanged: (v) {
            data.experienceYears = v;
            notifier.touch();
          },
        ),
        const SizedBox(height: 16),
        const WizardSectionLabel('Ownership type'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: ownershipTypeOptions.map((o) {
            return WizardChoiceChip(
              label: o,
              selected: data.ownershipType == o,
              onTap: () {
                data.ownershipType = o;
                notifier.touch();
              },
            );
          }).toList(),
        ),
      ],
    );
  }
}

/// Step 3: summary before the centre dashboard opens.
class CentreReviewSubmitStep extends ConsumerWidget {
  const CentreReviewSubmitStep({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(centreSignupViewModelProvider).data;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const WizardStepHeader(
          title: 'Review & submit',
          subtitle: 'Next: Pending Admin Review → Site-Visit → Verified & Live.',
        ),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.primaryForeground.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(AppRadius.xxxl),
            border: Border.all(color: AppColors.primaryForeground.withValues(alpha: 0.2)),
          ),
          child: Column(
            children: [
              _SummaryRow(label: 'Centre name', value: data.centreName),
              _SummaryRow(label: 'Type', value: data.centreType ?? '—'),
              _SummaryRow(label: 'Ownership', value: data.ownershipType ?? '—'),
              _SummaryRow(label: 'Business email', value: data.businessEmail.trim()),
              _SummaryRow(label: 'Year established', value: data.yearEstablished.trim()),
              _SummaryRow(label: 'Experience', value: '${data.experienceYears.trim()} years'),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppColors.primarySoft,
            borderRadius: BorderRadius.circular(AppRadius.lg),
          ),
          child: const Row(
            children: [
              Icon(Icons.info_outline_rounded, size: 18, color: AppColors.primary),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Next, add your rooms, staff and compliance documents from the '
                  'dashboard, then submit them for review.',
                  style: TextStyle(fontSize: 12.5, height: 1.4, color: AppColors.ink),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SummaryRow extends StatelessWidget {
  final String label;
  final String value;

  const _SummaryRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 130,
            child: Text(
              label,
              style: TextStyle(fontSize: 13, color: AppColors.primaryForeground.withValues(alpha: 0.7)),
            ),
          ),
          Expanded(
            child: Text(
              value.isEmpty ? '—' : value,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.primaryForeground),
            ),
          ),
        ],
      ),
    );
  }
}
