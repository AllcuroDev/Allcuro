-- ==============================================================================
-- ALLCURO — BOOKING v2: customers choose their professional; sub-services
-- Run after email.sql (last file). Safe to re-run.
--
-- 1. services.sub_services  A service can have sub-services the customer picks
--    while booking (e.g. Gynaecologist → Obstetrician / General Gynaecologist /
--    Fertility Specialist). Each is {id, name, detail}. They share the parent
--    service's price; the booked one is stored in orders.item.subService and
--    shown in the order title ("Gynaecologist · Obstetrician").
-- 2. Partner busy check. partner_free_for(partner, at, minutes) is
--    partner_available_at() AND no other active visit of theirs overlapping
--    [at, at + minutes], with a 30-minute travel gap either side.
--    partners_free_at(ids[], at, minutes) returns the free ones (the booking
--    pages grey out the busy ones). The payments function checks it too.
-- 3. Auto-assign. A visit booked with a chosen professional
--    (orders.item.requestedPartnerId) is assigned to them as soon as it is paid.
--    When they can't take it any more (turned off, no longer approved, test/real
--    mismatch) it stays `paid` for the admin to assign, as before. Visits booked
--    with "Any available professional" are still assigned by the admin, and the
--    admin can reassign any visit (admin_assign_partner, unchanged).
-- 4. Catalogue: Doctor Care sub-services, new Physiotherapy services list.
-- ==============================================================================

-- ------------------------------------------------------------------------------
-- 1. SUB-SERVICES
-- ------------------------------------------------------------------------------
alter table public.services add column if not exists sub_services jsonb not null default '[]'::jsonb;

do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'services_sub_services_array') then
    alter table public.services add constraint services_sub_services_array
      check (jsonb_typeof(sub_services) = 'array');
  end if;
end $$;

-- ------------------------------------------------------------------------------
-- 2. BUSY CHECK
-- ------------------------------------------------------------------------------

