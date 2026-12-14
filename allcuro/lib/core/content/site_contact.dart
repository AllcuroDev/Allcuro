import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../network/supabase_config.dart';

/// Cities served before the admin's list loads — same defaults as the
/// website (`allcuro_web/src/data/site.ts` → `cities`).
const defaultServedCities = ['Bengaluru', 'Delhi-NCR', 'Mumbai', 'Hyderabad'];

/// ALLCURO's care-desk contact details, edited by the admin in
/// `public.site_settings` (key `contact`). Empty strings when the app runs
/// without Supabase or the row is missing — screens then simply leave the
/// number out instead of showing a made-up one.
@immutable
class SiteContact {
  final String phoneDisplay;
  final String phone;
  final String whatsapp;
  final String email;

  /// Office address for receipts (contact.address); '' until the admin sets one.
  final String address;

  /// "Cities served" (contact.cities, comma separated in the admin).
  final List<String> cities;

  const SiteContact({
    this.phoneDisplay = '',
    this.phone = '',
    this.whatsapp = '',
    this.email = '',
    this.address = '',
    this.cities = defaultServedCities,
  });

  static const empty = SiteContact();

  bool get hasPhone => phoneDisplay.isNotEmpty;

  /// Number to dial for the care desk ('' when none is set).
  String get dialNumber => phone.isNotEmpty ? phone : phoneDisplay;

  bool get hasWhatsapp => whatsapp.replaceAll(RegExp(r'\D'), '').isNotEmpty;

  /// `https://wa.me/<digits>` like the website's `site.whatsappHref`; null when unset.
  Uri? get whatsappUri {
    final digits = whatsapp.replaceAll(RegExp(r'\D'), '');
    return digits.isEmpty ? null : Uri.parse('https://wa.me/$digits');
  }

  Uri? get emailUri => email.isEmpty ? null : Uri(scheme: 'mailto', path: email);

  factory SiteContact.fromJson(Map<String, dynamic> json) {
    String s(String key) => (json[key] ?? '').toString().trim();
    final display = s('phoneDisplay');
    final cities = s('cities').split(',').map((c) => c.trim()).where((c) => c.isNotEmpty).toList();
    return SiteContact(
      phoneDisplay: display.isNotEmpty ? display : s('phone'),
      phone: s('phone'),
      whatsapp: s('whatsapp'),
      email: s('email'),
      address: s('address'),
      cities: cities.isEmpty ? defaultServedCities : cities,
    );
  }
}

/// Home-page copy from `site_settings` (key `home`), as on the website's hero.
/// Empty strings mean "not set by the admin" — screens keep their own copy.
@immutable
class SiteHomeCopy {
  final String headline;
  final String highlight;
  final String tilesTitle;

  const SiteHomeCopy({this.headline = '', this.highlight = '', this.tilesTitle = ''});

  static const empty = SiteHomeCopy();

  factory SiteHomeCopy.fromJson(Map<String, dynamic> json) {
    String s(String key) => (json[key] ?? '').toString().trim();
    return SiteHomeCopy(headline: s('headline'), highlight: s('highlight'), tilesTitle: s('tilesTitle'));
  }
}

/// Every `public.site_settings` row the app uses (readable without login).
@immutable
class SiteSettings {
  final SiteContact contact;
  final SiteHomeCopy home;

  const SiteSettings({this.contact = SiteContact.empty, this.home = SiteHomeCopy.empty});

  static const empty = SiteSettings();
}

/// Reads `site_settings` once (key, value), like the website's content loader
/// (`allcuro_web/src/state/content.ts` → applySettings).
final siteSettingsProvider = FutureProvider<SiteSettings>((ref) async {
  final client = supabaseOrNull;
  if (client == null) return SiteSettings.empty;
  try {
    final rows = await client.from('site_settings').select('key, value');
    Map<String, dynamic>? valueOf(String key) {
      for (final r in rows) {
        if (r['key'] == key && r['value'] is Map) return Map<String, dynamic>.from(r['value'] as Map);
      }
      return null;
    }

    final contact = valueOf('contact');
    final home = valueOf('home');
    return SiteSettings(
      contact: contact == null ? SiteContact.empty : SiteContact.fromJson(contact),
      home: home == null ? SiteHomeCopy.empty : SiteHomeCopy.fromJson(home),
    );
  } catch (e) {
    debugPrint('Site settings: not loaded — $e');
  }
  return SiteSettings.empty;
});

final siteContactProvider = FutureProvider<SiteContact>((ref) async {
  final settings = await ref.watch(siteSettingsProvider.future);
  return settings.contact;
});

/// The care-desk number once loaded, or '' (never a placeholder number).
final careDeskPhoneProvider = Provider<String>(
  (ref) => ref.watch(siteContactProvider).valueOrNull?.phoneDisplay ?? '',
);
