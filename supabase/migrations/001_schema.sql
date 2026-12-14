-- =====================================================================
-- Linkora: core schema, constraints, indexes, RLS policies
-- Run order: 001 -> 002 -> 003 -> 004 (supabase db reset does this for you)
-- =====================================================================
create extension if not exists pg_trgm  with schema extensions;
create extension if not exists pgcrypto with schema extensions;

-- ---------- helper: distance between two points in km (Haversine) ----------
create or replace function public.haversine_km(
  lat1 double precision, lng1 double precision,
  lat2 double precision, lng2 double precision)
returns double precision language sql immutable parallel safe as $$
  select case
    when lat1 is null or lng1 is null or lat2 is null or lng2 is null then null
    else 2 * 6371 * asin(least(1, sqrt(
      power(sin(radians(lat2 - lat1) / 2), 2) +
      cos(radians(lat1)) * cos(radians(lat2)) * power(sin(radians(lng2 - lng1) / 2), 2))))
  end
$$;

-- ---------- profiles ----------
create table public.profiles (
  id             uuid primary key references auth.users(id) on delete cascade,
  full_name      text not null default '',
  phone          text check (phone is null or phone ~ '^(\+92|0)3[0-9]{9}$'),
  city           text,
  province       text,
  avatar_path    text,
  role           text not null default 'user'   check (role in ('user','admin')),
  account_status text not null default 'active' check (account_status in ('active','suspended')),
  created_at     timestamptz not null default now()
);

create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_phone text := new.raw_user_meta_data->>'phone';
begin
  insert into public.profiles (id, full_name, phone, city, province)
  values (new.id,
          left(coalesce(new.raw_user_meta_data->>'full_name', ''), 80),
          case when v_phone ~ '^(\+92|0)3[0-9]{9}$' then v_phone else null end,
          new.raw_user_meta_data->>'city',
          new.raw_user_meta_data->>'province')
  on conflict (id) do nothing;
  return new;
end $$;

create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles
                 where id = auth.uid() and role = 'admin' and account_status = 'active')
$$;

create or replace function public.is_active_user() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles
                 where id = auth.uid() and account_status = 'active')
$$;

-- users may not promote themselves or un-suspend themselves
create or replace function public.profiles_guard() returns trigger
language plpgsql as $$
begin
  if current_user in ('authenticated','anon') and not public.is_admin() then
    if new.role is distinct from old.role or new.account_status is distinct from old.account_status then
      raise exception 'forbidden: role and account status cannot be changed';
    end if;
  end if;
  return new;
end $$;
create trigger profiles_guard_trg before update on public.profiles
  for each row execute function public.profiles_guard();

-- ---------- reports (lost and found share one table) ----------
create sequence public.report_code_seq start 100000;

create table public.reports (
  id             uuid primary key default gen_random_uuid(),
  report_code    text not null unique default ('LK-' || nextval('public.report_code_seq')),
  user_id        uuid not null references public.profiles(id) on delete cascade,
  type           text not null check (type in ('lost','found')),
  item_name      text not null check (char_length(item_name) between 2 and 120),
  category       text not null check (category in (
                   'mobile_phones','wallets','bags','keys','jewellery','watches','books',
                   'university_cards','identity_documents','electronic_devices','clothing','other')),
  brand          text check (char_length(brand) <= 60),
  colour         text check (char_length(colour) <= 40),
  description    text not null default '' check (char_length(description) <= 2000),
  distinguishing text check (char_length(distinguishing) <= 1000),
  image_path     text,
  province       text,
  city           text not null,
  area           text,
  latitude       double precision check (latitude  between 23 and 38),
  longitude      double precision check (longitude between 60 and 78),
  event_at       timestamptz not null,
  status         text not null default 'open'
                   check (status in ('open','matched','claimed','returned','closed','removed')),
  created_at     timestamptz not null default now(),
  check ((latitude is null) = (longitude is null))
);
create index reports_search_idx on public.reports (type, status, category, city);
create index reports_user_idx   on public.reports (user_id);
create index reports_event_idx  on public.reports (event_at);
create index reports_name_trgm  on public.reports using gin (item_name extensions.gin_trgm_ops);

