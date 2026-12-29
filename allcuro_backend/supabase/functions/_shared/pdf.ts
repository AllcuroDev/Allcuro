// The PDFs attached to the "visit completed" emails (function `email`):
//   buildReceiptPdf  the bill — same content as the website's
//                    /bookings/:id/receipt (a payment receipt, not a GST invoice)
//   buildReportPdf   orders.report, the Vital Signs & Visit Report. Labels match
//                    allcuro_admin/src/lib/visitReport.ts; keep them in sync.
// Times are shown in India time. Text the font can't draw (scripts other than
// Latin / Devanagari, emoji) is replaced with '?'.

import './legacy_proto.ts'; // first: fontkit needs it while loading
import { PDFDocument, rgb, type PDFFont, type PDFPage } from 'npm:pdf-lib@1.17.1';
// fontkit's Devanagari shaping expects this as a global (it sets itself).
import 'npm:regenerator-runtime@0.14.1';
import fontkit from 'npm:@pdf-lib/fontkit@1.1.1';
import { BOLD_B64, REGULAR_B64 } from './fonts.ts';

// deno-lint-ignore no-explicit-any
type Json = Record<string, any>;

export interface PdfOrder {
  code: string;
  type: string;
  visit_kind: string | null;
  title: string;
  item: Json | null;
  slot: string;
  patient: Json | null;
  contact_name: string;
  address: string;
  lines: { label: string; amount: number }[] | null;
  discount: number;
  amount: number;
  status: string;
  payment_status: string;
  payment_method: string;
  cf_order_id: string | null;
  cf_payment_id: string | null;
  paid_at: string | null;
  started_at: string | null;
  completed_at: string | null;
  report: Json | null;
}

export interface PdfContact {
  phoneDisplay?: string;
  email?: string;
  address?: string;
}

const GREEN = rgb(0.149, 0.349, 0.231);
const INK = rgb(0.09, 0.137, 0.11);
const GREY = rgb(0.42, 0.45, 0.5);
const LINE = rgb(0.88, 0.9, 0.89);
const SOFT = rgb(0.95, 0.97, 0.96);
const RED = rgb(0.72, 0.11, 0.11);

const W = 595.28;
const H = 841.89;
const M = 40;
const INNER = W - M * 2;

const bytes = (b64: string) => Uint8Array.from(atob(b64), (c) => c.charCodeAt(0));
const s = (v: unknown) => (v == null ? '' : String(v)).trim();

export const pdfDate = (v: unknown): string => {
  if (v == null || v === '') return '—';
  const d = new Date(typeof v === 'string' && /^\d+$/.test(v) ? Number(v) : (v as string | number));
  if (Number.isNaN(d.getTime())) return '—';
  return d
    .toLocaleString('en-IN', { timeZone: 'Asia/Kolkata', day: 'numeric', month: 'short', year: 'numeric', hour: 'numeric', minute: '2-digit' })
    .replace(/\u202f/g, ' ');
};

const money = (n: number) =>
  `${n < 0 ? '– ' : ''}₹${Math.abs(n).toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}`;

/** A top-down writer that wraps text and starts new pages by itself. */
class Sheet {
  page!: PDFPage;
  y = 0;
  constructor(
    readonly doc: PDFDocument,
    readonly regular: PDFFont,
    readonly bold: PDFFont,
    readonly chars: Set<number>,
  ) {
    this.newPage();
  }

  static async create(title: string): Promise<Sheet> {
    const doc = await PDFDocument.create();
    doc.registerFontkit(fontkit);
    // subset: true also records the widths of joined glyphs (Hindi conjuncts);
    // without it they overlap. Latin ligatures (fi, fl) aren't needed.
    const opts = { subset: true, features: { liga: false } };
    const regular = await doc.embedFont(bytes(REGULAR_B64), opts);
    const bold = await doc.embedFont(bytes(BOLD_B64), opts);
    doc.setTitle(title);
    doc.setAuthor('ALLCURO');
    return new Sheet(doc, regular, bold, new Set(regular.getCharacterSet()));
  }

