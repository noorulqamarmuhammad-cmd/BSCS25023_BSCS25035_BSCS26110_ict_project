-- =====================================================================
-- Linkora: ownership verification workflow, handover, search, admin
-- Everything sensitive happens inside SECURITY DEFINER functions.
-- Expected failures that must keep state (wrong answers, wrong codes)
-- are RETURNED as JSON; programming/permission errors are RAISED.
-- =====================================================================

-- ---------- answer normalisation (so "AB-12 34" equals "ab1234") ----------
create or replace function public.normalize_answer(p text) returns text
language sql immutable set search_path = public as $$
  select regexp_replace(lower(trim(coalesce(p, ''))),
         '[\s\-_.,;:/\\|()\[\]{}''"`~!@#$%^&*+=<>?]+', '', 'g')
$$;

-- ---------- finder: add a private question + answer ----------
-- kind 'exact'  : app compares automatically (answer stored only as a salted hash)
-- kind 'review' : the finder reads the claimant's answer next to their own
create or replace function public.add_private_detail(
  p_report_id uuid, p_question text, p_answer text, p_kind text)
returns uuid language plpgsql security definer set search_path = public, extensions as $$
declare v_id uuid := gen_random_uuid(); v_norm text; v_count int;
begin
  if auth.uid() is null then raise exception 'not_authenticated'; end if;
  if not public.is_active_user() then raise exception 'account_suspended'; end if;
  if not exists (select 1 from public.reports
                 where id = p_report_id and user_id = auth.uid() and type = 'found') then
    raise exception 'forbidden: private details can only be added to your own found reports';
  end if;
  if p_kind not in ('exact','review') then raise exception 'invalid_kind'; end if;
  if lower(p_question) ~ '(password|passcode|\mpin\M|\motp\M|cvv|card number|cnic number)' then
    raise exception 'unsafe_question: never ask for passwords, PINs, OTPs or card/CNIC numbers';
  end if;
  select count(*) into v_count from public.report_private_details where report_id = p_report_id;
  if v_count >= 8 then raise exception 'limit: at most 8 private questions per report'; end if;
  v_norm := public.normalize_answer(p_answer);
  if char_length(v_norm) < 1 then raise exception 'invalid_answer'; end if;

  if p_kind = 'exact' then
    insert into public.report_private_details (id, report_id, question, kind, answer_hash)
    values (v_id, p_report_id, left(trim(p_question), 200), 'exact',
            encode(digest(v_id::text || v_norm, 'sha256'), 'hex'));
  else
    insert into public.report_private_details (id, report_id, question, kind, answer_text)
    values (v_id, p_report_id, left(trim(p_question), 200), 'review', left(trim(p_answer), 500));
  end if;
  return v_id;
end $$;

-- ---------- claimant: see the QUESTIONS (never the answers) ----------
create or replace function public.get_claim_questions(p_match_id uuid)
returns table (detail_id uuid, question text, kind text)
language plpgsql stable security definer set search_path = public as $$
declare m public.matches; l public.reports; f public.reports;
begin
  select * into m from public.matches where id = p_match_id;
  if m.id is null then raise exception 'not_found'; end if;
  select * into l from public.reports where id = m.lost_report_id;
  select * into f from public.reports where id = m.found_report_id;
  if l.user_id is distinct from auth.uid() then raise exception 'forbidden'; end if;
  if m.status in ('rejected','returned') or f.status not in ('open','matched') then
    raise exception 'not_claimable';
  end if;
  return query
    select d.id, d.question, d.kind from public.report_private_details d
    where d.report_id = f.id order by d.created_at;
end $$;

-- ---------- claimant: submit a claim ----------
-- p_answers = [{"detail_id": "...", "answer": "..."}]
create or replace function public.submit_claim(p_match_id uuid, p_answers jsonb, p_note text default null)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare
  m public.matches; l public.reports; f public.reports;
  v_claim uuid; d record; v_answer text; v_result text;
  wrong int := 0; n_details int := 0; rejected_before int; attempts_used int;
  v_status text; v_risk boolean := false; v_reason text; others int;
