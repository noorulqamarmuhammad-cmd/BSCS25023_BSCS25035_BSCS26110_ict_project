-- =====================================================================
-- Linkora end-to-end database test (plain PL/pgSQL ASSERTs, no extensions needed)
-- Simulates real users by switching to the `authenticated` / `anon` roles and
-- setting auth.uid(), so Row Level Security is genuinely exercised.
-- Everything runs inside one transaction and is rolled back at the end.
-- =====================================================================
begin;
create schema testkit;
grant usage on schema testkit to anon, authenticated;

create function testkit.su() returns void language plpgsql as $$
begin reset role; perform set_config('request.jwt.claim.sub', '', true); end $$;

create function testkit.as_user(p_uid uuid) returns void language plpgsql as $$
begin
  reset role;
  perform set_config('request.jwt.claim.sub', p_uid::text, true);
  set local role authenticated;
end $$;

create function testkit.as_anon() returns void language plpgsql as $$
begin
  reset role;
  perform set_config('request.jwt.claim.sub', '', true);
  set local role anon;
end $$;

-- run p_sql and require it to FAIL with a message containing p_needle
create function testkit.expect_fail(p_sql text, p_needle text) returns void language plpgsql as $$
begin
  execute p_sql;
  raise exception 'EXPECTED_FAILURE_DID_NOT_HAPPEN: %', p_sql;
exception when others then
  if sqlerrm like 'EXPECTED_FAILURE_DID_NOT_HAPPEN%' then raise; end if;
  if position(p_needle in sqlerrm) = 0 then
    raise exception 'wrong error for [%]: got [%], wanted something containing [%]', p_sql, sqlerrm, p_needle;
  end if;
end $$;

do $test$
declare
  o1  uuid := 'e0000000-0000-0000-0000-000000000001';   -- owner of the lost phone
  f1  uuid := 'e0000000-0000-0000-0000-000000000002';   -- finder
  i1  uuid := 'e0000000-0000-0000-0000-000000000003';   -- intruder (wrong answers)
  i2  uuid := 'e0000000-0000-0000-0000-000000000004';   -- second claimant (leaked IMEI only)
  ad  uuid := 'e0000000-0000-0000-0000-000000000005';   -- admin
  r1  uuid := 'e0000000-0000-0000-0000-000000000006';   -- rate-limit tester
  lost_id  uuid := 'f0000000-0000-0000-0000-000000000001';
  found_id uuid := 'f0000000-0000-0000-0000-000000000002';
  lost_i1  uuid := 'f0000000-0000-0000-0000-000000000003';
  lost_i2  uuid := 'f0000000-0000-0000-0000-000000000004';
  doc_id   uuid := 'f0000000-0000-0000-0000-000000000005';
  mid uuid; mid_i1 uuid; mid_i2 uuid; sc numeric; res jsonb; n int; txt text;
  d_wall uuid; d_imei uuid; claim_o uuid; claim_i1 uuid; claim_i2 uuid; code text; flagged uuid;
  cats text[] := array['mobile_phones','wallets','bags','keys','jewellery','watches','books',
                       'university_cards','electronic_devices','clothing','other'];
  s_near numeric; s_far numeric; w_lost uuid; w_found uuid; w_mid uuid; w_claim uuid;
  a jsonb; pub_lat double precision; arr jsonb;
