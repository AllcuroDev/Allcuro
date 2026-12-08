import 'models/profile.dart';
import 'models/profile_menu_row.dart';

/// Local data source for the signed-in member's profile. Stands in for a
/// future call through [ApiClient] — the repository above it doesn't care
/// whether this comes from here or from the network.
class ProfileService {
  const ProfileService();

  Future<Profile> fetchCurrent() async => _profile;
}

const _profile = Profile(
  name: '',
  initials: '',
  phone: '',
  email: '',
  verified: false,
  menuRows: [
    // Same rows as the website's ProfilePage (AccountPages.tsx). Hints that
    // depend on live data (active bookings, saved addresses, KYC, care desk
    // number) are filled in by the profile screen.
    ProfileMenuRow(iconKey: 'bookings', label: 'My bookings', hint: 'View history'),
    ProfileMenuRow(iconKey: 'location', label: 'Saved addresses', hint: 'Home, family and work'),
    ProfileMenuRow(iconKey: 'badge', label: 'ID verification', hint: 'Unlocks live-in bookings'),
    ProfileMenuRow(iconKey: 'support', label: 'Help & SOS', hint: '24/7'),
    ProfileMenuRow(iconKey: 'faq', label: 'FAQs', hint: 'Common questions about home care'),
    ProfileMenuRow(iconKey: 'privacy', label: 'Privacy Policy', hint: 'How we use and protect your data'),
    ProfileMenuRow(iconKey: 'terms', label: 'Terms & Conditions', hint: 'Rules for using ALLCURO'),
    ProfileMenuRow(iconKey: 'delete', label: 'Delete account', hint: 'Permanently delete your account'),
  ],
);