create or replace function public.reports_before_insert() returns trigger
language plpgsql security definer set search_path = public, extensions as $$
begin
  if new.event_at > now() + interval '1 day' then
    raise exception 'invalid_date: the date cannot be in the future';
  end if;
  if auth.uid() is not null then
    if (select count(*) from public.reports
        where user_id = new.user_id and created_at > now() - interval '1 hour') >= 10 then
      raise exception 'rate_limit: too many reports in the last hour, please try again later';
    end if;
    if exists (select 1 from public.reports r
               where r.user_id = new.user_id and r.type = new.type and r.category = new.category
                 and r.city = new.city and r.status in ('open','matched')
                 and r.created_at > now() - interval '24 hours'
                 and similarity(lower(r.item_name), lower(new.item_name)) >= 0.8) then
      raise exception 'duplicate_report: you already reported a very similar item recently';
    end if;
  end if;
  return new;
end $$;
create trigger reports_before_insert_trg before insert on public.reports
  for each row execute function public.reports_before_insert();

-- owners may edit details and close their own report; nothing else changes status
create or replace function public.reports_before_update() returns trigger
language plpgsql as $$
begin
  if current_user in ('authenticated','anon') and not public.is_admin() then
    if new.user_id <> old.user_id or new.type <> old.type then
      raise exception 'forbidden: owner and type cannot change';
    end if;
    if new.status is distinct from old.status and new.status <> 'closed' then
      raise exception 'forbidden: status can only be changed by the system';
    end if;
  end if;
  return new;
end $$;
create trigger reports_before_update_trg before update on public.reports
  for each row execute function public.reports_before_update();

-- Public-safe view: coordinates rounded to ~1 km, no private fields.
-- Identity documents are fully masked (name, image, location).
create view public.public_reports as
select r.id, r.report_code, r.type,
       case when r.category = 'identity_documents' then 'Identity document' else r.item_name end as item_name,
       r.category, r.brand, r.colour,
       case when r.category = 'identity_documents'
            then 'Identity document. Details are hidden for privacy. Contact via a claim only.'
            else r.description end as description,
       case when r.category = 'identity_documents' then null else r.image_path end as image_path,
       r.province, r.city,
       case when r.category = 'identity_documents' then null else r.area end as area,
       case when r.category = 'identity_documents' or r.latitude  is null then null
            else round(r.latitude::numeric, 2)::double precision end as latitude,
       case when r.category = 'identity_documents' or r.longitude is null then null
            else round(r.longitude::numeric, 2)::double precision end as longitude,
       r.event_at, r.status, r.created_at
from public.reports r
where r.status in ('open','matched','claimed');

-- ---------- private verification details (finder only) ----------
create table public.report_private_details (
  id          uuid primary key default gen_random_uuid(),
  report_id   uuid not null references public.reports(id) on delete cascade,
  question    text not null check (char_length(question) between 3 and 200),
  kind        text not null check (kind in ('exact','review')),
  answer_hash text,   -- exact: salted SHA-256 of the normalised answer
  answer_text text,   -- review: finder reads the claimant's answer and compares
  created_at  timestamptz not null default now(),
  constraint answer_matches_kind check (
    (kind = 'exact'  and answer_hash is not null and answer_text is null) or
    (kind = 'review' and answer_text is not null and answer_hash is null))
);
create index private_details_report_idx on public.report_private_details (report_id);