-- Is the partner free for a visit of p_minutes starting at p_at? On duty, inside
-- a freelancer's window, and not already on another visit (30 min travel gap).
create or replace function public.partner_free_for(
  p_partner uuid,
  p_at timestamp with time zone default now(),
  p_minutes integer default 60,
  p_except uuid default null
)
returns boolean language sql stable security definer set search_path = public as $$
  select public.partner_available_at(p_partner, p_at) and not exists (
    select 1
    from orders o
    cross join lateral (
      select coalesce(
        o.started_at,
        case when coalesce(o.item->>'slotAt', '') ~ '^\d{4}-\d{2}-\d{2}T'
             then (o.item->>'slotAt')::timestamptz end,
        o.paid_at,
        o.created_at
      ) as starts
    ) s
    where o.type = 'visit'
      and (o.id is distinct from p_except)
      and (
        (o.partner_id = p_partner and o.status in ('assigned', 'en_route', 'arrived', 'in_progress'))
        -- Paid but not assigned yet (the auto-assign didn't go through): still held.
        or (o.partner_id is null and o.status = 'paid' and o.item->>'requestedPartnerId' = p_partner::text)
      )
      and s.starts < p_at + make_interval(mins => greatest(coalesce(p_minutes, 60), 15) + 30)
      and coalesce(o.ends_at, s.starts + make_interval(mins => coalesce(o.duration_minutes, 60))) + interval '30 minutes' > p_at
  );
$$;

-- Which of these partners can take a visit at p_at for p_minutes (for the
-- booking pages). Reveals nothing but free / not free.
create or replace function public.partners_free_at(
  p_ids uuid[],
  p_at timestamp with time zone default now(),
  p_minutes integer default 60
)
returns setof uuid language sql stable security definer set search_path = public as $$
  select id from unnest(coalesce(p_ids, '{}'::uuid[])) as id
  where public.partner_free_for(id, p_at, p_minutes);
$$;

revoke all on function public.partner_free_for(uuid, timestamp with time zone, integer, uuid) from public, anon, authenticated;
grant execute on function public.partner_free_for(uuid, timestamp with time zone, integer, uuid) to service_role;
grant execute on function public.partners_free_at(uuid[], timestamp with time zone, integer) to anon, authenticated;

-- ------------------------------------------------------------------------------
-- 3. AUTO-ASSIGN THE CUSTOMER'S CHOSEN PROFESSIONAL ON PAYMENT
-- ------------------------------------------------------------------------------
create or replace function public.mark_order_paid(p_order uuid, p_cf_payment_id text, p_method text)
returns public.orders language plpgsql security definer set search_path = public as $$
declare
  o orders;
  p partners;
  v_pick uuid;
begin
  select * into o from orders where id = p_order for update;
  if not found then raise exception 'Order not found.'; end if;
  if o.payment_status = 'paid' then return o; end if;
  perform _act('system', 'Paid via Cashfree' || coalesce(' · ' || nullif(p_method, ''), ''));
  update orders set
    payment_status = 'paid', paid_at = now(), status = 'paid',
    cf_payment_id = p_cf_payment_id, payment_method = coalesce(p_method, '')
  where id = o.id returning * into o;
  if o.type = 'visit' then
    insert into order_otps (order_id, otp)
    values (o.id, lpad((floor(random() * 9000) + 1000)::int::text, 4, '0'))
    on conflict (order_id) do nothing;
  end if;
  if o.coupon_id is not null and o.discount > 0 then
    -- Serialise redemptions of the same coupon (two payments racing for its
    -- last use). The customer has paid, so the use is always recorded.
    perform 1 from coupons where id = o.coupon_id for update;
    insert into coupon_redemptions (coupon_id, user_id, booking_ref, order_amount, discount_amount)
    values (o.coupon_id, o.customer_id, o.code, o.subtotal, o.discount);
  end if;

  -- The professional the customer chose takes the visit straight away. Same
  -- rules as admin_assign_partner; anything off leaves it for the admin.
  if o.type = 'visit' and o.partner_id is null
     and coalesce(o.item->>'requestedPartnerId', '') ~ '^[0-9a-fA-F-]{36}$' then
    v_pick := (o.item->>'requestedPartnerId')::uuid;
    select * into p from partners where id = v_pick;
    if found and p.status = 'approved' and p.is_active
       and coalesce(p.is_tester, false) = coalesce(o.is_test, false)
       and (p.kind = o.visit_kind or (o.visit_kind = 'nurse' and p.kind = 'caregiver')) then
      perform _act('system', 'Assigned to ' || p.display_name || ' · chosen by the customer');
      update orders set partner_id = p.id, assigned_at = now(), status = 'assigned'
      where id = o.id returning * into o;
    else
      insert into order_events (order_id, status, actor, note)
      values (o.id, o.status, 'system',
              'The customer chose ' || coalesce(o.item->>'requestedPartnerName', 'a professional')
              || ', who can’t take it any more. Assign a partner.');
    end if;
  end if;
  return o;
end $$;

revoke all on function public.mark_order_paid(uuid, text, text) from public, anon, authenticated;
grant execute on function public.mark_order_paid(uuid, text, text) to service_role;

-- ------------------------------------------------------------------------------
-- 4. CATALOGUE
-- ------------------------------------------------------------------------------

-- Doctor Care sub-services. Only filled while still empty, so later edits in
-- the admin panel are kept on a re-run.
update public.services set sub_services = v.subs
from (values
  ('gynaecologist-home-visit', '[
    {"id":"obstetrician","name":"Obstetrician","detail":"Pregnancy Care, Prenatal/Postnatal & Delivery"},
    {"id":"general-gynaecologist","name":"General Gynaecologist","detail":"PCOS/PCOD, Periods, Infections & Routine Care"},
    {"id":"fertility-specialist","name":"Infertility / Fertility Specialist","detail":"IVF, IUI & Conception Support"}
  ]'::jsonb),
  ('pediatrics-home-visit', '[
    {"id":"general-pediatrician","name":"General Pediatrician","detail":"Fever, Cough, Growth & Routine Child Checkups"},
    {"id":"neonatologist","name":"Neonatologist","detail":"Newborn & Premature Baby Care"},
    {"id":"vaccination-nutrition","name":"Vaccination & Child Nutrition","detail":"Immunizations, Diet & Milestones"}
  ]'::jsonb),
  ('cardiologist-home-visit', '[
    {"id":"clinical-cardiologist","name":"Clinical / General Cardiologist","detail":"Chest Pain, High BP, Cholesterol & ECG Review"},
    {"id":"interventional-cardiologist","name":"Interventional Cardiologist","detail":"Angiography, Angioplasty & Stent Consultation"},
    {"id":"electrophysiologist","name":"Heart Rhythm / Electrophysiologist","detail":"Palpitations, Irregular Heartbeat & Pacemakers"}
  ]'::jsonb),
  ('general-physician-home-visit', '[
    {"id":"fever-common-illness","name":"Fever & Common Illness","detail":"Viral, Cold, Cough, Sore Throat & Stomach Issues"},
    {"id":"chronic-disease-care","name":"Chronic Disease Care","detail":"Diabetes, Blood Pressure, Thyroid & Cholesterol"},
    {"id":"senior-care-report-review","name":"Senior Care & Lab Report Review","detail":"Elderly Checkups, Vitals & Full-Body Report Analysis"}
  ]'::jsonb)
) as v(id, subs)
where services.id = v.id and services.sub_services = '[]'::jsonb;

-- Obstetrics now lives under Gynaecologist → Obstetrician: hide the separate
-- "Obstetrician & Gynaecologist" card (kept, so old bookings still resolve).
update public.services set is_active = false where id = 'obstetrician-gynaecologist-home-visit';

-- Physiotherapy: the three services below replace the old list (old rows are
-- hidden, not deleted, so past bookings and partner rates still resolve).
update public.services set is_active = false
where id in ('physiotherapy-assessment', 'general-physiotherapy', 'elder-mobility-therapy', 'stroke-rehabilitation');

insert into public.services
  (id, name, category_id, extra_category_ids, subcategory, description, includes, not_included, duration, professional, price, price_from, notes, badge, icon, image_url, sort_order)
values
  ('ortho-pain-relief-physio', 'Ortho & Pain Relief Physio', 'Physiotherapy', '{}', 'Physiotherapy',
   'Back/Neck Pain, Arthritis, Sciatica & Frozen Shoulder',
   'Pain & posture assessment; manual therapy; therapeutic exercises; home exercise plan.',
   'Medical diagnosis; imaging; electrotherapy machines unless brought by the therapist.',
   '45 min', 'Physiotherapist', '₹799', 799, '', 'Popular', 'physio',
   'https://pxjyfgoirspcpguzeqet.supabase.co/storage/v1/object/public/service-images/services/physio_visit.png', 29),
  ('post-surgery-sports-rehab', 'Post-Surgery & Sports Rehab', 'Physiotherapy', '{}', 'Physiotherapy',
   'Knee/Hip Replacement, Fractures & Ligament Injuries',
   'Post-op / injury assessment; range-of-motion & strength work; gait training; home exercise plan.',
   'Surgical care; wound dressing; braces & equipment.',
   '45–60 min', 'Physiotherapist', '₹899', 899, '', '', 'dumbbell',
   'https://pxjyfgoirspcpguzeqet.supabase.co/storage/v1/object/public/service-images/services/dumbbell.png', 30),
  ('neuro-senior-care-physio', 'Neuro & Senior Care Physio', 'Physiotherapy', '{}', 'Physiotherapy',
   'Stroke/Paralysis Recovery, Balance & Elderly Mobility',
   'Neuro & mobility assessment; balance and fall-prevention training; functional exercises; caregiver guidance.',
   'Acute stroke management; emergency care.',
   '45–60 min', 'Physiotherapist', '₹899', 899, '', '', 'brain',
   'https://pxjyfgoirspcpguzeqet.supabase.co/storage/v1/object/public/service-images/services/brain.png', 31)
on conflict (id) do nothing;

notify pgrst, 'reload schema';
