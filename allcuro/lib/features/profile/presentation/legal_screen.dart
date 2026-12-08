import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/content/legal_content.dart';
import '../../../core/content/site_contact.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/ui/screen_header.dart';
import '../../../core/ui/surface.dart';
import '../../../core/ui/tappable.dart';

/// Route of each legal page (same paths as the website).
const legalRoutes = <LegalLink, String>{
  LegalLink.privacy: '/privacy',
  LegalLink.terms: '/terms',
  LegalLink.deleteAccount: '/delete-account',
};

/// Renders a [LegalDoc] (Privacy Policy or Terms & Conditions) from
/// `core/content/legal_content.dart` — the same text as the website.
class LegalScreen extends ConsumerWidget {
  final LegalDoc doc;

  const LegalScreen({super.key, required this.doc});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final contact = ref.watch(siteContactProvider).valueOrNull ?? SiteContact.empty;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 32),
          physics: const BouncingScrollPhysics(),
          children: [
            ScreenHeader(
              title: doc.title,
              subtitle: 'Last updated: ${doc.lastUpdated}',
              onBack: () => context.canPop() ? context.pop() : context.go('/profile'),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final p in doc.intro) _Paragraph(p),
                  if (doc.introLinks.isNotEmpty) _Links(doc.introLinks),
                  for (final s in doc.sections) ...[
                    const SizedBox(height: 14),
                    Text(
                      s.heading,
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.ink),
                    ),
                    const SizedBox(height: 8),
                    for (final b in s.body)
                      if (b.text != null) _Paragraph(b.text!) else _Bullets(b.bullets ?? const []),
                    if (s.contact) _ContactCard(contact),
                    if (s.links.isNotEmpty) _Links(s.links),
                  ],
                  const SizedBox(height: 8),
                  Text(
                    'Last updated: ${doc.lastUpdated}',
                    style: const TextStyle(fontSize: 12, color: AppColors.mutedForeground),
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

const _bodyStyle = TextStyle(fontSize: 14, height: 1.5, color: AppColors.foreground);

class _Paragraph extends StatelessWidget {
  final String text;

  const _Paragraph(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text(text, style: _bodyStyle),
      );
}

class _Bullets extends StatelessWidget {
  final List<String> items;

  const _Bullets(this.items);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final item in items)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('•  ', style: _bodyStyle),
                    Expanded(child: Text(item, style: _bodyStyle)),
                  ],
                ),
              ),
          ],
        ),
      );
}

class _Links extends StatelessWidget {
  final List<LegalLink> links;

  const _Links(this.links);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Wrap(
          spacing: 16,
          runSpacing: 4,
          children: [
            for (final l in links)
              Tappable(
                onTap: () => context.push(legalRoutes[l]!),
                borderRadius: BorderRadius.circular(AppRadius.sm),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
                  child: Text(
                    legalLinkLabels[l]!,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                      decoration: TextDecoration.underline,
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
}

/// The care desk's email and phone from `site_settings` (key `contact`).
class _ContactCard extends StatelessWidget {
  final SiteContact contact;

  const _ContactCard(this.contact);

  @override
  Widget build(BuildContext context) {
    final rows = [
      if (contact.email.isNotEmpty) (Icons.email_outlined, 'Email', contact.email),
      if (contact.hasPhone) (Icons.phone_outlined, 'Phone', contact.phoneDisplay),
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Surface(
        radius: AppRadius.lg,
        padding: const EdgeInsets.all(14),
        child: rows.isEmpty
            ? const Text(
                'Contact details are loading. Please check again shortly.',
                style: TextStyle(fontSize: 13, color: AppColors.mutedForeground),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final (icon, label, value) in rows)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        children: [
                          Icon(icon, size: 18, color: AppColors.primary),
                          const SizedBox(width: 10),
                          Text('$label: ', style: const TextStyle(fontSize: 13, color: AppColors.mutedForeground)),
                          Expanded(
                            child: SelectableText(
                              value,
                              style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: AppColors.ink),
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
