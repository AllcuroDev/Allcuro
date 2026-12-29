import React from 'react';
import type { PartnerRecord } from '../../lib/supabase';
import { workType } from '../../lib/partners';

/** "Freelance" / "Full-time", shown under a partner's name (nothing for care centres). */
export const WorkTypeTag: React.FC<{ partner: PartnerRecord }> = ({ partner }) => {
  const w = workType(partner);
  return w ? (
    <div className="partner-work-type">
      <span className={`order-badge ${w.tone}`}>{w.label}</span>
    </div>
  ) : null;
};