  newPage() {
    this.page = this.doc.addPage([W, H]);
    this.y = H - M;
  }

  /** Room for `h` more points, else a new page. */
  need(h: number) {
    if (this.y - h < M + 24) this.newPage();
  }

  clean(v: string) {
    return [...v.replace(/\t/g, ' ')].map((c) => (c === '\n' || this.chars.has(c.codePointAt(0)!) ? c : '?')).join('');
  }

  wrap(text: string, font: PDFFont, size: number, width: number): string[] {
    const out: string[] = [];
    for (const para of this.clean(text).split('\n')) {
      let line = '';
      for (let word of para.split(/\s+/).filter(Boolean)) {
        // A single word wider than the column is cut to fit.
        while (font.widthOfTextAtSize(word, size) > width) {
          if (line) out.push(line);
          line = '';
          const chars = [...word];
          let n = chars.length;
          while (n > 1 && font.widthOfTextAtSize(chars.slice(0, n).join(''), size) > width) n--;
          out.push(chars.slice(0, n).join(''));
          word = chars.slice(n).join('');
        }
        const next = line ? `${line} ${word}` : word;
        if (word && font.widthOfTextAtSize(next, size) > width) {
          out.push(line);
          line = word;
        } else line = next;
      }
      out.push(line);
    }
    return out;
  }

  draw(text: string, x: number, y: number, size: number, o: { bold?: boolean; color?: ReturnType<typeof rgb>; right?: boolean } = {}) {
    const font = o.bold ? this.bold : this.regular;
    const t = this.clean(text);
    this.page.drawText(t, { x: o.right ? x - font.widthOfTextAtSize(t, size) : x, y, size, font, color: o.color ?? INK });
  }

  para(text: string, size = 10, o: { bold?: boolean; color?: ReturnType<typeof rgb> } = {}) {
    for (const l of this.wrap(text, o.bold ? this.bold : this.regular, size, INNER)) {
      this.need(size * 1.5);
      this.y -= size * 1.5;
      this.draw(l, M, this.y, size, o);
    }
  }

  heading(text: string) {
    this.need(60);
    this.y -= 26;
    this.draw(text, M, this.y, 12, { bold: true, color: GREEN });
    this.y -= 4;
  }

  rule(color = LINE, thickness = 0.7) {
    this.page.drawLine({ start: { x: M, y: this.y }, end: { x: W - M, y: this.y }, thickness, color });
  }

  header(contact: PdfContact, title: string, sub: string[]) {
    let left = this.y - 16;
    this.draw('ALLCURO', M, left, 20, { bold: true, color: GREEN });
    const about = [
      'Healthcare, Made Simple.',
      ...(contact.address ? this.wrap(contact.address, this.regular, 8.5, 250) : []),
      [contact.phoneDisplay, contact.email].filter(Boolean).join('  |  '),
      'allcuro.com',
    ].filter(Boolean);
    for (const l of about) this.draw(l, M, (left -= 13), 8.5, { color: GREY });
    let right = this.y - 14;
    this.draw(title, W - M, right, 14, { bold: true, right: true });
    for (const l of sub) this.draw(l, W - M, (right -= 14), 9, { color: GREY, right: true });
    this.y = Math.min(left, right) - 12;
    this.rule(GREEN, 2);
    this.y -= 8;
  }

  /** Label / value pairs in two columns. */
  grid(rows: [string, string][]) {
    const col = INNER / 2 - 10;
    for (let i = 0; i < rows.length; i += 2) {
      const pair = rows.slice(i, i + 2).map(([k, v]) => ({ k, v: this.wrap(v || '—', this.regular, 10, col) }));
      const h = 14 + Math.max(...pair.map((p) => p.v.length)) * 13 + 5;
      this.need(h);
      pair.forEach((p, j) => {
        const x = M + j * (INNER / 2 + 10);
        this.draw(p.k.toUpperCase(), x, this.y - 11, 7.5, { color: GREY });
        p.v.forEach((l, n) => this.draw(l, x, this.y - 24 - n * 13, 10));
      });
      this.y -= h;
    }
  }

