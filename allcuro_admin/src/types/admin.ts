export type NavSection =
  | 'overview'
  | 'orders'
  | 'verification'
  | 'live_ops'
  | 'centres_beds'
  | 'payouts'
  | 'compliance'
  | 'analytics'
  | 'services'
  | 'equipment'
  | 'medicines'
  | 'coupons'
  | 'content'
  | 'notifications'
  | 'customers'
  | 'payment_test'
  | 'support'
  | 'team';

/**
 * Sections a sub-admin can be given (admin_staff.sections). The database
 * checks the same ids (public.has_admin_section). Overview and the helpdesk
 * are open to everyone in the panel; Team is the full admin's only.
 */
export type StaffSection = Exclude<NavSection, 'overview' | 'support' | 'team' | 'payment_test'>;

export const STAFF_SECTIONS: { id: StaffSection; label: string; hint: string }[] = [
  { id: 'orders', label: 'Bookings & Orders', hint: 'Assign partners, complete or cancel orders' },
  { id: 'verification', label: 'Partners & Approvals', hint: 'Review KYC, approve, edit partners and their rates' },
  { id: 'live_ops', label: 'Live Shifts & SOS', hint: 'Live visits, GPS and SOS alerts' },
  { id: 'centres_beds', label: 'Care Centres & Beds', hint: 'Centre rooms, staff, equipment and admissions' },
  { id: 'payouts', label: 'Payouts Ledger', hint: 'Partner earnings, payouts and commission' },
  { id: 'compliance', label: 'Compliance & Licenses', hint: 'Read partner documents and licences' },
  { id: 'analytics', label: 'Cities & Demand', hint: 'Demand and partner analytics' },
  { id: 'services', label: 'Services Catalog', hint: 'Service categories, services and artwork' },
  { id: 'equipment', label: 'Equipment', hint: 'Rental equipment catalog' },
  { id: 'medicines', label: 'Medicines', hint: 'Medicines catalog' },
  { id: 'coupons', label: 'Coupons & Discounts', hint: 'Coupon codes and automatic discounts' },
  { id: 'content', label: 'Site Content & FAQs', hint: 'Contact details, home page and FAQs' },
  { id: 'notifications', label: 'Send Notifications', hint: 'Send messages and offers; choose which events are emailed' },
  { id: 'customers', label: 'Customers', hint: 'Customer accounts, their orders, messages, testers and blocking' },
];
