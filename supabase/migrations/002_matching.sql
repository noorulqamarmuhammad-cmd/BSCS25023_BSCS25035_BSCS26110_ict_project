-- =====================================================================
-- Linkora: matching engine (weighted, explainable, configurable)
-- Matching only SUGGESTS. It never proves ownership. See 003 for claims.
-- =====================================================================

-- ---------- small shared helpers ----------
create or replace function public.notify(
  p_user uuid, p_type text, p_title text, p_body text default '', p_data jsonb default '{}')
returns void language sql security definer set search_path = public as $$
  insert into public.notifications (user_id, type, title, body, data)
  values (p_user, p_type, p_title, p_body, coalesce(p_data, '{}'))
$$;

create or replace function public.log_audit(
  p_action text, p_target_type text, p_target_id text, p_meta jsonb default '{}')
returns void language sql security definer set search_path = public as $$
  insert into public.audit_log (actor_id, action, target_type, target_id, meta)
  values (auth.uid(), p_action, p_target_type, p_target_id, coalesce(p_meta, '{}'))
$$;

create or replace function public.cfg(p_key text, p_default double precision)
returns double precision language sql stable set search_path = public as $$
  select coalesce((select value from public.matching_config where key = p_key), p_default)
$$;

-- Keywords from free text: lowercase, "mobile/cellphone/smartphone" -> "phone",
-- drops short words and common filler. Works for English, Roman Urdu and Urdu script.
create or replace function public.text_keywords(p text) returns text[]
language sql immutable set search_path = public as $$
  select coalesce(array_agg(distinct w), '{}'::text[])
  from unnest(regexp_split_to_array(
         regexp_replace(lower(coalesce(p, '')), '\y(mobile|cellphone|smartphone)\y', 'phone', 'g'),
         '[^a-z0-9؀-ۿ]+')) as w
  where char_length(w) > 2
    and w <> all (array['the','and','with','near','has','have','small','was','for','from',
                        'this','that','are','its','but','not','you','some','very','also'])
$$;

-- ---------- score one (lost, found) pair ----------
-- Returns no row when a hard rule fails (different category, same owner,
-- found before lost, or too many days apart).
create or replace function public.score_pair(p_lost uuid, p_found uuid)
returns table (score numeric, reasons jsonb)
language plpgsql stable security definer set search_path = public, extensions as $$
declare
  l public.reports;
  f public.reports;
  w_name  double precision := public.cfg('w_name', 0.25);
  w_desc  double precision := public.cfg('w_desc', 0.20);
  w_attr  double precision := public.cfg('w_attr', 0.20);
  w_dist  double precision := public.cfg('w_dist', 0.20);
  w_date  double precision := public.cfg('w_date', 0.15);
  max_gap double precision := public.cfg('max_date_gap_days', 30);
  gap int;
  s_name double precision; s_desc double precision; s_attr double precision;
  s_dist double precision; s_date double precision;
  kl text[]; kf text[]; common text[];
  km double precision; radius double precision; same_city boolean;
  attr_parts double precision[] := '{}';
  v double precision; total double precision;
  msgs text[] := '{}';