  async finish(footer: string): Promise<Uint8Array> {
    const pages = this.doc.getPages();
    pages.forEach((p, i) => {
      this.page = p;
      this.draw(`${footer}  |  Page ${i + 1} of ${pages.length}`, M, 26, 7.5, { color: GREY });
    });
    return await this.doc.save();
  }
}

export async function buildReceiptPdf(o: PdfOrder, provider: string, contact: PdfContact): Promise<Uint8Array> {
  const p = await Sheet.create(`ALLCURO payment receipt ${o.code}`);
  const refunded = o.payment_status === 'refunded';
  p.header(contact, 'Payment Receipt', [`Receipt no. ${o.code}`, pdfDate(o.paid_at), ...(refunded ? ['REFUNDED'] : [])]);
  p.grid(
    (
      [
        ['Booking', o.code],
        ['Type', 'Home visit'],
        ['Service', o.title],
        ['Professional', provider],
        ['Scheduled', s(o.slot)],
        ['Completed on', o.completed_at ? pdfDate(o.completed_at) : ''],
        ['Patient', s(o.patient?.name)],
        ['Billed to', s(o.contact_name) || '—'],
        ['Address', s(o.address)],
      ] as [string, string][]
    ).filter(([, v]) => v),
  );

  const row = (label: string, value: string, opt: { bold?: boolean; color?: ReturnType<typeof rgb> } = {}) => {
    const size = opt.bold ? 12 : 10;
    const lines = p.wrap(label, opt.bold ? p.bold : p.regular, size, INNER - 120);
    p.need(lines.length * 15 + 10);
    lines.forEach((l, i) => p.draw(l, M, p.y - 16 - i * 15, size, opt));
    p.draw(value, W - M, p.y - 16, size, { ...opt, right: true });
    p.y -= lines.length * 15 + 9;
    p.rule(opt.bold ? INK : LINE, opt.bold ? 1.2 : 0.7);
  };
  p.y -= 10;
  row('DESCRIPTION', 'AMOUNT', { color: GREY });
  const lines = Array.isArray(o.lines) && o.lines.length ? o.lines : [{ label: o.title, amount: o.amount }];
  for (const l of lines) row(s(l.label), money(Number(l.amount)), Number(l.amount) < 0 ? { color: GREEN } : {});
  if (Number(o.discount) > 0) row('Total discount', money(-Number(o.discount)));
  row(refunded ? 'Amount paid (refunded)' : 'Amount paid', money(Number(o.amount)), { bold: true });
  p.y -= 12;
  p.grid(
    (
      [
        ['Paid on', pdfDate(o.paid_at)],
        ['Method', o.payment_method ? `Cashfree · ${o.payment_method.replace(/_/g, ' ')}` : 'Cashfree'],
        ['Payment ID', s(o.cf_payment_id)],
        ['Payment reference', s(o.cf_order_id)],
        ['Coupon', s(o.item?.couponTitle)],
      ] as [string, string][]
    ).filter(([, v]) => v),
  );
  p.y -= 8;
  p.para(
    `${refunded ? 'This payment has been refunded to the original payment method.' : 'Thank you for choosing ALLCURO.'} ` +
      'This is a computer-generated payment receipt and needs no signature. It is not a tax invoice.',
    8.5,
    { color: GREY },
  );
  return await p.finish(`ALLCURO payment receipt ${o.code}`);
}

const INTERVALS: [string, string][] = [
  ['arrival', 'Arrival'],
  ['mid', 'Mid-visit'],
  ['departure', 'Departure'],
];
const PARAMS: [string, string][] = [
  ['bloodPressure', 'Blood pressure (mmHg)'],
  ['pulse', 'Heart rate / pulse (BPM)'],
  ['spo2', 'Oxygen saturation (SpO2 %)'],
  ['bloodSugar', 'Blood sugar (mg/dL)'],
  ['respiratoryRate', 'Respiratory rate (breaths/min)'],
  ['temperature', 'Body temp'],
  ['pain', 'Pain level (0–10)'],
];
const ALERTS = ['Specialist referral recommended', 'Emergency contact / family notified'];

