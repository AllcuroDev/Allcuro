import { supabase } from './supabase';
import { ORDER_SELECT, withCustomerPhones, type OrderRecord } from './orders';

// Customers panel (supabase/customers.sql): the customer list with booking
// totals, one customer's orders and saved addresses, and the account switches
// (tester, blocked, internal note). Messages go through admin_send_notification
// (lib/broadcasts.ts) with target 'user'.

export type CustomerFilter = 'all' | 'booked' | 'never' | 'testers' | 'blocked';

export interface CustomerRow {
  id: string;
  full_name: string;
  phone: string | null;
  email: string | null;
  city: string | null;
  avatar_url: string | null;
  created_at: string;
  is_tester: boolean;
  is_blocked: boolean;
  admin_note: string;
  orders_count: number;
  paid_total: number;
  last_order_at: string | null;
  active_orders: number;
}

export interface CustomerAddress {
  id: string;
  tag: string;
  title: string;
  house_no: string;
  address_line: string;
  landmark: string;
  locality: string;
  city: string;
  pincode: string;
  is_default: boolean;
}

/** One-line address as the customer saved it. */
export const addressText = (a: CustomerAddress) =>
  [a.house_no, a.address_line, a.landmark, a.locality, a.city, a.pincode].map((x) => (x ?? '').trim()).filter(Boolean).join(', ');

export async function listCustomers(query: string, filter: CustomerFilter): Promise<CustomerRow[]> {
  const { data, error } = await supabase.rpc('admin_customers', { p_query: query.trim(), p_filter: filter, p_limit: 500 });
  if (error) throw new Error(error.message);
  return ((data ?? []) as CustomerRow[]).map((r) => ({
    ...r,
    orders_count: Number(r.orders_count) || 0,
    paid_total: Number(r.paid_total) || 0,
    active_orders: Number(r.active_orders) || 0,
  }));
}

export async function customerOrders(userId: string): Promise<OrderRecord[]> {
  const { data, error } = await supabase
    .from('orders')
    .select(ORDER_SELECT)
    .eq('customer_id', userId)
    .order('created_at', { ascending: false })
    .limit(500);
  if (error) throw new Error(error.message);
  return withCustomerPhones((data as OrderRecord[]) ?? []);
}

export async function customerAddresses(userId: string): Promise<CustomerAddress[]> {
  const { data, error } = await supabase
    .from('customer_addresses')
    .select('id, tag, title, house_no, address_line, landmark, locality, city, pincode, is_default')
    .eq('user_id', userId)
    .order('is_default', { ascending: false })
    .order('created_at');
  if (error) throw new Error(error.message);
  return (data as CustomerAddress[]) ?? [];
}

export async function updateCustomer(
  userId: string,
  patch: { isTester?: boolean; isBlocked?: boolean; adminNote?: string },
): Promise<void> {
  const { error } = await supabase.rpc('admin_update_customer', {
    p_user: userId,
    p_is_tester: patch.isTester ?? null,
    p_is_blocked: patch.isBlocked ?? null,
    p_admin_note: patch.adminNote ?? null,
  });
  if (error) throw new Error(error.message);
}

/** Test partner on/off (staff with Partners & Approvals or Customers). */
export async function setPartnerTester(partnerId: string, on: boolean): Promise<void> {
  const { error } = await supabase.rpc('admin_set_partner_tester', { p_partner: partnerId, p_on: on });
  if (error) throw new Error(error.message);
}
