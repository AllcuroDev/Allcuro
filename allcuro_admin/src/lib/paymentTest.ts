import { supabase } from './supabase';

// Full-admin payment test: a small real Cashfree order with no booking behind
// it (payments Edge Function routes test-info / test-create / test-status).

export interface TestInfo {
  environment: 'sandbox' | 'production';
  configured: boolean;
  apiVersion: string;
}

export interface TestOrder {
  cfOrderId: string;
  amount: number;
  paymentSessionId: string;
  environment: 'sandbox' | 'production';
}

export interface TestStatus {
  cfOrderId: string;
  orderStatus: string;
  amount: number;
  environment: string;
  payments: { id: string; status: string; method: string; message: string; time: string | null }[];
}

async function call<T>(route: string, body: Record<string, unknown> = {}): Promise<T> {
  const { data, error } = await supabase.functions.invoke(`payments/${route}`, { body });
  if (!error) return data as T;
  const reply = await (error as { context?: Response }).context?.json?.().catch(() => null);
  throw new Error(reply?.error ?? error.message);
}

export const testInfo = () => call<TestInfo>('test-info');
export const createTestOrder = (amount: number) => call<TestOrder>('test-create', { amount });
export const testOrderStatus = (cfOrderId: string) => call<TestStatus>('test-status', { cfOrderId });

/* eslint-disable @typescript-eslint/no-explicit-any */
let sdk: Promise<any> | null = null;
function loadSdk(): Promise<any> {
  const w = window as any;
  if (w.Cashfree) return Promise.resolve(w.Cashfree);
  sdk ??= new Promise((resolve, reject) => {
    const s = document.createElement('script');
    s.src = 'https://sdk.cashfree.com/js/v3/cashfree.js';
    s.async = true;
    s.onload = () => resolve(w.Cashfree);
    s.onerror = () => {
      sdk = null;
      reject(new Error('Could not load Cashfree checkout. Check your connection.'));
    };
    document.head.appendChild(s);
  });
  return sdk;
}

/** Opens Cashfree's checkout popup; resolves when it closes (paid or not — check the status after). */
export async function openCheckout(order: TestOrder): Promise<string | null> {
  const Cashfree = await loadSdk();
  const cf = Cashfree({ mode: order.environment });
  const result = await cf.checkout({ paymentSessionId: order.paymentSessionId, redirectTarget: '_modal' });
  return result?.error ? String(result.error.message ?? result.error.code ?? 'Checkout closed') : null;
}
