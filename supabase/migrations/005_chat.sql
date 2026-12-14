-- =====================================================================
-- Linkora: private chat between the finder and the owner
-- Chat opens only AFTER the finder approves a claim (so strangers cannot
-- message each other before ownership is checked). Nobody sees the other
-- person's phone number or email. A person can choose to send their own
-- number inside the chat. Admins cannot read messages.
-- Run this file once in the Supabase SQL Editor (after 001 to 004).
-- =====================================================================

create table if not exists public.messages (
  id         uuid primary key default gen_random_uuid(),
  claim_id   uuid not null references public.claims(id) on delete cascade,
  sender_id  uuid not null references public.profiles(id) on delete cascade,
  body       text not null check (char_length(body) between 1 and 500),
  created_at timestamptz not null default now()
);
create index if not exists messages_claim_idx on public.messages (claim_id, created_at);

alter table public.messages enable row level security;

drop policy if exists messages_select on public.messages;
create policy messages_select on public.messages for select to authenticated
  using (public.is_claim_party(claim_id));

-- reading only: every write goes through send_message()
revoke all on public.messages from anon;
revoke insert, update, delete on public.messages from authenticated;
grant select on public.messages to authenticated;

create or replace function public.send_message(p_claim_id uuid, p_body text) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  c public.claims; m public.matches; f public.reports;
  v_body text := trim(coalesce(p_body, ''));
  v_other uuid; v_id uuid;
begin
  if auth.uid() is null then raise exception 'not_authenticated'; end if;
  if not public.is_active_user() then raise exception 'account_suspended'; end if;

  select * into c from public.claims where id = p_claim_id;
  if c.id is null then raise exception 'not_found'; end if;
  select * into m from public.matches where id = c.match_id;
  select * into f from public.reports where id = m.found_report_id;
  if auth.uid() not in (c.claimant_id, f.user_id) then raise exception 'forbidden'; end if;

  if c.status <> 'approved' then
    raise exception 'chat_not_available: chat is open only after the finder approves the claim';
  end if;
  if char_length(v_body) < 1 or char_length(v_body) > 500 then
    raise exception 'invalid_message: write between 1 and 500 characters';
  end if;
  if (select count(*) from public.messages
      where sender_id = auth.uid() and created_at > now() - interval '1 hour') >= 60 then
    raise exception 'rate_limit: too many messages, please try again later';
  end if;

  insert into public.messages (claim_id, sender_id, body)
  values (c.id, auth.uid(), v_body) returning id into v_id;

  v_other := case when auth.uid() = c.claimant_id then f.user_id else c.claimant_id end;
  -- one unread alert per chat is enough (no spam, and no message text on the lock screen)
  if not exists (select 1 from public.notifications
                 where user_id = v_other and type = 'message' and read = false
                   and data->>'claim_id' = c.id::text) then
    perform public.notify(v_other, 'message', 'New message',
      'You have a new message about "' || left(f.item_name, 60) || '".',
      jsonb_build_object('claim_id', c.id));
  end if;
  return v_id;
end $$;

revoke execute on function public.send_message(uuid, text) from public, anon;
grant  execute on function public.send_message(uuid, text) to authenticated;

-- live updates for the chat screen (hosted Supabase has this publication)
do $$ begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    alter publication supabase_realtime add table public.messages;
  end if;
exception when duplicate_object then null;
end $$;
