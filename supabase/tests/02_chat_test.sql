-- =====================================================================
-- Chat tests + proof that a person's own reports never match each other.
-- Runs inside a transaction and is rolled back at the end.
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
  s  uuid := 'd1000000-0000-0000-0000-000000000001';  -- solo tester (own reports)
  o  uuid := 'd1000000-0000-0000-0000-000000000002';  -- owner
  f  uuid := 'd1000000-0000-0000-0000-000000000003';  -- finder
  x  uuid := 'd1000000-0000-0000-0000-000000000004';  -- outsider
  ad uuid := 'd1000000-0000-0000-0000-000000000005';  -- admin
  found_id uuid := 'd2000000-0000-0000-0000-000000000002';
  lost_id  uuid := 'd2000000-0000-0000-0000-000000000003';
  d_cash uuid; mid uuid; claim uuid; res jsonb; code text; n int;
begin
  perform testkit.su();
  insert into auth.users (id, email, raw_user_meta_data) values
    (s,  's@t.test',  '{"full_name":"Solo Tester"}'),
    (o,  'o@t.test',  '{"full_name":"Owner Person"}'),
    (f,  'f@t.test',  '{"full_name":"Finder Person"}'),
    (x,  'x@t.test',  '{"full_name":"Outsider"}'),
    (ad, 'ad@t.test', '{"full_name":"Admin"}');
  update public.profiles set role = 'admin' where id = ad;

  ------------------------------------------------ own reports never match
  perform testkit.as_user(s);
  insert into public.reports (user_id, type, item_name, category, colour, description, city, latitude, longitude, event_at)
  values (s, 'lost',  'Blue backpack', 'bags', 'Blue', 'Blue backpack with laptop', 'Lahore', 31.52, 74.35, now() - interval '1 day');
  insert into public.reports (user_id, type, item_name, category, colour, description, city, latitude, longitude, event_at)
  values (s, 'found', 'Blue backpack', 'bags', 'Blue', 'Blue backpack with laptop', 'Lahore', 31.52, 74.35, now());
  perform testkit.su();
  select count(*) into n from public.matches m join public.reports r on r.id = m.lost_report_id where r.user_id = s;
  assert n = 0, 'a person''s own lost and found reports are never matched together';
  select count(*) into n from public.notifications where user_id = s and type = 'match';
  assert n = 0, 'no match notification for your own reports';
  raise notice 'PASS A  own lost + found reports never match (needs two different people)';

  ------------------------------------------------ set up a verified claim
  perform testkit.as_user(f);
  insert into public.reports (id, user_id, type, item_name, category, colour, description, province, city, area, latitude, longitude, event_at)
  values (found_id, f, 'found', 'Brown leather wallet', 'wallets', 'Brown', 'Brown leather wallet with cards',
          'Punjab', 'Lahore', 'Mall Road', 31.5600, 74.3300, now());
  d_cash := public.add_private_detail(found_id, 'How much cash is inside?', '1500', 'exact');
  perform testkit.as_user(o);
  insert into public.reports (id, user_id, type, item_name, category, colour, description, province, city, area, latitude, longitude, event_at)
  values (lost_id, o, 'lost', 'Brown leather wallet', 'wallets', 'Brown', 'Brown wallet with cards inside',
          'Punjab', 'Lahore', 'Mall Road', 31.5601, 74.3301, now() - interval '1 day');
  perform testkit.su();
  select id into mid from public.matches where lost_report_id = lost_id and found_report_id = found_id;
  assert mid is not null, 'two different people: match created';
  perform testkit.as_user(o);
  res := public.submit_claim(mid, jsonb_build_array(jsonb_build_object('detail_id', d_cash, 'answer', '1,500')), null);
  assert res->>'status' = 'pending';
  claim := (res->>'claim_id')::uuid;

  ------------------------------------------------ chat is closed before approval
  perform testkit.expect_fail(format('select public.send_message(%L, %L)', claim, 'hello'), 'chat_not_available');
  perform testkit.as_user(f);
  perform testkit.expect_fail(format('select public.send_message(%L, %L)', claim, 'hello'), 'chat_not_available');
  perform public.finder_decide_claim(claim, 'approve', null);
  raise notice 'PASS B  chat is closed until the finder approves';

  ------------------------------------------------ chat after approval
  perform testkit.as_user(o);
  perform public.send_message(claim, 'Hello, I am the owner. Where can we meet?');
  perform testkit.su();
  select count(*) into n from public.notifications where user_id = f and type = 'message' and read = false;
  assert n = 1, 'finder gets a notification for the first message';
  perform testkit.as_user(o);
  perform public.send_message(claim, 'Is tomorrow morning fine?');
  perform testkit.su();
  select count(*) into n from public.notifications where user_id = f and type = 'message' and read = false;
  assert n = 1, 'more messages do not create more unread alerts';
  perform testkit.as_user(f);
  perform public.send_message(claim, 'Yes. Let us meet at the police facilitation centre.');
  perform testkit.su();
  select count(*) into n from public.notifications where user_id = o and type = 'message' and read = false;
  assert n = 1, 'owner gets a notification for the reply';
  raise notice 'PASS C  both sides can chat after approval; alerts do not spam';

  ------------------------------------------------ privacy and permissions
  perform testkit.as_user(o); select count(*) into n from public.messages where claim_id = claim; assert n = 3, 'owner sees the chat';
  perform testkit.as_user(f); select count(*) into n from public.messages where claim_id = claim; assert n = 3, 'finder sees the chat';
  perform testkit.as_user(x); select count(*) into n from public.messages where claim_id = claim; assert n = 0, 'outsider sees nothing';
  perform testkit.expect_fail(format('select public.send_message(%L, %L)', claim, 'hi'), 'forbidden');
  perform testkit.as_user(ad); select count(*) into n from public.messages; assert n = 0, 'admin cannot read chats';
  perform testkit.as_anon();
  perform testkit.expect_fail('select * from public.messages', 'permission denied');
  perform testkit.as_user(o);
  perform testkit.expect_fail(format('insert into public.messages (claim_id, sender_id, body) values (%L, %L, %L)', claim, o, 'direct'), 'permission denied');
  raise notice 'PASS D  only the two people can read or write; no direct inserts; admin blocked';

  ------------------------------------------------ validation and rate limit
  perform testkit.expect_fail(format('select public.send_message(%L, %L)', claim, '   '), 'invalid_message');
  perform testkit.expect_fail(format('select public.send_message(%L, %L)', claim, repeat('a', 501)), 'invalid_message');
  for n in 1..58 loop perform public.send_message(claim, 'filler ' || n); end loop;
  perform testkit.expect_fail(format('select public.send_message(%L, %L)', claim, 'one too many'), 'rate_limit');
  raise notice 'PASS E  empty/too long messages rejected; 60 messages per hour limit';

  ------------------------------------------------ after the return, chat is read-only
  perform testkit.as_user(o);
  code := public.request_handover_code(claim);
  perform testkit.as_user(f);
  res := public.finder_confirm_handover(claim, code);
  assert (res->>'ok')::boolean;
  perform testkit.as_user(o);
  res := public.claimant_confirm_handover(claim);
  assert (res->>'ok')::boolean;
  perform testkit.as_user(f);
  perform testkit.expect_fail(format('select public.send_message(%L, %L)', claim, 'thanks'), 'chat_not_available');
  select count(*) into n from public.messages where claim_id = claim; assert n >= 3, 'history stays readable';
  raise notice 'PASS F  after handover the chat becomes read-only';

  perform testkit.su();
  raise notice '=== ALL CHAT TESTS PASSED ===';
end
$test$;
rollback;