/** "120/80", "72 · Regular", "98.6 °F"… '—' when not taken. */
export function formatReading(field: string, r: Json | null | undefined): string {
  const v = s(r?.[field]);
  if (!v) return '—';
  if (field === 'pulse') return `${v} · ${s(r?.pulseRhythm) || 'Regular'}`;
  if (field === 'spo2') return `${v}%`;
  if (field === 'bloodSugar') return `${v} (${s(r?.sugarContext) || 'Random'})`;
  if (field === 'temperature') return `${v} °${s(r?.tempUnit) || 'F'}`;
  if (field === 'pain') return `${v} / 10`;
  return v;
}

const list = (v: unknown): string[] => (Array.isArray(v) ? v.map(s).filter(Boolean) : []);

export async function buildReportPdf(o: PdfOrder, provider: string, contact: PdfContact): Promise<Uint8Array> {
  const r = o.report ?? {};
  const p = await Sheet.create(`ALLCURO visit report ${o.code}`);
  p.header(contact, 'Visit Report', [`Booking ${o.code}`, 'Vital signs & visit report']);
  p.grid([
    ['Patient', s(o.patient?.name)],
    ['Age / gender', [s(o.patient?.age), s(o.patient?.gender)].filter(Boolean).join(' / ')],
    ['Service', o.title],
    ['Attended by', provider || s(r.partnerSignature)],
    ['Visit started', pdfDate(o.started_at)],
    ['Visit completed', pdfDate(o.completed_at)],
  ]);

  p.heading('Vital signs');
  const xs = [M + 8, M + 215, M + 320, M + 425];
  const rowH = 21;
  const tableRow = (cells: string[], head = false) => {
    p.need(rowH);
    if (head) p.page.drawRectangle({ x: M, y: p.y - rowH, width: INNER, height: rowH, color: SOFT });
    cells.forEach((c, i) => p.draw(c, xs[i], p.y - 14, 9.5, { bold: head || i === 0 }));
    p.y -= rowH;
    p.rule();
  };
  p.y -= 6;
  // Mid-visit readings are no longer taken: shown only on older reports that have them.
  const intervals = INTERVALS.filter(([i]) => i !== 'mid' || PARAMS.some(([key]) => s(r.vitals?.mid?.[key])));
  tableRow(['Reading', ...intervals.map(([, l]) => l)], true);
  for (const [key, label] of PARAMS) tableRow([label, ...intervals.map(([i]) => formatReading(key, r.vitals?.[i]))]);

  const bullets = (title: string, items: string[]) => {
    if (!items.length) return;
    p.heading(title);
    for (const i of items) p.para(`•  ${i}`, 10, ALERTS.includes(i) ? { bold: true, color: RED } : {});
  };
  bullets('Services rendered', list(r.services));
  bullets('Patient condition', list(r.conditions));
  if (s(r.notes)) {
    p.heading('Notes');
    p.para(s(r.notes));
  }

  p.heading('Confirmed by');
  p.y -= 4;
  p.grid([
    ['Attending professional', s(r.partnerSignature)],
    ['Patient / caregiver', s(r.patientSignature)],
    ['Signed on', pdfDate(r.partnerSignedAt)],
    ['Signed on', pdfDate(r.patientSignedAt)],
  ]);
  p.y -= 6;
  p.para(
    'This report records the readings and care noted during the home visit. It is not a diagnosis. In an emergency, call your doctor or the nearest hospital.',
    8.5,
    { color: GREY },
  );
  return await p.finish(`ALLCURO visit report ${o.code}  |  Confidential health information`);
}

/** Base64 for an email attachment, in chunks (large arrays overflow the call stack). */
export function toBase64(data: Uint8Array): string {
  let bin = '';
  for (let i = 0; i < data.length; i += 0x8000) bin += String.fromCharCode(...data.subarray(i, i + 0x8000));
  return btoa(bin);
}