begin
  if auth.uid() is null then raise exception 'not_authenticated'; end if;
  if not public.is_active_user() then raise exception 'account_suspended'; end if;
  select * into m from public.matches where id = p_match_id;
  if m.id is null then raise exception 'not_found'; end if;
  select * into l from public.reports where id = m.lost_report_id;
  select * into f from public.reports where id = m.found_report_id;
  if l.user_id is distinct from auth.uid() then raise exception 'forbidden'; end if;
  if m.status in ('rejected','returned') or f.status not in ('open','matched') then
    raise exception 'not_claimable';
  end if;
  if exists (select 1 from public.claims where match_id = m.id and claimant_id = auth.uid()
             and status in ('pending','needs_more_info','approved','flagged')) then
    raise exception 'claim_exists';
  end if;
  if (select count(*) from public.claims
      where claimant_id = auth.uid() and created_at > now() - interval '24 hours') >= 6 then
    raise exception 'rate_limit: too many claim attempts today';
  end if;
  select count(*) into rejected_before from public.claims
    where match_id = m.id and claimant_id = auth.uid() and status = 'rejected';
  if rejected_before >= 3 then
    return jsonb_build_object('status', 'blocked', 'reason', 'too_many_attempts', 'attempts_left', 0);
  end if;
  attempts_used := rejected_before + 1;

  -- high-value items need written supporting evidence
  if f.category in ('mobile_phones','electronic_devices','jewellery','watches')
     and char_length(trim(coalesce(p_note, ''))) < 15 then
    raise exception 'more_evidence_required: describe extra proof (serial, receipt, old photo) in at least 15 characters';
  end if;

  insert into public.claims (match_id, claimant_id, note)
  values (m.id, auth.uid(), nullif(trim(p_note), '')) returning id into v_claim;

  for d in select * from public.report_private_details where report_id = f.id order by created_at loop
    n_details := n_details + 1;
    v_answer := null;
    select x->>'answer' into v_answer
      from jsonb_array_elements(coalesce(p_answers, '[]'::jsonb)) x
      where x->>'detail_id' = d.id::text limit 1;
    if coalesce(trim(v_answer), '') = '' then v_result := 'incorrect';
    elsif d.kind = 'exact' then
      v_result := case when encode(digest(d.id::text || public.normalize_answer(v_answer), 'sha256'), 'hex') = d.answer_hash
                       then 'correct' else 'incorrect' end;
    else v_result := 'pending_review';
    end if;
    if d.kind = 'exact' and v_result = 'incorrect' then wrong := wrong + 1; end if;
    insert into public.claim_answers (claim_id, detail_id, question, kind, answer, auto_result)
    values (v_claim, d.id, d.question, d.kind, left(coalesce(v_answer, ''), 500), v_result);
  end loop;

  -- any wrong exact answer: reject (3rd failure on this match: flag for admin)
  if wrong > 0 then
    v_status := case when attempts_used >= 3 then 'flagged' else 'rejected' end;
    update public.claims
       set status = v_status, decided_at = now(),
           risk_flag = (v_status = 'flagged'),
           risk_reason = case when v_status = 'flagged' then 'Repeated incorrect answers' end
     where id = v_claim;
    perform public.log_audit('claim_failed', 'claim', v_claim::text,
              jsonb_build_object('attempt', attempts_used, 'status', v_status));
    perform public.notify(auth.uid(), 'claim', 'Verification failed',
      case when v_status = 'flagged'
           then 'Too many incorrect attempts. This claim is under review.'
           else 'Some answers did not match. You have ' || (3 - attempts_used) || ' attempt(s) left.' end,
      jsonb_build_object('match_id', m.id));
    if v_status = 'flagged' then
      perform public.notify(f.user_id, 'claim', 'A suspicious claim was blocked',
        'Someone repeatedly gave wrong answers for your found item. Our team will review it.',
        jsonb_build_object('match_id', m.id));
    end if;
    return jsonb_build_object('claim_id', v_claim, 'status', v_status,
                              'attempts_left', greatest(0, 3 - attempts_used));
  end if;

  -- passed the automatic checks: now the finder reviews
  if n_details = 0 then
    v_risk := true; v_reason := 'The finder set no private questions';
  end if;
  select count(*) into others from public.claims c
    join public.matches m2 on m2.id = c.match_id
   where m2.found_report_id = f.id and c.id <> v_claim and c.status in ('pending','needs_more_info');
  if others > 0 then
    v_risk := true;
    v_reason := coalesce(v_reason || '; ', '') || 'Multiple claimants for this item';
    update public.claims c2
       set risk_flag = true,
           risk_reason = coalesce(c2.risk_reason || '; ', '') || 'Multiple claimants for this item'
      from public.matches m3
     where c2.match_id = m3.id and m3.found_report_id = f.id
       and c2.id <> v_claim and c2.status in ('pending','needs_more_info')
       and c2.risk_flag = false;
  end if;
  update public.claims set status = 'pending', risk_flag = v_risk, risk_reason = v_reason where id = v_claim;
  update public.matches set status = 'verification_required' where id = m.id;
  perform public.notify(f.user_id, 'claim', 'New claim request',
    'Someone answered your private questions. Please review their answers.',
    jsonb_build_object('claim_id', v_claim, 'match_id', m.id));
  perform public.notify(auth.uid(), 'claim', 'Claim sent',
    'The finder will review your answers privately.', jsonb_build_object('match_id', m.id));
  perform public.log_audit('claim_submitted', 'claim', v_claim::text, jsonb_build_object('risk', v_risk));
  return jsonb_build_object('claim_id', v_claim, 'status', 'pending', 'risk_flag', v_risk);