-- ---------- matching ----------
create table public.matching_config (
  key         text primary key,
  value       double precision not null,
  description text
);
insert into public.matching_config (key, value, description) values
  ('w_name',               0.25, 'Weight: item name similarity'),
  ('w_desc',               0.20, 'Weight: description keyword overlap'),
  ('w_attr',               0.20, 'Weight: colour and brand'),
  ('w_dist',               0.20, 'Weight: distance between locations'),
  ('w_date',               0.15, 'Weight: days between lost and found'),
  ('threshold_possible',   0.50, 'Minimum score for a Possible Match'),
  ('threshold_strong',     0.75, 'Minimum score for a Strong Match'),
  ('radius_same_city_km',  10,   'Distance (km) at which the same-city distance score reaches 0'),
  ('radius_cross_city_km', 700,  'Distance (km) at which the cross-city distance score reaches 0'),
  ('max_date_gap_days',    30,   'A found item must be reported within this many days of the loss');

create table public.matches (
  id              uuid primary key default gen_random_uuid(),
  lost_report_id  uuid not null references public.reports(id) on delete cascade,
  found_report_id uuid not null references public.reports(id) on delete cascade,
  score           numeric(4,3) not null,
  reasons         jsonb not null default '{}',
  status          text not null default 'possible'
                    check (status in ('possible','strong','verification_required','rejected','returned')),
  created_at      timestamptz not null default now(),
  unique (lost_report_id, found_report_id)
);
create index matches_lost_idx  on public.matches (lost_report_id);
create index matches_found_idx on public.matches (found_report_id);

-- ---------- claims, answers, handover ----------
create table public.claims (
  id          uuid primary key default gen_random_uuid(),
  match_id    uuid not null references public.matches(id) on delete cascade,
  claimant_id uuid not null references public.profiles(id) on delete cascade,
  status      text not null default 'pending'
                check (status in ('pending','needs_more_info','approved','rejected','cancelled','flagged','completed')),
  note        text check (char_length(note) <= 1000),
  finder_note text check (char_length(finder_note) <= 500),
  risk_flag   boolean not null default false,
  risk_reason text,
  created_at  timestamptz not null default now(),
  decided_at  timestamptz
);
create index claims_match_idx    on public.claims (match_id);
create index claims_claimant_idx on public.claims (claimant_id);
create unique index one_open_claim_per_claimant
  on public.claims (match_id, claimant_id)
  where status in ('pending','needs_more_info','approved','flagged');

create table public.claim_answers (
  id          uuid primary key default gen_random_uuid(),
  claim_id    uuid not null references public.claims(id) on delete cascade,
  detail_id   uuid references public.report_private_details(id) on delete set null,
  question    text not null,
  kind        text not null,
  answer      text,
  auto_result text not null check (auto_result in ('correct','incorrect','pending_review'))
);
create index claim_answers_claim_idx on public.claim_answers (claim_id);

create table public.handovers (
  claim_id           uuid primary key references public.claims(id) on delete cascade,
  code_hash          text not null,
  code_expires_at    timestamptz not null,
  status             text not null default 'code_issued'
                       check (status in ('code_issued','finder_confirmed','completed','expired')),
  finder_confirmed   boolean not null default false,
  claimant_confirmed boolean not null default false,
  failed_attempts    int not null default 0,
  completed_at       timestamptz,
  created_at         timestamptz not null default now()
);

-- ---------- notifications, audit, abuse reports ----------
create table public.notifications (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null references public.profiles(id) on delete cascade,
  type       text not null,
  title      text not null,
  body       text not null default '',
  data       jsonb not null default '{}',
  read       boolean not null default false,
  created_at timestamptz not null default now()
);
create index notifications_user_idx on public.notifications (user_id, created_at desc);

create table public.audit_log (
  id          bigserial primary key,
  actor_id    uuid,
  action      text not null,
  target_type text,
  target_id   text,
  meta        jsonb not null default '{}',
  created_at  timestamptz not null default now()
);
create index audit_log_created_idx on public.audit_log (created_at desc);

