import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../network/supabase_config.dart';
import '../ui/care_icon.dart';

/// One home-care category from `public.service_categories`
/// (supabase/services.sql) — the same rows the website shows as its hero
/// tiles (`allcuro_web/src/state/content.ts` → toCategory).
@immutable
class ContentCategory {
  /// Category name services point at (`services.category_id`), e.g. 'Nursing Care'.
  final String id;

  /// URL segment, e.g. 'nursing' → /category-services/nursing.
  final String slug;
  final String label;
  final String blurb;

  /// Care icon key (`assets/icons/care/<icon>.svg`).
  final String icon;

  /// Illustration key (`assets/images/categories/<art>.png`).
  final String art;
  final Color ink;
  final Color wash;

  /// Page to open instead of a services list, e.g. '/centres'.
  final String? href;
  final String? imageUrl;

  const ContentCategory({
    required this.id,
    required this.slug,
    required this.label,
    this.blurb = '',
    this.icon = '',
    this.art = '',
    this.ink = const Color(0xFF26593B),
    this.wash = const Color(0xFFE7F4EB),
    this.href,
    this.imageUrl,
  });

  factory ContentCategory.fromRow(Map<String, dynamic> r) {
    String s(String k) => (r[k] ?? '').toString().trim();
    final href = s('href');
    final image = s('image_url');
    return ContentCategory(
      id: s('id'),
      slug: s('slug'),
      label: s('label'),
      blurb: s('blurb'),
      icon: s('icon'),
      art: s('art'),
      ink: _hex(s('ink')) ?? const Color(0xFF26593B),
      wash: _hex(s('wash')) ?? const Color(0xFFE7F4EB),
      href: href.isEmpty ? null : href,
      imageUrl: image.isEmpty ? null : image,
    );
  }

  static Color? _hex(String v) {
    final h = v.replaceFirst('#', '');
    if (h.length != 6) return null;
    final n = int.tryParse(h, radix: 16);
    return n == null ? null : Color(0xFF000000 | n);
  }

  /// App route for the tile: its own page (Care Centres → /centres) or its services list.
  String get route => href ?? '/category-services/$slug';

  CareTone get tone => CareTone(ink, wash);

  /// Bundled 3D illustration for [art] (falls back to the service artwork
  /// of the same name, then the "see all" tile).
  String get illustration {
    // Hospital Companion has no category artwork; the app uses the companion service art.
    if (slug == 'hospital-companion' && (art.isEmpty || art == 'caregiver')) return CareIllustrations.hospitalCompanion;
    if (_categoryArt.contains(art)) return 'assets/images/categories/$art.png';
    if (_serviceArt.contains(art)) return 'assets/images/services/$art.png';
    if (_categoryArt.contains(icon)) return 'assets/images/categories/$icon.png';
    if (_serviceArt.contains(icon)) return 'assets/images/services/$icon.png';
    return CareIllustrations.seeAll;
  }

  static const _categoryArt = {
    'nursing', 'mother_baby', 'elder_care', 'physio', 'doctor', 'care_centre', 'caregiver', //
    'diagnostics', 'wellness', 'equipment',
  };
  static const _serviceArt = {'companionship', 'med_reminder', 'mother', 'baby', 'nutrition', 'wheelchair'};
}

/// Built-in categories, identical to the website's `data/categories.ts`.
/// Shown until (or unless) the database returns some.
const bundledCategories = <ContentCategory>[
  ContentCategory(
    id: 'Nursing Care',
    slug: 'nursing',
    label: 'Nursing Services',
    blurb: 'Catheter, IV, injections, wound care & vital monitoring',
    icon: 'nursing',
    art: 'nursing',
    ink: Color(0xFF26593B),
    wash: Color(0xFFE7F4EB),
  ),
  ContentCategory(
    id: 'Mother & Baby Care',
    slug: 'mother-baby',
    label: 'Mother & Baby',
    blurb: 'Postnatal recovery, lactation guidance & newborn care',
    icon: 'mother_baby',
    art: 'mother_baby',
    ink: Color(0xFFBE185D),
    wash: Color(0xFFFDEEF4),
  ),
  ContentCategory(
    id: 'Elder Care',
    slug: 'elder-care',
    label: 'Elder Care',
    blurb: 'Assisted bathing, mobility, daily companionship & support',
    icon: 'elder_care',
    art: 'elder_care',
    ink: Color(0xFFB45309),
    wash: Color(0xFFFEF3E2),
  ),
  ContentCategory(
    id: 'Physiotherapy',
    slug: 'physiotherapy',
    label: 'Physiotherapy',
    blurb: 'Mobility rehab, stroke recovery & post-op therapy',
    icon: 'physio',
    art: 'physio',
    ink: Color(0xFF1D4ED8),
    wash: Color(0xFFEAF0FE),
  ),
  ContentCategory(
    id: 'Doctor Care',
    slug: 'doctor-care',
    label: 'Doctor Visit',
    blurb: 'Doctor & geriatric physician consultations at home',
    icon: 'doctor',
    art: 'doctor',
    ink: Color(0xFF6D28D9),
    wash: Color(0xFFF2EDFE),
  ),
  ContentCategory(
    id: 'Hospital Companion',
    slug: 'hospital-companion',
    label: 'Hospital Companion',
    blurb: 'Non-clinical support during a hospital visit',
    icon: 'companionship',
    art: 'caregiver',
    ink: Color(0xFF0F766E),
    wash: Color(0xFFE3F5F2),
  ),
  ContentCategory(
    id: 'Caregivers',
    slug: 'caregiver',
    label: 'Caregivers',
    blurb: 'Compassionate bedside care, feeding & daily mobility',
    icon: 'caregiver',
    art: 'caregiver',
    ink: Color(0xFFC2410C),
    wash: Color(0xFFFFEFE6),
  ),
  ContentCategory(
    id: 'Care Centres',
    slug: 'care-centres',
    label: 'Care Centres',
    blurb: 'Verified assisted living, hospice & recovery facilities',
    href: '/centres',
    icon: 'care_centre',
    art: 'care_centre',
    ink: Color(0xFF0369A1),
    wash: Color(0xFFE6F3FB),
  ),
];

/// Active categories in the admin's order (`service_categories`, is_active,
/// sort_order). Falls back to [bundledCategories] without Supabase, on error
/// or when the table is empty.
final serviceCategoriesProvider = FutureProvider<List<ContentCategory>>((ref) async {
  final client = supabaseOrNull;
  if (client == null) return bundledCategories;
  try {
    final rows = await client
        .from('service_categories')
        .select('id, slug, label, blurb, icon, art, ink, wash, href, image_url')
        .eq('is_active', true)
        .order('sort_order');
    final list = [
      for (final r in rows)
        if ((r['slug'] ?? '').toString().isNotEmpty) ContentCategory.fromRow(r),
    ];
    return list.isEmpty ? bundledCategories : list;
  } catch (e) {
    debugPrint('Categories: using built-in list — $e');
    return bundledCategories;
  }
});

/// The categories to show right now: live rows once loaded, else the built-in list.
final currentCategoriesProvider = Provider<List<ContentCategory>>(
  (ref) => ref.watch(serviceCategoriesProvider).valueOrNull ?? bundledCategories,
);

/// Category for a route segment (slug) or category id, if known.
ContentCategory? findCategory(List<ContentCategory> all, String key) {
  final k = key.toLowerCase().trim();
  for (final c in all) {
    if (c.slug.toLowerCase() == k || c.id.toLowerCase() == k) return c;
  }
  return null;
}