end $$;

-- ---------- claimant: reply when the finder asked for more proof ----------
create or replace function public.claimant_add_info(p_claim_id uuid, p_note text)
returns void language plpgsql security definer set search_path = public as $$
declare c public.claims; f_user uuid;
begin
  select * into c from public.claims where id = p_claim_id;
  if c.id is null or c.claimant_id is distinct from auth.uid() then raise exception 'forbidden'; end if;
  if c.status <> 'needs_more_info' then raise exception 'invalid_state'; end if;
  if char_length(trim(coalesce(p_note, ''))) < 5 then raise exception 'invalid_note'; end if;
  update public.claims
     set note = left(trim(coalesce(c.note, '') || E'\n' || trim(p_note)), 1000), status = 'pending'
   where id = c.id;
  select f.user_id into f_user from public.matches m join public.reports f on f.id = m.found_report_id
   where m.id = c.match_id;
  perform public.notify(f_user, 'claim', 'More proof received', 'The claimant added more information.',
    jsonb_build_object('claim_id', c.id));
end $$;

-- ---------- finder: approve / reject / ask for more ----------
create or replace function public.finder_decide_claim(p_claim_id uuid, p_decision text, p_note text default null)
returns text language plpgsql security definer set search_path = public as $$
declare c public.claims; m public.matches; f public.reports;
begin
  if auth.uid() is null then raise exception 'not_authenticated'; end if;
  select * into c from public.claims where id = p_claim_id;
  if c.id is null then raise exception 'not_found'; end if;
  select * into m from public.matches where id = c.match_id;
  select * into f from public.reports where id = m.found_report_id;
  if f.user_id <> auth.uid() then raise exception 'forbidden'; end if;
  if c.status not in ('pending','needs_more_info') then
    raise exception 'invalid_state: claim is %', c.status;
  end if;

  if p_decision = 'approve' then
    update public.claims set status = 'approved', decided_at = now(), finder_note = left(p_note, 500)
     where id = c.id;
    update public.reports set status = 'claimed' where id = f.id;
    update public.claims x
       set status = 'cancelled', finder_note = 'Another claim was approved', decided_at = now()
      from public.matches m2
     where x.match_id = m2.id and m2.found_report_id = f.id and x.id <> c.id
       and x.status in ('pending','needs_more_info');
    perform public.notify(c.claimant_id, 'claim', 'Claim approved',
      'Open the claim to get your handover code, then meet in a safe public place.',
      jsonb_build_object('claim_id', c.id, 'match_id', m.id));
  elsif p_decision = 'reject' then
    update public.claims set status = 'rejected', decided_at = now(), finder_note = left(p_note, 500)
     where id = c.id;
    perform public.notify(c.claimant_id, 'claim', 'Claim rejected',
      'The finder could not verify ownership from your answers.', jsonb_build_object('match_id', m.id));
  elsif p_decision = 'request_info' then
    update public.claims set status = 'needs_more_info', finder_note = left(p_note, 500) where id = c.id;
    perform public.notify(c.claimant_id, 'claim', 'More proof requested',
      coalesce(left(p_note, 200), 'The finder asked for more information.'),
      jsonb_build_object('claim_id', c.id, 'match_id', m.id));
  else
    raise exception 'invalid_decision';
  end if;
  perform public.log_audit('claim_' || p_decision, 'claim', c.id::text, '{}');
  return p_decision;
end $$;

