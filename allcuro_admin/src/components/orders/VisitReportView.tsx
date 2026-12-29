import React from 'react';
import { createPortal } from 'react-dom';
import { AlertTriangle, Printer } from 'lucide-react';
import { kindTitle, fmtDateTime, minutesBetween, minutesLabel, type OrderRecord } from '../../lib/orders';
import {
  ACKNOWLEDGMENT,
  ALERT_CONDITIONS,
  CONDITIONS,
  SERVICES_RENDERED,
  VITAL_INTERVALS,
  VITAL_PARAMS,
  fmtStamp,
  formatReading,
  parseReport,
  type VisitReport,
} from '../../lib/visitReport';

// orders.report as the ALLCURO "Doctor & Nurse Vital Signs & Visit Report".
// Print renders the same sheet into <body> and hides the app (see the
// `.print-sheet-root` rules in App.css), so the page prints on its own.

const Box: React.FC<{ on: boolean }> = ({ on }) => <span className="vr-box">{on ? '☑' : '☐'}</span>;

const Sheet: React.FC<{ order: OrderRecord; report: VisitReport }> = ({ order, report }) => {
  const extraServices = report.services.filter((s) => !SERVICES_RENDERED.includes(s));
  const extraConditions = report.conditions.filter((c) => !CONDITIONS.some((x) => x.label === c));
  const actual = minutesBetween(order.started_at, order.completed_at);
  const p = order.patient ?? {};
  // Mid-visit readings are no longer taken: shown only on older reports that have them.
  const intervals = VITAL_INTERVALS.filter((i) => i.key !== 'mid' || VITAL_PARAMS.some((v) => report.vitals.mid[v.key].trim()));
  return (
    <article className="vr-sheet">
      <header className="vr-head">
        <div className="vr-brand">ALLCURO</div>
        <h1>Doctor &amp; Nurse Vital Signs &amp; Visit Report</h1>
        <div className="vr-code">Booking {order.code}</div>
      </header>

      <section className="vr-grid">
        <div>
          <span>Patient name</span>
          <b>{p.name || '—'}</b>
        </div>
        <div>
          <span>Age / gender</span>
          <b>{[p.age, p.gender].filter(Boolean).join(' / ') || '—'}</b>
        </div>
        <div>
          <span>Visit date</span>
          <b>{fmtStamp(order.started_at ?? order.created_at).replace(/,.*$/, '')}</b>
        </div>
        <div>
          <span>Visit type</span>
          <b>{kindTitle(order)} — {order.title}</b>
        </div>
        <div>
          <span>Attending</span>
          <b>{order.partner?.display_name || report.partnerSignature || '—'}</b>
        </div>
        <div>
          <span>Time in / out</span>
          <b>
            {fmtDateTime(order.started_at)} → {fmtDateTime(order.completed_at)}
          </b>
        </div>
        <div className="is-wide">
          <span>Address</span>
          <b>{[order.address, order.locality, order.city].filter(Boolean).join(', ') || '—'}</b>
        </div>
        <div>
          <span>Booked duration</span>
          <b>{minutesLabel(order.duration_minutes)}</b>
        </div>
        <div>
          <span>Actual duration</span>
          <b>{minutesLabel(actual)}</b>
        </div>
      </section>

      {order.early_finish_reason && (
        <p className="vr-alert">
          <b>Finished early:</b> {order.early_finish_reason}
        </p>
      )}

      <h2>Vital signs log</h2>
      <table className="vr-table">
        <thead>
          <tr>
            <th>Parameter</th>
            <th>Unit</th>
            {intervals.map((i) => (
              <th key={i.key}>{i.title}</th>
            ))}
          </tr>
        </thead>
        <tbody>
          {VITAL_PARAMS.map((param) => (
            <tr key={param.key}>
              <td>{param.label}</td>
              <td className="vr-unit">{param.unit}</td>
              {intervals.map((i) => (
                <td key={i.key}>{formatReading(param.key, report.vitals[i.key])}</td>
              ))}
            </tr>
          ))}
        </tbody>
      </table>

      <div className="vr-two">
        <section>
          <h2>Clinical services rendered</h2>
          <ul className="vr-checks">
            {[...SERVICES_RENDERED, ...extraServices].map((s) => (
              <li key={s}>
                <Box on={report.services.includes(s)} /> {s}
              </li>
            ))}
          </ul>
        </section>
        <section>
          <h2>Patient condition</h2>
          <ul className="vr-checks">
            {[...CONDITIONS.map((c) => c.label), ...extraConditions].map((c) => {
              const on = report.conditions.includes(c);
              return (
                <li key={c} className={on && ALERT_CONDITIONS.includes(c) ? 'is-alert' : ''}>
                  <Box on={on} /> {c}
                </li>
              );
            })}
          </ul>
        </section>
      </div>

      <h2>Notes / observations</h2>
      <p className="vr-notes">{report.notes.trim() || '—'}</p>

      <p className="vr-ack">{ACKNOWLEDGMENT}</p>
      <div className="vr-two vr-signs">
        <div>
          <span>Attending doctor / nurse</span>
          <b className="vr-sign">{report.partnerSignature || '—'}</b>
          <small>Signed {fmtStamp(report.partnerSignedAt)}</small>
        </div>
        <div>
          <span>Patient / caregiver</span>
          <b className="vr-sign">{report.patientSignature || '—'}</b>
          <small>Signed {fmtStamp(report.patientSignedAt)}</small>
        </div>
      </div>
      <footer className="vr-foot">
        Last updated {fmtStamp(report.updatedAt ?? order.report_updated_at)} · allcuro.care
      </footer>
    </article>
  );
};

export const VisitReportView: React.FC<{ order: OrderRecord }> = ({ order }) => {
  const report = parseReport(order.report);
  if (!report) {
    return (
      <p className="date-sub">
        {order.status === 'in_progress'
          ? 'The partner hasn’t saved any of the report yet.'
          : 'No visit report — it is filled in during the visit, after the patient’s OTP.'}
      </p>
    );
  }

  const alerts = report.conditions.filter((c) => ALERT_CONDITIONS.includes(c));

  const print = () => {
    document.body.classList.add('is-printing-report');
    const done = () => {
      document.body.classList.remove('is-printing-report');
      window.removeEventListener('afterprint', done);
    };
    window.addEventListener('afterprint', done);
    window.print();
  };

  return (
    <div className="vr-wrap">
      <div className="vr-toolbar">
        {alerts.length > 0 ? (
          <span className="order-flag">
            <AlertTriangle size={13} /> {alerts.join(' · ')}
          </span>
        ) : (
          <span className="date-sub">{order.status === 'completed' ? 'Final report' : 'Draft — visit still running'}</span>
        )}
        <button className="btn-sm-primary" onClick={print}>
          <Printer size={13} /> Print report
        </button>
      </div>
      <Sheet order={order} report={report} />
      {createPortal(
        <div className="print-sheet-root">
          <Sheet order={order} report={report} />
        </div>,
        document.body,
      )}
    </div>
  );
};