create table public.fraud_reports (
  id             uuid primary key default gen_random_uuid(),
  reporter_id    uuid not null references public.profiles(id) on delete cascade,
  target_user_id uuid references public.profiles(id) on delete set null,
  report_id      uuid references public.reports(id) on delete set null,
  claim_id       uuid references public.claims(id) on delete set null,
  reason         text not null check (reason in ('suspicious','harassment','payment_demand','fake_claim','spam','other')),
  details        text check (char_length(details) <= 1000),
  status         text not null default 'open' check (status in ('open','reviewed','dismissed')),
  created_at     timestamptz not null default now()
);

-- =====================================================================
-- Row Level Security. Default = deny. Writes to sensitive tables go
-- through SECURITY DEFINER functions (003_workflow.sql), never directly.
-- =====================================================================
alter table public.profiles               enable row level security;
alter table public.reports                enable row level security;
alter table public.report_private_details enable row level security;
alter table public.matching_config        enable row level security;
alter table public.matches                enable row level security;
alter table public.claims                 enable row level security;
alter table public.claim_answers          enable row level security;
alter table public.handovers              enable row level security;
alter table public.notifications          enable row level security;
alter table public.audit_log              enable row level security;
alter table public.fraud_reports          enable row level security;

create or replace function public.owns_report(p_report uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.reports where id = p_report and user_id = auth.uid())
$$;

create or replace function public.is_claim_party(p_claim uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.claims c
    join public.matches m on m.id = c.match_id
    join public.reports f on f.id = m.found_report_id
    where c.id = p_claim and (c.claimant_id = auth.uid() or f.user_id = auth.uid()))
$$;

-- profiles: your own row (admins see all). Nobody else sees phone/email.
create policy profiles_select on public.profiles for select to authenticated
  using (id = auth.uid() or public.is_admin());
create policy profiles_update on public.profiles for update to authenticated
  using (id = auth.uid()) with check (id = auth.uid());

-- reports: private base table; the public sees public_reports only
create policy reports_select on public.reports for select to authenticated
  using (user_id = auth.uid() or public.is_admin());
create policy reports_insert on public.reports for insert to authenticated
  with check (user_id = auth.uid() and public.is_active_user());
create policy reports_update on public.reports for update to authenticated
  using ((user_id = auth.uid() and public.is_active_user()) or public.is_admin())
  with check ((user_id = auth.uid() and public.is_active_user()) or public.is_admin());

-- private details: finder only. Not admins. Inserts via add_private_detail().
create policy private_details_select on public.report_private_details for select to authenticated
  using (public.owns_report(report_id));
create policy private_details_delete on public.report_private_details for delete to authenticated
  using (public.owns_report(report_id));

create policy matching_config_select on public.matching_config for select to authenticated using (true);
create policy matching_config_update on public.matching_config for update to authenticated
  using (public.is_admin()) with check (public.is_admin());

create policy matches_select on public.matches for select to authenticated
  using (public.owns_report(lost_report_id) or public.owns_report(found_report_id) or public.is_admin());

create policy claims_select on public.claims for select to authenticated
  using (public.is_claim_party(id) or public.is_admin());

-- claim answers: only the claimant who wrote them (finder reads via RPC, admins never)
create policy claim_answers_select on public.claim_answers for select to authenticated
  using (exists (select 1 from public.claims c where c.id = claim_id and c.claimant_id = auth.uid()));

create policy handovers_select on public.handovers for select to authenticated
  using (public.is_claim_party(claim_id));

create policy notifications_select on public.notifications for select to authenticated using (user_id = auth.uid());
create policy notifications_update on public.notifications for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy notifications_delete on public.notifications for delete to authenticated using (user_id = auth.uid());

create policy audit_select on public.audit_log for select to authenticated using (public.is_admin());

create policy fraud_select on public.fraud_reports for select to authenticated
  using (reporter_id = auth.uid() or public.is_admin());