begin
  ---------------------------------------------------------------- setup
  perform testkit.su();
  insert into auth.users (id, email, raw_user_meta_data) values
    (o1, 'o1@t.test', '{"full_name":"Owner One","city":"Lahore"}'),
    (f1, 'f1@t.test', '{"full_name":"Finder One","city":"Lahore"}'),
    (i1, 'i1@t.test', '{"full_name":"Intruder One","city":"Lahore"}'),
    (i2, 'i2@t.test', '{"full_name":"Intruder Two","city":"Lahore"}'),
    (ad, 'ad@t.test', '{"full_name":"Test Admin"}'),
    (r1, 'r1@t.test', '{"full_name":"Rate Tester"}');
  update public.profiles set role = 'admin' where id = ad;
  assert (select count(*) from public.profiles where id in (o1,f1,i1,i2,ad,r1)) = 6, 'profiles are created by trigger';
  raise notice 'PASS 0  users and profiles created';

  ---------------------------------------------------------------- scenario steps 1-3
  perform testkit.as_user(o1);
  insert into public.reports (id, user_id, type, item_name, category, brand, colour, description, distinguishing,
                              province, city, area, latitude, longitude, event_at)
  values (lost_id, o1, 'lost', 'Black Samsung phone', 'mobile_phones', 'Samsung', 'Black',
          'Lost near Liberty Market on Monday evening', 'small scratch on the back',
          'Punjab', 'Lahore', 'Liberty Market', 31.5103, 74.3436, now() - interval '1 day');
  raise notice 'PASS 1  owner reported a lost phone';

  perform testkit.expect_fail($q$
    insert into public.reports (user_id, type, item_name, category, city, event_at)
    values ('e0000000-0000-0000-0000-000000000001', 'lost', 'Black Samsung phone', 'mobile_phones', 'Lahore', now())$q$,
    'duplicate_report');
  raise notice 'PASS 12 duplicate report is blocked';

  perform testkit.as_user(f1);
  insert into public.reports (id, user_id, type, item_name, category, brand, colour, description,
                              province, city, area, latitude, longitude, event_at)
  values (found_id, f1, 'found', 'Samsung mobile phone', 'mobile_phones', 'Samsung', 'Black',
          'Black phone with a damaged back cover', 'Punjab', 'Lahore', 'Near Liberty Market', 31.5112, 74.3445, now());

  perform testkit.su();
  select id, score into mid, sc from public.matches where lost_report_id = lost_id and found_report_id = found_id;
  assert mid is not null, 'matching service created a match';
  assert sc >= 0.5, 'match score at or above the possible threshold';
  raise notice 'PASS 2  possible match created, score = %', sc;

  perform testkit.as_user(f1);
  d_wall := public.add_private_detail(found_id, 'What is the phone wallpaper?', 'Blue mountains with snow', 'review');
  d_imei := public.add_private_detail(found_id, 'Last 4 digits of the IMEI', '4821', 'exact');
  perform testkit.expect_fail($q$select public.add_private_detail('f0000000-0000-0000-0000-000000000002','What is your PIN?','1234','exact')$q$, 'unsafe_question');
  perform testkit.expect_fail($q$select public.add_private_detail('f0000000-0000-0000-0000-000000000001','Any question here','x','review')$q$, 'forbidden');
  raise notice 'PASS 2b finder stored private questions; unsafe questions rejected';

  perform testkit.as_user(o1);
  select count(*) into n from public.get_claim_questions(mid);
  assert n = 2, 'claimant sees both questions';
  perform testkit.as_user(i1);
  perform testkit.expect_fail(format('select * from public.get_claim_questions(%L)', mid), 'forbidden');
  raise notice 'PASS 3  only the matched owner can see the questions';

  ---------------------------------------------------------------- scenario steps 4-5 (wrong, then right)
  perform testkit.as_user(o1);
  perform testkit.expect_fail(format('select public.submit_claim(%L, ''[]''::jsonb, NULL)', mid), 'more_evidence_required');
  res := public.submit_claim(mid,
          jsonb_build_array(jsonb_build_object('detail_id', d_wall, 'answer', 'Blue mountains'),
                            jsonb_build_object('detail_id', d_imei, 'answer', '0000')),
          'Galaxy A54, I still have the box and the receipt at home');
  assert res->>'status' = 'rejected', 'wrong exact answer is rejected';
  assert (res->>'attempts_left')::int = 2, 'attempts are counted';
  raise notice 'PASS 6  incorrect private answer rejected (attempts left: %)', res->>'attempts_left';

  res := public.submit_claim(mid,
          jsonb_build_array(jsonb_build_object('detail_id', d_wall, 'answer', 'Blue mountains with snow'),
                            jsonb_build_object('detail_id', d_imei, 'answer', '48-21')),
          'Galaxy A54, I still have the box and the receipt at home');
  assert res->>'status' = 'pending', 'correct exact answer moves to finder review';
  claim_o := (res->>'claim_id')::uuid;
  perform testkit.su();
  assert (select status from public.matches where id = mid) = 'verification_required', 'match moves to verification';
  raise notice 'PASS 4/5 correct answers accepted (normalised), claim pending finder review';

  ---------------------------------------------------------------- intruder: 3 wrong tries -> flagged
  perform testkit.as_user(i1);
  insert into public.reports (id, user_id, type, item_name, category, brand, colour, description,
                              province, city, area, latitude, longitude, event_at)
  values (lost_i1, i1, 'lost', 'Samsung phone', 'mobile_phones', 'Samsung', 'Black', 'Black phone lost in Gulberg',
          'Punjab', 'Lahore', 'Gulberg', 31.5100, 74.3430, now() - interval '1 day');
  perform testkit.su();
  select id into mid_i1 from public.matches where lost_report_id = lost_i1 and found_report_id = found_id;
  assert mid_i1 is not null, 'second lost report also matches (multiple possible claimants)';
  perform testkit.as_user(i1);
  res := public.submit_claim(mid_i1, jsonb_build_array(jsonb_build_object('detail_id', d_imei, 'answer', '1111')), 'It is my phone, black Samsung, scratched');
  assert res->>'status' = 'rejected';
  res := public.submit_claim(mid_i1, jsonb_build_array(jsonb_build_object('detail_id', d_imei, 'answer', '2222')), 'It is my phone, black Samsung, scratched');
  assert res->>'status' = 'rejected';
  res := public.submit_claim(mid_i1, jsonb_build_array(jsonb_build_object('detail_id', d_imei, 'answer', '3333')), 'It is my phone, black Samsung, scratched');
  assert res->>'status' = 'flagged', 'third wrong attempt flags the claim for admin review';
  claim_i1 := (res->>'claim_id')::uuid;
  perform testkit.expect_fail(format('select public.submit_claim(%L, ''[]''::jsonb, %L)', mid_i1, 'trying again with a long note'), 'claim_exists');
  raise notice 'PASS 13 suspicious account blocked after 3 wrong attempts';

  ---------------------------------------------------------------- second claimant who only knows the IMEI
  perform testkit.as_user(i2);
  insert into public.reports (id, user_id, type, item_name, category, brand, colour, description,
                              province, city, area, latitude, longitude, event_at)
  values (lost_i2, i2, 'lost', 'Black Samsung Galaxy phone', 'mobile_phones', 'Samsung', 'Black', 'Lost at Liberty Market',
          'Punjab', 'Lahore', 'Liberty Market', 31.5105, 74.3440, now() - interval '1 day');
  perform testkit.su();
  select id into mid_i2 from public.matches where lost_report_id = lost_i2 and found_report_id = found_id;
  perform testkit.as_user(i2);
  res := public.submit_claim(mid_i2,
          jsonb_build_array(jsonb_build_object('detail_id', d_wall, 'answer', 'A red sports car'),
                            jsonb_build_object('detail_id', d_imei, 'answer', '4821')),
          'I know the last IMEI digits from the box, black Samsung');
  assert res->>'status' = 'pending' and (res->>'risk_flag')::boolean, 'multiple claimants raise a risk flag';
  claim_i2 := (res->>'claim_id')::uuid;
  perform testkit.su();
  assert (select risk_flag from public.claims where id = claim_o), 'the earlier claim is flagged as contested too';
  raise notice 'PASS 11 multiple possible claimants are flagged for the finder';

  ---------------------------------------------------------------- finder reviews privately
  perform testkit.as_user(f1);
  arr := public.get_claims_for_finder();
  assert jsonb_array_length(arr) >= 2, 'finder sees claims on their item';
  for a in select jsonb_array_elements(a2->'answers') from jsonb_array_elements(arr) a2 loop
    if a->>'kind' = 'exact' then assert a->'expected' = 'null'::jsonb, 'exact answers are never revealed to anyone'; end if;
    if a->>'kind' = 'review' then assert a->>'expected' = 'Blue mountains with snow', 'finder sees own review answer'; end if;
  end loop;
  raise notice 'PASS 7  finder reviews claimant answers; exact answers stay hidden';

  ---------------------------------------------------------------- unauthorised access attempts
  perform testkit.as_user(i1);
  select count(*) into n from public.report_private_details;      assert n = 0, 'intruder cannot read private details';
  perform testkit.as_user(ad);
  select count(*) into n from public.report_private_details;      assert n = 0, 'admin cannot read private details';
  select count(*) into n from public.claim_answers;               assert n = 0, 'admin cannot read claim answers';
  perform testkit.as_user(o1);
  select count(*) into n from public.reports where id = found_id; assert n = 0, 'owner cannot read the finder''s raw report';
  perform testkit.expect_fail(format('update public.reports set status = ''returned'' where id = %L', lost_id), 'status can only be changed');
  perform testkit.expect_fail(format('select public.finder_decide_claim(%L, ''approve'', NULL)', claim_o), 'forbidden');
  perform testkit.as_user(i1);
  perform testkit.expect_fail(format('update public.profiles set role = ''admin'' where id = %L', i1), 'role and account status');
  perform testkit.expect_fail('select public.admin_stats()', 'forbidden');
  perform testkit.expect_fail(format('select public.finder_decide_claim(%L, ''approve'', NULL)', claim_o), 'forbidden');
  perform testkit.expect_fail(format('select public.request_handover_code(%L)', claim_o), 'forbidden');
  perform testkit.expect_fail('select public.run_matching_for_report(gen_random_uuid())', 'permission denied');
  perform testkit.as_anon();
  perform testkit.expect_fail('select * from public.reports', 'permission denied');
  perform testkit.expect_fail('select * from public.report_private_details', 'permission denied');
  perform testkit.expect_fail('select public.get_my_matches()', 'permission denied');
  raise notice 'PASS 14 unauthorised access is refused (intruder, admin, anon)';

  ---------------------------------------------------------------- finder asks for more proof, then approves
  perform testkit.as_user(f1);
  perform public.finder_decide_claim(claim_o, 'request_info', 'What colour is the phone case?');
  perform testkit.as_user(o1);
  perform public.claimant_add_info(claim_o, 'The case is a dark blue silicone cover');
  perform testkit.as_user(f1);
  perform public.finder_decide_claim(claim_o, 'approve', 'Looks right');
  perform testkit.su();
  assert (select status from public.claims where id = claim_o) = 'approved';
  assert (select status from public.reports where id = found_id) = 'claimed';
  assert (select status from public.claims where id = claim_i2) = 'cancelled', 'competing claim closed on approval';
  raise notice 'PASS 7b finder asked for proof, then approved; competing claim closed';

  ---------------------------------------------------------------- handover
  perform testkit.as_user(o1);
  code := public.request_handover_code(claim_o);
  assert code ~ '^[0-9]{6}$', 'six digit handover code';
  res := public.claimant_confirm_handover(claim_o);
  assert not (res->>'ok')::boolean, 'owner cannot confirm before the finder';
  perform testkit.su();
  assert (select code_hash from public.handovers where claim_id = claim_o) not like '%' || code || '%', 'only a hash is stored';
  perform testkit.as_user(f1);
  res := public.finder_confirm_handover(claim_o, case when code = '000000' then '111111' else '000000' end);
  assert not (res->>'ok')::boolean and res->>'reason' = 'invalid_code', 'wrong handover code rejected';
  res := public.finder_confirm_handover(claim_o, code);
  assert (res->>'ok')::boolean, 'right code accepted';
  perform testkit.as_user(o1);
  perform testkit.expect_fail(format('select public.request_handover_code(%L)', claim_o), 'already used');
  res := public.claimant_confirm_handover(claim_o);
  assert (res->>'ok')::boolean, 'owner confirms receipt';
  perform testkit.su();
  assert (select status from public.reports where id = lost_id)  = 'returned';
  assert (select status from public.reports where id = found_id) = 'returned';
  assert (select status from public.matches where id = mid) = 'returned';
  assert (select status from public.claims where id = claim_o) = 'completed';
  raise notice 'PASS 8-10 handover code issued, confirmed by both sides, item marked Successfully Returned';

  ---------------------------------------------------------------- notifications
  select count(*) into n from public.notifications where user_id = o1; assert n >= 4, 'owner got notifications';
  select count(*) into n from public.notifications where user_id = f1; assert n >= 4, 'finder got notifications';
  raise notice 'PASS 15 in-app notifications created for both users';

  ---------------------------------------------------------------- admin tools
  perform testkit.as_user(ad);
  select id into flagged from public.claims where status = 'flagged' limit 1;
  assert flagged = claim_i1, 'admin can see the flagged claim';
  perform public.admin_resolve_claim(flagged, 'reject');
  perform public.admin_set_account_status(i1, 'suspended');
  perform testkit.expect_fail(format('select public.admin_set_account_status(%L, ''suspended'')', ad), 'forbidden');
  select count(*) into n from public.audit_log;  assert n > 0, 'admin can read the audit log';
  assert (public.admin_stats()->>'returned')::int >= 1, 'admin statistics work';
  perform testkit.as_user(o1);
  select count(*) into n from public.audit_log;  assert n = 0, 'normal users cannot read the audit log';
  perform testkit.expect_fail(format('select public.admin_set_account_status(%L, ''suspended'')', f1), 'forbidden');
  perform testkit.as_user(i1);
  perform testkit.expect_fail($q$insert into public.reports (user_id, type, item_name, category, city, event_at)
    values ('e0000000-0000-0000-0000-000000000003','lost','Some item','other','Lahore', now())$q$, 'row-level security');
  perform testkit.expect_fail(format('select public.submit_claim(%L, ''[]''::jsonb, %L)', mid_i1, 'long enough note to pass'), 'account_suspended');
  raise notice 'PASS 13b admin resolved dispute and suspended the abusive account; suspended user is locked out';

  ---------------------------------------------------------------- rate limit
  perform testkit.as_user(r1);
  for n in 1..10 loop
    insert into public.reports (user_id, type, item_name, category, city, event_at)
    values (r1, 'lost', 'Rate item ' || n || ' ' || md5(n::text), cats[(n % 11) + 1], 'Lahore', now());
  end loop;
  perform testkit.expect_fail($q$insert into public.reports (user_id, type, item_name, category, city, event_at)
    values ('e0000000-0000-0000-0000-000000000006','lost','One more thing','other','Lahore', now())$q$, 'rate_limit');
  raise notice 'PASS 16 report rate limit enforced';

  ---------------------------------------------------------------- public view privacy
  perform testkit.as_user(f1);
  insert into public.reports (id, user_id, type, item_name, category, description, image_path, province, city, area,
                              latitude, longitude, event_at)
  values (doc_id, f1, 'found', 'CNIC of Muhammad Ali', 'identity_documents', 'CNIC 35202-1234567-1', 'f1/doc.jpg',
          'Punjab', 'Lahore', 'My house, Street 5', 31.5000, 74.3000, now());
  insert into public.reports (id, user_id, type, item_name, category, province, city, latitude, longitude, event_at)
  values ('f0000000-0000-0000-0000-0000000000c1', f1, 'found', 'Blue umbrella', 'other', 'Punjab', 'Lahore', 31.5112, 74.3445, now());
  perform testkit.as_anon();
  select count(*) into n from public.public_reports where id = doc_id and item_name = 'Identity document'
     and image_path is null and latitude is null and area is null and description not like '%35202%';
  assert n = 1, 'identity documents are fully masked in the public view';
  select latitude into pub_lat from public.public_reports where id = 'f0000000-0000-0000-0000-0000000000c1';
  assert pub_lat = 31.51, 'public coordinates are rounded to about 1 km';
  select count(*) into n from public.search_public_reports('samsung', null, 'Lahore', 'found');
  assert n >= 1, 'anonymous search works';
  select count(*) into n from public.search_public_reports('%', null, null, 'found');
  assert n = 0, 'LIKE wildcards in the search box are escaped';
  raise notice 'PASS 17 public listings hide private data and exact locations; anonymous browsing works';

  ---------------------------------------------------------------- matching quality: negatives and edge cases
  perform testkit.su();
  insert into public.reports (id, user_id, type, item_name, category, brand, colour, description, city, latitude, longitude, event_at)
  values ('f0000000-0000-0000-0000-0000000000a1', o1, 'lost', 'Black Samsung phone', 'mobile_phones', 'Samsung', 'Black',
          'Lost near the market', 'Lahore', 31.5110, 74.3440, now() - interval '1 day'),
         ('f0000000-0000-0000-0000-0000000000a2', o1, 'lost', 'Black Samsung phone', 'mobile_phones', 'Samsung', 'Black',
          'Lost near the market', 'Karachi', 24.8607, 67.0011, now() - interval '1 day'),
         ('f0000000-0000-0000-0000-0000000000a3', o1, 'lost', 'Black Samsung phone', 'other', 'Samsung', 'Black',
          'Wrong category', 'Lahore', 31.5110, 74.3440, now() - interval '1 day'),
         ('f0000000-0000-0000-0000-0000000000a4', o1, 'lost', 'Black Samsung phone', 'mobile_phones', null, null,
          '', 'Lahore', null, null, now() - interval '1 day');
  select score into s_near from public.score_pair('f0000000-0000-0000-0000-0000000000a1', found_id);
  select score into s_far  from public.score_pair('f0000000-0000-0000-0000-0000000000a2', found_id);
  assert s_near > s_far, 'a far-away location scores lower than a nearby one';
  assert not exists (select 1 from public.score_pair('f0000000-0000-0000-0000-0000000000a3', found_id)), 'different category never matches';
  assert exists (select 1 from public.score_pair('f0000000-0000-0000-0000-0000000000a4', found_id)), 'no photo/description/location still scores safely';
  insert into public.reports (id, user_id, type, item_name, category, city, event_at)
  values ('f0000000-0000-0000-0000-0000000000a5', o1, 'lost', 'Black Samsung phone', 'mobile_phones', 'Lahore', now() + interval '1 day');
  assert not exists (select 1 from public.score_pair('f0000000-0000-0000-0000-0000000000a5', found_id)), 'item found before it was lost never matches';
  raise notice 'PASS 18 matching rules: near % vs far %; category, date, missing data handled', s_near, s_far;

  ---------------------------------------------------------------- cancelled claim, rejected match, no-private-details risk flag
  perform testkit.as_user(f1);
  insert into public.reports (id, user_id, type, item_name, category, colour, description, province, city, area, latitude, longitude, event_at)
  values ('f0000000-0000-0000-0000-0000000000b2', f1, 'found', 'Brown wallet', 'wallets', 'Brown', 'Brown leather wallet with cards',
          'Punjab', 'Lahore', 'Mall Road', 31.5600, 74.3300, now());
  perform testkit.as_user(o1);
  insert into public.reports (id, user_id, type, item_name, category, colour, description, province, city, area, latitude, longitude, event_at)
  values ('f0000000-0000-0000-0000-0000000000b1', o1, 'lost', 'Brown leather wallet', 'wallets', 'Brown', 'Brown wallet with cards inside',
          'Punjab', 'Lahore', 'Mall Road', 31.5601, 74.3301, now() - interval '1 day');
  perform testkit.su();
  select id into w_mid from public.matches where lost_report_id = 'f0000000-0000-0000-0000-0000000000b1';
  assert w_mid is not null, 'wallet match exists';
  perform testkit.as_user(o1);
  res := public.submit_claim(w_mid, '[]'::jsonb, null);
  assert res->>'status' = 'pending' and (res->>'risk_flag')::boolean, 'a found item with no private questions raises a risk flag';
  w_claim := (res->>'claim_id')::uuid;
  perform public.cancel_claim(w_claim);
  perform testkit.su();
  assert (select status from public.claims where id = w_claim) = 'cancelled', 'claimant can cancel';
  perform testkit.as_user(f1);
  perform public.reject_match(w_mid);
  perform testkit.su();
  assert (select status from public.matches where id = w_mid) = 'rejected';
  raise notice 'PASS 19 cancelled claim, rejected match and weak-evidence risk flag work';

  ---------------------------------------------------------------- abuse reporting
  perform testkit.as_user(o1);
  perform public.report_abuse(null, claim_o, 'suspicious', 'Test report');
  perform testkit.expect_fail(format('select public.report_abuse(%L, NULL, ''spam'', NULL)', lost_id), 'invalid_request');
  perform testkit.as_user(ad);
  select count(*) into n from public.fraud_reports where status = 'open'; assert n = 1, 'admin sees the abuse report';
  raise notice 'PASS 20 abuse reporting works (cannot report yourself)';

  perform testkit.su();
  raise notice '=== ALL DATABASE TESTS PASSED ===';
end
$test$;

rollback;