create or replace function public.cancel_claim(p_claim_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare c public.claims; m public.matches; f public.reports; was text;
begin
  select * into c from public.claims where id = p_claim_id;
  if c.id is null or c.claimant_id is distinct from auth.uid() then raise exception 'forbidden'; end if;
  if c.status not in ('pending','needs_more_info','approved') then raise exception 'invalid_state'; end if;
  was := c.status;
  select * into m from public.matches where id = c.match_id;
  select * into f from public.reports where id = m.found_report_id;
  update public.claims set status = 'cancelled', decided_at = now() where id = c.id;
  update public.handovers set status = 'expired' where claim_id = c.id and status <> 'completed';
  if was = 'approved' then
    update public.reports set status = 'matched' where id = f.id and status = 'claimed';
  end if;
  perform public.notify(f.user_id, 'claim', 'Claim cancelled', 'The claimant cancelled their request.',
    jsonb_build_object('match_id', m.id));
  perform public.log_audit('claim_cancelled', 'claim', c.id::text, '{}');
end $$;

create or replace function public.reject_match(p_match_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare m public.matches; l public.reports; f public.reports;
begin
  select * into m from public.matches where id = p_match_id;
  if m.id is null then raise exception 'not_found'; end if;
  select * into l from public.reports where id = m.lost_report_id;
  select * into f from public.reports where id = m.found_report_id;
  if auth.uid() is null or auth.uid() not in (l.user_id, f.user_id) then raise exception 'forbidden'; end if;
  if m.status = 'returned' then raise exception 'invalid_state'; end if;
  update public.matches set status = 'rejected' where id = m.id;
  update public.claims set status = 'cancelled', decided_at = now()
   where match_id = m.id and status in ('pending','needs_more_info');
  perform public.log_audit('match_rejected', 'match', m.id::text, '{}');
end $$;

-- ---------- handover: single-use, hashed, expiring code ----------
-- The CLAIMANT receives the code. The FINDER types it in when they meet.
create or replace function public.request_handover_code(p_claim_id uuid) returns text
language plpgsql security definer set search_path = public, extensions as $$
declare c public.claims; b bytea; v_code text; f_user uuid; h public.handovers;
begin
  select * into c from public.claims where id = p_claim_id;
  if c.id is null or c.claimant_id is distinct from auth.uid() then raise exception 'forbidden'; end if;
  if c.status <> 'approved' then raise exception 'invalid_state: claim is not approved'; end if;
  select * into h from public.handovers where claim_id = c.id;
  if h.claim_id is not null and h.status in ('finder_confirmed','completed') then
    raise exception 'invalid_state: code already used';
  end if;
  b := gen_random_bytes(4);
  v_code := lpad(((get_byte(b,0)::bigint << 24) + (get_byte(b,1)::bigint << 16)
                  + (get_byte(b,2)::bigint << 8) + get_byte(b,3)::bigint) % 1000000 || '', 6, '0');
  insert into public.handovers (claim_id, code_hash, code_expires_at, status, failed_attempts)
  values (c.id, encode(digest(c.id::text || ':' || v_code, 'sha256'), 'hex'),
          now() + interval '48 hours', 'code_issued', 0)
  on conflict (claim_id) do update
    set code_hash = excluded.code_hash, code_expires_at = excluded.code_expires_at,
        status = 'code_issued', failed_attempts = 0, finder_confirmed = false;
  select f.user_id into f_user from public.matches m join public.reports f on f.id = m.found_report_id
   where m.id = c.match_id;
  perform public.notify(f_user, 'handover', 'Handover code ready',
    'When you meet the owner in a safe public place, ask them for their 6-digit code.',
    jsonb_build_object('claim_id', c.id));
  perform public.log_audit('handover_code_issued', 'claim', c.id::text, '{}');
  return v_code;
end $$;

create or replace function public.finder_confirm_handover(p_claim_id uuid, p_code text) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare c public.claims; m public.matches; f public.reports; h public.handovers; v_hash text;
begin
  select * into c from public.claims where id = p_claim_id;
  if c.id is null then raise exception 'not_found'; end if;
  select * into m from public.matches where id = c.match_id;
  select * into f from public.reports where id = m.found_report_id;
  if f.user_id is distinct from auth.uid() then raise exception 'forbidden'; end if;
  select * into h from public.handovers where claim_id = c.id;
  if h.claim_id is null or h.status <> 'code_issued' then
    return jsonb_build_object('ok', false, 'reason', 'no_active_code');
  end if;
  if h.code_expires_at < now() then
    update public.handovers set status = 'expired' where claim_id = c.id;
    return jsonb_build_object('ok', false, 'reason', 'code_expired');
  end if;
  if h.failed_attempts >= 5 then
    return jsonb_build_object('ok', false, 'reason', 'too_many_attempts');
  end if;
  v_hash := encode(digest(c.id::text || ':' || trim(coalesce(p_code, '')), 'sha256'), 'hex');
  if v_hash <> h.code_hash then
    update public.handovers set failed_attempts = failed_attempts + 1 where claim_id = c.id;
    if h.failed_attempts + 1 >= 5 then
      update public.claims set status = 'flagged', risk_flag = true,
             risk_reason = 'Repeated wrong handover codes' where id = c.id;
      perform public.log_audit('handover_locked', 'claim', c.id::text, '{}');
    end if;
    return jsonb_build_object('ok', false, 'reason', 'invalid_code',
                              'attempts_left', greatest(0, 4 - h.failed_attempts));
  end if;
  update public.handovers set finder_confirmed = true, status = 'finder_confirmed' where claim_id = c.id;
  perform public.notify(c.claimant_id, 'handover', 'Code accepted',
    'Please confirm in the app once you have your item in your hands.',
    jsonb_build_object('claim_id', c.id));
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.claimant_confirm_handover(p_claim_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare c public.claims; m public.matches; f public.reports; h public.handovers;
begin
  select * into c from public.claims where id = p_claim_id;
  if c.id is null or c.claimant_id is distinct from auth.uid() then raise exception 'forbidden'; end if;
  select * into m from public.matches where id = c.match_id;
  select * into f from public.reports where id = m.found_report_id;
  select * into h from public.handovers where claim_id = c.id;
  if h.claim_id is null or h.status <> 'finder_confirmed' then
    return jsonb_build_object('ok', false, 'reason', 'finder_has_not_confirmed');
  end if;
  update public.handovers set claimant_confirmed = true, status = 'completed', completed_at = now()
   where claim_id = c.id;
  update public.claims set status = 'completed', decided_at = now() where id = c.id;
  update public.matches set status = 'returned' where id = m.id;
  update public.reports set status = 'returned' where id in (m.lost_report_id, m.found_report_id);
  update public.claims x set status = 'cancelled', decided_at = now()
    from public.matches m2
   where x.match_id = m2.id and (m2.found_report_id = f.id or m2.lost_report_id = m.lost_report_id)
     and x.id <> c.id and x.status in ('pending','needs_more_info','approved');
  perform public.notify(c.claimant_id, 'returned', 'Item returned', 'Alhamdulillah, your item is back with you.',
    jsonb_build_object('match_id', m.id));
  perform public.notify(f.user_id, 'returned', 'Handover complete',
    'Thank you for returning the item. You made someone''s day.', jsonb_build_object('match_id', m.id));
  perform public.log_audit('handover_completed', 'claim', c.id::text, '{}');
  return jsonb_build_object('ok', true);
end $$;

-- ---------- finder inbox: claims on my found items (with answers to review) ----------
create or replace function public.get_claims_for_finder() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(x order by (x->>'created_at') desc), '[]'::jsonb)
  from (
    select jsonb_build_object(
      'claim_id', c.id, 'match_id', m.id, 'status', c.status,
      'risk_flag', c.risk_flag, 'risk_reason', c.risk_reason,
      'note', c.note, 'created_at', c.created_at,
      'report_code', f.report_code, 'item_name', f.item_name,
      'claimant_name', split_part(p.full_name, ' ', 1),
      'handover_status', h.status,
      'answers', (
        select coalesce(jsonb_agg(jsonb_build_object(
                 'question', a.question, 'kind', a.kind,
                 'claimant_answer', a.answer, 'auto_result', a.auto_result,
                 'expected', case when a.kind = 'review' then d.answer_text end)), '[]'::jsonb)
        from public.claim_answers a
        left join public.report_private_details d on d.id = a.detail_id
        where a.claim_id = c.id)
    ) as x
    from public.claims c
    join public.matches m on m.id = c.match_id
    join public.reports f on f.id = m.found_report_id
    join public.profiles p on p.id = c.claimant_id
    left join public.handovers h on h.claim_id = c.id
    where f.user_id = auth.uid()
      and (c.status <> 'rejected' or c.decided_at > now() - interval '7 days')
  ) t
$$;

-- ---------- my matches (other person's report shown in public-safe form) ----------
create or replace function public.get_my_matches() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(x order by (x->>'created_at') desc), '[]'::jsonb)
  from (
    select jsonb_build_object(
      'match_id', m.id, 'score', m.score, 'reasons', m.reasons,
      'status', m.status, 'created_at', m.created_at,
      'my_role', case when l.user_id = auth.uid() then 'owner' else 'finder' end,
      'my_report', jsonb_build_object('id', mine.id, 'report_code', mine.report_code,
                                      'item_name', mine.item_name, 'category', mine.category),
      'other_report', (select to_jsonb(pr) from public.public_reports pr
                        where pr.id = case when l.user_id = auth.uid() then f.id else l.id end),
      'claim', (select jsonb_build_object('claim_id', c.id, 'status', c.status,
                                          'finder_note', c.finder_note, 'handover_status', h.status)
                  from public.claims c left join public.handovers h on h.claim_id = c.id
                 where c.match_id = m.id and (c.claimant_id = auth.uid() or f.user_id = auth.uid())
                 order by c.created_at desc limit 1)
    ) as x
    from public.matches m
    join public.reports l on l.id = m.lost_report_id
    join public.reports f on f.id = m.found_report_id
    join public.reports mine on mine.id = case when l.user_id = auth.uid() then l.id else f.id end
    where (l.user_id = auth.uid() or f.user_id = auth.uid()) and m.status <> 'rejected'
  ) t
$$;

-- ---------- public search (works without an account) ----------
create or replace function public.search_public_reports(
  p_query text default null, p_category text default null, p_city text default null,
  p_type text default 'found', p_lat double precision default null, p_lng double precision default null,
  p_radius_km double precision default null, p_from date default null,
  p_limit int default 30, p_offset int default 0)
returns setof public.public_reports
language sql stable security definer set search_path = public as $$
  select r.* from public.public_reports r,
    (select '%' || replace(replace(replace(coalesce(p_query, ''), '\', '\\'), '%', '\%'), '_', '\_') || '%' as pat) q
  where r.type = p_type
    and r.status in ('open','matched')
    and (p_category is null or r.category = p_category)
    and (p_city is null or lower(r.city) = lower(p_city))
    and (p_from is null or r.event_at >= p_from)
    and (coalesce(p_query, '') = '' or r.item_name ilike q.pat or r.description ilike q.pat
         or coalesce(r.brand, '') ilike q.pat)
    and (p_radius_km is null or p_lat is null or p_lng is null
         or public.haversine_km(p_lat, p_lng, r.latitude, r.longitude) <= p_radius_km)
  order by r.created_at desc
  limit least(greatest(p_limit, 1), 50) offset greatest(p_offset, 0)
$$;

-- ---------- abuse and fraud reports ----------
create or replace function public.report_abuse(
  p_report_id uuid, p_claim_id uuid, p_reason text, p_details text default null)
returns void language plpgsql security definer set search_path = public as $$
declare v_target uuid;
begin
  if auth.uid() is null then raise exception 'not_authenticated'; end if;
  if (select count(*) from public.fraud_reports
      where reporter_id = auth.uid() and created_at > now() - interval '24 hours') >= 10 then
    raise exception 'rate_limit';
  end if;
  if p_claim_id is not null then
    if not public.is_claim_party(p_claim_id) then raise exception 'forbidden'; end if;
    select case when c.claimant_id = auth.uid() then f.user_id else c.claimant_id end into v_target
      from public.claims c join public.matches m on m.id = c.match_id
      join public.reports f on f.id = m.found_report_id where c.id = p_claim_id;
  elsif p_report_id is not null then
    select user_id into v_target from public.reports where id = p_report_id;
  else
    raise exception 'invalid_request';
  end if;
  if v_target is null or v_target = auth.uid() then raise exception 'invalid_request'; end if;
  insert into public.fraud_reports (reporter_id, target_user_id, report_id, claim_id, reason, details)
  values (auth.uid(), v_target, p_report_id, p_claim_id, p_reason, left(p_details, 1000));
  perform public.log_audit('abuse_reported', 'user', v_target::text, jsonb_build_object('reason', p_reason));
end $$;

-- ---------- admin ----------
create or replace function public.admin_stats() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  return jsonb_build_object(
    'users',          (select count(*) from public.profiles),
    'lost_reports',   (select count(*) from public.reports where type = 'lost'),
    'found_reports',  (select count(*) from public.reports where type = 'found'),
    'open_reports',   (select count(*) from public.reports where status in ('open','matched')),
    'matches',        (select count(*) from public.matches),
    'strong_matches', (select count(*) from public.matches where status = 'strong'),
    'claims_pending', (select count(*) from public.claims where status in ('pending','needs_more_info')),
    'claims_flagged', (select count(*) from public.claims where status = 'flagged'),
    'returned',       (select count(*) from public.handovers where status = 'completed'),
    'fraud_open',     (select count(*) from public.fraud_reports where status = 'open'));
end $$;

create or replace function public.admin_set_account_status(p_user uuid, p_status text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  if p_status not in ('active','suspended') then raise exception 'invalid_status'; end if;
  if p_user = auth.uid() then raise exception 'forbidden: you cannot change your own account'; end if;
  if exists (select 1 from public.profiles where id = p_user and role = 'admin') then
    raise exception 'forbidden: admin accounts cannot be suspended here';
  end if;
  update public.profiles set account_status = p_status where id = p_user;
  perform public.log_audit('admin_account_' || p_status, 'user', p_user::text, '{}');
end $$;

create or replace function public.admin_remove_report(p_report_id uuid, p_reason text default null) returns void
language plpgsql security definer set search_path = public as $$
declare v_owner uuid;
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  update public.reports set status = 'removed' where id = p_report_id returning user_id into v_owner;
  if v_owner is null then raise exception 'not_found'; end if;
  update public.claims set status = 'cancelled'
   where match_id in (select id from public.matches where lost_report_id = p_report_id or found_report_id = p_report_id)
     and status in ('pending','needs_more_info','approved','flagged');
  perform public.notify(v_owner, 'moderation', 'A report was removed',
    coalesce(left(p_reason, 200), 'It broke the community rules.'), jsonb_build_object('report_id', p_report_id));
  perform public.log_audit('admin_report_removed', 'report', p_report_id::text, jsonb_build_object('reason', p_reason));
end $$;

create or replace function public.admin_resolve_claim(p_claim_id uuid, p_decision text) returns void
language plpgsql security definer set search_path = public as $$
declare c public.claims;
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  select * into c from public.claims where id = p_claim_id;
  if c.id is null or c.status <> 'flagged' then raise exception 'invalid_state'; end if;
  if p_decision = 'dismiss' then
    update public.claims set status = 'pending', risk_flag = false, risk_reason = null where id = c.id;
  elsif p_decision = 'reject' then
    update public.claims set status = 'rejected', decided_at = now() where id = c.id;
    perform public.notify(c.claimant_id, 'claim', 'Claim closed', 'This claim was closed after review.', '{}');
  else
    raise exception 'invalid_decision';
  end if;
  perform public.log_audit('admin_claim_' || p_decision, 'claim', c.id::text, '{}');
end $$;

create or replace function public.admin_review_fraud(p_id uuid, p_status text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  if p_status not in ('reviewed','dismissed') then raise exception 'invalid_status'; end if;
  update public.fraud_reports set status = p_status where id = p_id;
  perform public.log_audit('admin_fraud_' || p_status, 'fraud_report', p_id::text, '{}');
end $$;

-- ---------- realtime for in-app notifications ----------
do $$ begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    alter publication supabase_realtime add table public.notifications;
  end if;
exception when duplicate_object then null;
end $$;

-- ---------- grants: least privilege ----------
grant usage on schema public to anon, authenticated;
revoke all on all tables in schema public from anon;
grant select on public.public_reports to anon, authenticated;
grant select, insert, update, delete on all tables in schema public to authenticated;
grant usage, select on all sequences in schema public to authenticated;

revoke execute on all functions in schema public from public, anon;
grant  execute on all functions in schema public to authenticated;
grant  execute on function public.search_public_reports(
  text, text, text, text, double precision, double precision, double precision, date, int, int) to anon;

-- internal helpers: callable only by other (definer) functions and triggers
revoke execute on function public.notify(uuid, text, text, text, jsonb)       from authenticated;
revoke execute on function public.log_audit(text, text, text, jsonb)          from authenticated;
revoke execute on function public.score_pair(uuid, uuid)                      from authenticated;
revoke execute on function public.run_matching_for_report(uuid)               from authenticated;