begin
  select * into l from public.reports where id = p_lost  and type = 'lost';
  select * into f from public.reports where id = p_found and type = 'found';
  if l.id is null or f.id is null then return; end if;
  if l.category <> f.category or l.user_id = f.user_id then return; end if;

  gap := ((f.event_at at time zone 'Asia/Karachi')::date - (l.event_at at time zone 'Asia/Karachi')::date);
  if gap < 0 or gap > max_gap then return; end if;
  msgs := msgs || 'Same category'::text;

  -- 1. item name
  s_name := least(1, greatest(
              similarity(lower(l.item_name), lower(f.item_name)),
              word_similarity(lower(l.item_name), lower(f.item_name)) * 0.85));
  if s_name >= 0.5 then msgs := msgs || 'Similar item name'::text; end if;

  -- 2. description + distinguishing marks (overlap of keywords)
  kl := public.text_keywords(l.description || ' ' || coalesce(l.distinguishing, ''));
  kf := public.text_keywords(f.description || ' ' || coalesce(f.distinguishing, ''));
  if cardinality(kl) = 0 or cardinality(kf) = 0 then
    s_desc := 0.3;                       -- no information: neutral, not zero
  else
    common := array(select unnest(kl) intersect select unnest(kf));
    s_desc := least(1, cardinality(common)::double precision / least(cardinality(kl), cardinality(kf)));
    if cardinality(common) > 0 then
      msgs := msgs || ('Shared description words: ' || array_to_string(common[1:5], ', '));
    end if;
  end if;

  -- 3. colour and brand (only compared when both sides gave a value)
  if nullif(trim(l.colour), '') is not null and nullif(trim(f.colour), '') is not null then
    v := case when lower(trim(l.colour)) = lower(trim(f.colour)) then 1.0
              when similarity(lower(l.colour), lower(f.colour)) >= 0.6 then 0.8 else 0.0 end;
    attr_parts := attr_parts || v;
    if v >= 0.8 then msgs := msgs || 'Matching colour'::text; end if;
  end if;
  if nullif(trim(l.brand), '') is not null and nullif(trim(f.brand), '') is not null then
    v := case when lower(trim(l.brand)) = lower(trim(f.brand)) then 1.0
              when similarity(lower(l.brand), lower(f.brand)) >= 0.6 then 0.8 else 0.0 end;
    attr_parts := attr_parts || v;
    if v >= 0.8 then msgs := msgs || 'Matching brand'::text; end if;
  end if;
  s_attr := case when cardinality(attr_parts) = 0 then 0.5
                 else (select avg(x) from unnest(attr_parts) as x) end;

  -- 4. distance (smaller radius inside one city, larger radius across cities)
  km := public.haversine_km(l.latitude, l.longitude, f.latitude, f.longitude);
  same_city := lower(trim(l.city)) = lower(trim(f.city));
  radius := case when same_city then public.cfg('radius_same_city_km', 10)
                 else public.cfg('radius_cross_city_km', 700) end;
  if km is null then
    s_dist := case when same_city then 0.6 else 0.2 end;   -- no coordinates: city only
  else
    s_dist := greatest(0, 1 - km / radius);
  end if;
  if km is not null then
    msgs := msgs || case when km < 1 then 'Very close: under 1 km apart'
                         else 'About ' || round(km::numeric, 1) || ' km apart' end;
  elsif same_city then msgs := msgs || 'Same city'::text;
  end if;
  if not same_city then msgs := msgs || 'Different cities (possible travel)'::text; end if;

  -- 5. date gap
  s_date := greatest(0, 1 - gap / max_gap);
  msgs := msgs || case when gap = 0 then 'Found the same day it was lost'
                       else 'Found ' || gap || ' day(s) after it was lost' end;

  total := (w_name * s_name + w_desc * s_desc + w_attr * s_attr + w_dist * s_dist + w_date * s_date)
           / nullif(w_name + w_desc + w_attr + w_dist + w_date, 0);

  return query select
    round(least(1, greatest(0, total))::numeric, 3),
    jsonb_build_object(
      'messages', to_jsonb(msgs),
      'components', jsonb_build_object(
        'name', round(s_name::numeric, 2), 'description', round(s_desc::numeric, 2),
        'attributes', round(s_attr::numeric, 2), 'distance', round(s_dist::numeric, 2),
        'date', round(s_date::numeric, 2)),
      'distance_km', case when km is null then null else round(km::numeric, 1) end,
      'date_gap_days', gap);
end $$;

-- ---------- find matches for one report, store them, notify both people ----------
create or replace function public.run_matching_for_report(p_report_id uuid)
returns integer language plpgsql security definer set search_path = public, extensions as $$
declare
  r public.reports; o record; s record;
  v_lost uuid; v_found uuid; v_id uuid; v_new boolean; v_status text; n int := 0;
  thr_pos    double precision := public.cfg('threshold_possible', 0.5);
  thr_strong double precision := public.cfg('threshold_strong', 0.75);
  v_lost_owner uuid; v_found_owner uuid;
begin
  select * into r from public.reports where id = p_report_id and status in ('open','matched');
  if r.id is null then return 0; end if;

  for o in
    select id, user_id from public.reports
    where type = case when r.type = 'lost' then 'found' else 'lost' end
      and category = r.category
      and status in ('open','matched')
      and user_id <> r.user_id
  loop
    if r.type = 'lost' then v_lost := r.id; v_found := o.id;
    else v_lost := o.id; v_found := r.id; end if;

    select * into s from public.score_pair(v_lost, v_found);
    if s.score is null or s.score < thr_pos then continue; end if;
    v_status := case when s.score >= thr_strong then 'strong' else 'possible' end;

    insert into public.matches (lost_report_id, found_report_id, score, reasons, status)
    values (v_lost, v_found, s.score, s.reasons, v_status)
    on conflict (lost_report_id, found_report_id) do update
      set score = excluded.score,
          reasons = excluded.reasons,
          status = case when public.matches.status in ('possible','strong')
                        then excluded.status else public.matches.status end
    returning id, (xmax = 0) into v_id, v_new;

    if v_new then
      n := n + 1;
      update public.reports set status = 'matched' where id in (v_lost, v_found) and status = 'open';
      select user_id into v_lost_owner  from public.reports where id = v_lost;
      select user_id into v_found_owner from public.reports where id = v_found;
      perform public.notify(v_lost_owner, 'match',
        case when v_status = 'strong' then 'Strong match found' else 'Possible match found' end,
        'A found item may match your lost report. Open it to start verification.',
        jsonb_build_object('match_id', v_id));
      perform public.notify(v_found_owner, 'match', 'A lost report may match your found item',
        'Someone may be the owner. You will be asked to review their answers privately.',
        jsonb_build_object('match_id', v_id));
    end if;
  end loop;
  return n;
end $$;

create or replace function public.reports_after_insert() returns trigger
language plpgsql security definer set search_path = public, extensions as $$
begin
  perform public.run_matching_for_report(new.id);
  return new;
end $$;
create trigger reports_after_insert_trg after insert on public.reports
  for each row execute function public.reports_after_insert();

-- Let an owner re-run matching (for example after editing the description)
create or replace function public.rematch_my_report(p_report_id uuid) returns integer
language plpgsql security definer set search_path = public as $$
begin
  if not public.owns_report(p_report_id) then raise exception 'forbidden'; end if;
  return public.run_matching_for_report(p_report_id);
end $$;
