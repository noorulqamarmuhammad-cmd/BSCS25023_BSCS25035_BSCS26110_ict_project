-- =====================================================================
-- Linkora sample data: 9 test users across Pakistan + realistic reports.
-- All test accounts use the password:  Linkora@123
-- Admin account: admin@linkora.test
-- (If inserting into auth.users is blocked on your Supabase version, create
--  the users in Dashboard > Authentication and rerun only the reports part.)
-- =====================================================================
insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
  confirmation_token, recovery_token, email_change_token_new, email_change)
select '00000000-0000-0000-0000-000000000000', u.id, 'authenticated', 'authenticated', u.email,
       extensions.crypt('Linkora@123', extensions.gen_salt('bf')), now(),
       '{"provider":"email","providers":["email"]}'::jsonb,
       jsonb_build_object('full_name', u.name, 'city', u.city, 'province', u.province, 'phone', u.phone),
       now(), now(), '', '', '', ''
from (values
  ('a0000000-0000-0000-0000-0000000000a1'::uuid, 'admin@linkora.test',  'Linkora Admin', 'Islamabad', 'Islamabad Capital Territory', null),
  ('b0000000-0000-0000-0000-000000000001'::uuid, 'ali@linkora.test',    'Ali Raza',      'Lahore',    'Punjab',      '03001234567'),
  ('b0000000-0000-0000-0000-000000000002'::uuid, 'ayesha@linkora.test', 'Ayesha Noor',   'Lahore',    'Punjab',      '03111234567'),
  ('b0000000-0000-0000-0000-000000000003'::uuid, 'sara@linkora.test',   'Sara Khan',     'Karachi',   'Sindh',       '03211234567'),
  ('b0000000-0000-0000-0000-000000000004'::uuid, 'hamza@linkora.test',  'Hamza Malik',   'Islamabad', 'Islamabad Capital Territory', '03331234567'),
  ('b0000000-0000-0000-0000-000000000005'::uuid, 'bilal@linkora.test',  'Bilal Ahmed',   'Quetta',    'Balochistan', '03451234567'),
  ('b0000000-0000-0000-0000-000000000006'::uuid, 'zainab@linkora.test', 'Zainab Shah',   'Peshawar',  'Khyber Pakhtunkhwa', '03121234567'),
  ('b0000000-0000-0000-0000-000000000007'::uuid, 'usman@linkora.test',  'Usman Tariq',   'Multan',    'Punjab',      '03061234567'),
  ('b0000000-0000-0000-0000-000000000008'::uuid, 'fatima@linkora.test', 'Fatima Iqbal',  'Faisalabad','Punjab',      '03041234567')
) as u(id, email, name, city, province, phone);

insert into auth.identities (id, user_id, identity_data, provider, provider_id, last_sign_in_at, created_at, updated_at)
select gen_random_uuid(), id, jsonb_build_object('sub', id::text, 'email', email, 'email_verified', true),
       'email', id::text, now(), now(), now()
from auth.users where email like '%@linkora.test';

update public.profiles set role = 'admin' where id = 'a0000000-0000-0000-0000-0000000000a1';

-- Headline demo: Lahore lost phone -> found phone nearby
insert into public.reports (id, user_id, type, item_name, category, brand, colour, description, distinguishing,
                            province, city, area, latitude, longitude, event_at) values
('c0000000-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-000000000001', 'lost',
 'Black Samsung phone', 'mobile_phones', 'Samsung', 'Black',
 'Lost near Liberty Market on Monday evening.', 'Small scratch on the back',
 'Punjab', 'Lahore', 'Liberty Market, Gulberg', 31.5103, 74.3436, now() - interval '1 day'),
('c0000000-0000-0000-0000-000000000002', 'b0000000-0000-0000-0000-000000000002', 'found',
 'Samsung mobile phone', 'mobile_phones', 'Samsung', 'Black',
 'Black phone with a damaged back cover.', null,
 'Punjab', 'Lahore', 'Near Liberty Market', 31.5112, 74.3445, now());

-- private verification details for the found phone (finder: Ayesha)
insert into public.report_private_details (report_id, question, kind, answer_text) values
('c0000000-0000-0000-0000-000000000002', 'What is the phone wallpaper?', 'review', 'Blue mountains with snow');
insert into public.report_private_details (id, report_id, question, kind, answer_hash)
select 'd0000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-000000000002',
       'What are the last 4 digits of the IMEI number?', 'exact',
       encode(extensions.digest('d0000000-0000-0000-0000-000000000001' || public.normalize_answer('4821'), 'sha256'), 'hex');

-- other cities
insert into public.reports (user_id, type, item_name, category, brand, colour, description, distinguishing,
                            province, city, area, latitude, longitude, event_at) values
('b0000000-0000-0000-0000-000000000003', 'found', 'Brown leather wallet', 'wallets', null, 'Brown',
 'Brown leather wallet with a few cards inside.', null, 'Sindh', 'Karachi', 'Clifton Block 4', 24.8138, 67.0300, now() - interval '2 days'),
('b0000000-0000-0000-0000-000000000004', 'lost', 'Car keys with remote', 'keys', 'Toyota', 'Black',
 'Toyota key with a red keychain lost near F-7 markaz.', 'Red keychain', 'Islamabad Capital Territory', 'Islamabad', 'F-7 Markaz', 33.7215, 73.0558, now() - interval '3 days'),
('b0000000-0000-0000-0000-000000000005', 'found', 'Black laptop bag', 'bags', 'Dell', 'Black',
 'Black laptop bag found at the bus stop.', 'Has a small tear on the zip', 'Balochistan', 'Quetta', 'Jinnah Road', 30.1950, 67.0100, now() - interval '1 day'),
('b0000000-0000-0000-0000-000000000006', 'found', 'University ID card', 'university_cards', null, null,
 'Student card found near the main gate.', null, 'Khyber Pakhtunkhwa', 'Peshawar', 'University Road', 34.0100, 71.4900, now() - interval '1 day'),
('b0000000-0000-0000-0000-000000000007', 'lost', 'Gold bangle', 'jewellery', null, 'Gold',
 'Thin gold bangle lost at the wedding hall.', 'Engraved with the letter S', 'Punjab', 'Multan', 'Cantt', 30.1950, 71.4750, now() - interval '4 days'),
('b0000000-0000-0000-0000-000000000008', 'found', 'ID card found', 'identity_documents', null, null,
 'Found near the clock tower. Name withheld on purpose.', null, 'Punjab', 'Faisalabad', 'Clock Tower', 31.4181, 73.0776, now() - interval '1 day');

-- cross-city example: lost in Lahore, found in Islamabad (travel)
insert into public.reports (user_id, type, item_name, category, brand, colour, description,
                            province, city, area, latitude, longitude, event_at) values
('b0000000-0000-0000-0000-000000000001', 'lost', 'Black Anker power bank', 'electronic_devices', 'Anker', 'Black',
 'Power bank left in a daewoo bus seat pocket.', 'Punjab', 'Lahore', 'Daewoo Terminal, Thokar', 31.4930, 74.3030, now() - interval '2 days'),
('b0000000-0000-0000-0000-000000000004', 'found', 'Anker power bank', 'electronic_devices', 'Anker', 'Black',
 'Black power bank found on a bus arriving from Lahore.', 'Islamabad Capital Territory', 'Islamabad', 'Faizabad Terminal', 33.6600, 73.0830, now());
