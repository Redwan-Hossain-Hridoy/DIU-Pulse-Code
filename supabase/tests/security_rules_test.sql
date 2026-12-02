-- ════════════════════════════════════════════════════════════════════════
-- DIU Pulse · Database security and rule tests (backend spec 17.2; v3.0 CR-27.10)
--
-- Signs in as each role and checks both what must work and what must fail.
-- Everything runs inside one transaction that is ROLLED BACK at the end,
-- so it leaves no data behind.
--
-- How to run on the DEVELOPMENT project only:
--   Supabase dashboard → SQL Editor → paste this file → Run.
--   The result must end with:  ALL SECURITY TESTS PASSED (n checks)
--   Any failure stops with "FAIL: <what went wrong>".
--   If the editor offers "Run and enable RLS", choose "Run without RLS":
--   the two helper tables below are temporary and vanish at the end.
-- Never run it on production.
-- ════════════════════════════════════════════════════════════════════════
begin;

-- Temporary helper tables (created inside a block so the SQL Editor does
-- not ask to enable RLS on them — they disappear when the test ends).
do $$
begin
  execute 'create temp table _ids (k text primary key, v uuid) on commit drop';
  execute 'create temp table _passed (n int) on commit drop';
end $$;
insert into _passed values (0);
grant all on _ids, _passed to authenticated, anon, service_role;

-- Helpers ------------------------------------------------------------------
create or replace function pg_temp.id(k text) returns uuid language sql as $$ select v from _ids where _ids.k = $1 $$;
create or replace function pg_temp.ok(cond boolean, what text) returns void language plpgsql as $$
begin
  if cond is distinct from true then raise exception 'FAIL: %', what; end if;
  update _passed set n = n + 1;
end $$;
create or replace function pg_temp.as_user(k text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    json_build_object('sub', (select v from _ids where _ids.k = $1), 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
end $$;
create or replace function pg_temp.as_admin_db() returns void language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
end $$;
-- Runs SQL as the current role and returns the error message ('' when it worked).
create or replace function pg_temp.err(sql text) returns text language plpgsql as $$
begin
  execute sql;
  return '';
exception when others then
  return sqlerrm;
end $$;

-- Test people ----------------------------------------------------------------
insert into _ids values
  ('super',  gen_random_uuid()), ('cpc_admin', gen_random_uuid()), ('ai_admin', gen_random_uuid()),
  ('student', gen_random_uuid()), ('employee', gen_random_uuid()), ('suspended', gen_random_uuid()),
  ('newbie', gen_random_uuid()), ('outsider', gen_random_uuid());
insert into _ids select 'cpc', id from organizers where name = 'Computer and Programming Club';
insert into _ids select 'ai',  id from organizers where name = 'AI Club';
insert into _ids select 'tech', id from categories where name = 'Tech';
insert into _ids select 'others', id from categories where name = 'Others';
insert into _ids select 'cse', id from departments where name = 'Computer Science & Engineering';

insert into auth.users (id, email) select v, k || '.test@diu.edu.bd' from _ids
  where k in ('super','cpc_admin','ai_admin','student','employee','suspended','newbie');
insert into auth.users (id, email) values (pg_temp.id('outsider'), 'outsider.test@gmail.com');

insert into profiles (id, role, person_type, full_name, email, mobile, department_id, id_number, is_original_super_admin, status)
values
  (pg_temp.id('super'), 'super_admin', 'student', 'Test Super', 'super.test@diu.edu.bd', '01700000001', pg_temp.id('cse'), '9990001', false, 'active'),
  (pg_temp.id('cpc_admin'), 'admin', 'student', 'Test CPC Admin', 'cpc_admin.test@diu.edu.bd', '01700000002', pg_temp.id('cse'), '9990002', false, 'active'),
  (pg_temp.id('ai_admin'), 'admin', 'student', 'Test AI Admin', 'ai_admin.test@diu.edu.bd', '01700000003', pg_temp.id('cse'), '9990003', false, 'active');
-- CR-12: Users keep only their name and email.
insert into profiles (id, role, full_name, email, status)
values
  (pg_temp.id('student'), 'user', 'Test Student', 'student.test@diu.edu.bd', 'active'),
  (pg_temp.id('employee'), 'user', 'Test Employee', 'employee.test@diu.edu.bd', 'active'),
  (pg_temp.id('suspended'), 'user', 'Test Suspended', 'suspended.test@diu.edu.bd', 'suspended');
insert into organizer_admins (admin_id, organizer_id) values
  (pg_temp.id('cpc_admin'), pg_temp.id('cpc')), (pg_temp.id('ai_admin'), pg_temp.id('ai'));

-- Published events for both organizers, created as the database owner.
insert into _ids values ('cpc_event', gen_random_uuid()), ('ai_event', gen_random_uuid()), ('cpc_draft', gen_random_uuid());
insert into events (id, organizer_id, category_id, title, description_md, venue, starts_at, status)
values
  (pg_temp.id('cpc_event'), pg_temp.id('cpc'), pg_temp.id('tech'), 'CPC Hackathon 2026',
   'A full-day programming contest for all DIU students.', 'Room 1001', now() + interval '3 days', 'published'),
  (pg_temp.id('ai_event'), pg_temp.id('ai'), pg_temp.id('tech'), 'AI Club Workshop',
   'Hands-on session on building small machine-learning models.', 'Lab 4', now() + interval '2 days', 'published'),
  (pg_temp.id('cpc_draft'), pg_temp.id('cpc'), pg_temp.id('tech'), 'Secret draft', '', '', now() + interval '5 days', 'draft');

-- ═════ 1. Visibility ══════════════════════════════════════════════════════
select pg_temp.as_user('student');
select pg_temp.ok((select count(*) from events where id = pg_temp.id('cpc_event')) = 1, 'a User sees published events');
select pg_temp.ok((select count(*) from events where id = pg_temp.id('cpc_draft')) = 0, 'a User never sees drafts');
select pg_temp.ok((select count(*) from feed_events where id = pg_temp.id('cpc_draft')) = 0, 'drafts are not in feed_events for Users');
select pg_temp.ok((select count(*) from profiles) = 1, 'a User reads only their own profile');
select pg_temp.ok((select count(*) from activity_log) = 0, 'a User cannot read the Activity Log');
select pg_temp.ok(pg_temp.err('select * from email_exceptions') like '%permission denied%', 'email_exceptions is closed to the app');
select pg_temp.ok(pg_temp.err('select * from notifications') like '%permission denied%', 'notifications are only readable through my_inbox()');

select pg_temp.as_user('cpc_admin');
select pg_temp.ok((select count(*) from events where id = pg_temp.id('cpc_draft')) = 1, 'an admin sees their own organizer''s drafts');
select pg_temp.as_user('ai_admin');
select pg_temp.ok((select count(*) from events where id = pg_temp.id('cpc_draft')) = 0, 'an admin does not see another organizer''s drafts');

-- ═════ 2. Writing events ══════════════════════════════════════════════════
select pg_temp.as_user('student');
select pg_temp.ok(pg_temp.err(format(
  'insert into events (organizer_id, category_id, title, starts_at) values (%L, %L, %L, now() + interval ''2 days'')',
  pg_temp.id('cpc'), pg_temp.id('tech'), 'User event')) <> '', 'a User cannot create events');

select pg_temp.as_user('cpc_admin');
select pg_temp.ok(pg_temp.err(format(
  'insert into events (organizer_id, category_id, title, starts_at) values (%L, %L, %L, now() + interval ''2 days'')',
  pg_temp.id('cpc'), pg_temp.id('tech'), 'CPC new draft')) = '', 'an admin creates a draft for their own organizer');
select pg_temp.ok(pg_temp.err(format(
  'insert into events (organizer_id, category_id, title, starts_at) values (%L, %L, %L, now() + interval ''2 days'')',
  pg_temp.id('ai'), pg_temp.id('tech'), 'Wrong organizer')) <> '', 'an admin cannot create events for another organizer');
select pg_temp.ok(not exists (select 1 from information_schema.columns
   where table_schema = 'public' and table_name in ('events', 'feed_events')
     and column_name in ('interested_count', 'going_count', 'saved_count')),
  'events have no Interested, Going or Saved counter (no numbers anywhere)');
select pg_temp.ok(pg_temp.err(format(
  'update events set status = ''cancelled'' where id = %L', pg_temp.id('cpc_event'))) like '%permission denied%',
  'status changes only go through the database functions');

select pg_temp.as_user('ai_admin');
update events set title = 'Hacked title' where id = pg_temp.id('cpc_event');
select pg_temp.as_admin_db();
select pg_temp.ok((select title from events where id = pg_temp.id('cpc_event')) = 'CPC Hackathon 2026',
  'an admin of AI Club cannot update a Computer and Programming Club event');

-- ═════ 3. Date window and lifecycle ═══════════════════════════════════════
select pg_temp.as_user('cpc_admin');
with x as (
  insert into events (organizer_id, category_id, title, description_md, venue, starts_at)
  values (pg_temp.id('cpc'), pg_temp.id('tech'), 'Too soon event', 'This description is long enough to publish.', 'Hall A',
          now() + interval '30 minutes') returning id)
insert into _ids select 'soon_draft', id from x;
select pg_temp.ok(pg_temp.err(format('select publish_event(%L)', pg_temp.id('soon_draft'))) like '%at least 1 hour%',
  'publishing an event that starts within 1 hour is refused');
update events set starts_at = now() + interval '61 days' where id = pg_temp.id('soon_draft');
select pg_temp.ok(pg_temp.err(format('select publish_event(%L)', pg_temp.id('soon_draft'))) like '%at most 60 days%',
  'publishing an event more than 60 days ahead is refused (CR-01.1.1)');
update events set starts_at = now() + interval '59 days' where id = pg_temp.id('soon_draft');
select pg_temp.ok(pg_temp.err(format('select publish_event(%L)', pg_temp.id('soon_draft'))) = '',
  'publishing 59 days ahead works');
select pg_temp.as_admin_db();
update events set status = 'draft', published_at = null where id = pg_temp.id('soon_draft');
select pg_temp.as_user('cpc_admin');
select pg_temp.ok(pg_temp.err(format(
  'update events set starts_at = now() + interval ''3 days'', ends_at = now() + interval ''11 days'' where id = %L',
  pg_temp.id('soon_draft'))) like '%at most 7 days%', 'events longer than 7 days are refused');
update events set starts_at = now() + interval '3 days', ends_at = now() + interval '3 days 4 hours'
 where id = pg_temp.id('soon_draft');
select pg_temp.ok(pg_temp.err(format('select publish_event(%L)', pg_temp.id('soon_draft'))) = '', 'a valid draft publishes');
select pg_temp.ok((select status = 'published' and published_at is not null
                     and delete_after = ends_at + interval '24 hours'
                   from events where id = pg_temp.id('soon_draft')), 'publishing sets published_at and delete_after');
select pg_temp.ok(pg_temp.err(format('select cancel_event(%L, %L)', pg_temp.id('soon_draft'), '')) like '%reason%',
  'cancelling needs a reason');
select pg_temp.ok(pg_temp.err(format('select postpone_event(%L, now() + interval ''70 days'', null, %L)',
  pg_temp.id('soon_draft'), 'Venue not ready')) like '%60 days%', 'postponing outside the window is refused');
select pg_temp.ok(pg_temp.err(format('select postpone_event(%L, now() + interval ''6 days'', null, %L)',
  pg_temp.id('soon_draft'), 'Venue not ready')) = '', 'postponing inside the window works');
-- CR-10.1 / CR-09.3: any safe web link; private addresses and unsafe types refused.
select pg_temp.ok(pg_temp.err(format('update events set video_url = %L where id = %L',
  'https://www.facebook.com/share/p/1HbNcRDQeG/', pg_temp.id('soon_draft'))) = '', 'any public video link is accepted');
select pg_temp.ok(pg_temp.err(format('update events set video_url = %L where id = %L',
  'http://192.168.0.1/video.mp4', pg_temp.id('soon_draft'))) like '%video link%', 'private-network video links are refused');
select pg_temp.ok(pg_temp.err(format('update events set registration_url = %L where id = %L',
  'http://forms.example.com/x', pg_temp.id('soon_draft'))) = '', 'http registration links are accepted (CR-09.3.9)');
select pg_temp.ok(pg_temp.err(format('update events set registration_url = %L where id = %L',
  'javascript:alert(1)', pg_temp.id('soon_draft'))) <> '', 'javascript: links are refused');
select pg_temp.ok(pg_temp.err(format('update events set registration_url = %L where id = %L',
  'https://localhost/form', pg_temp.id('soon_draft'))) like '%registration link%', 'localhost links are refused');
select pg_temp.ok(pg_temp.err(format('update events set registration_url = %L where id = %L',
  'https://photo.jpg', pg_temp.id('soon_draft'))) <> '', 'a file name is not a link (no real top-level domain)');

-- CR-01.2: registration period.
select pg_temp.ok(pg_temp.err(format(
  'update events set registration_opens_at = now() + interval ''1 day'', registration_closes_at = null where id = %L',
  pg_temp.id('soon_draft'))) like '%Choose when registration closes%', 'opens needs closes');
select pg_temp.ok(pg_temp.err(format(
  'update events set registration_opens_at = now() + interval ''2 days'', registration_closes_at = now() + interval ''1 day'' where id = %L',
  pg_temp.id('soon_draft'))) like '%open before it closes%', 'opens must be before closes');
select pg_temp.ok(pg_temp.err(format(
  'update events set registration_closes_at = starts_at + interval ''1 hour'' where id = %L',
  pg_temp.id('soon_draft'))) like '%close before the event starts%', 'closes must be before the start');
select pg_temp.ok(pg_temp.err(format(
  'update events set registration_closes_at = now() + interval ''2 days'' where id = %L',
  pg_temp.id('soon_draft'))) = '', 'a registration deadline before the start is accepted');
select pg_temp.ok(pg_temp.err(format('select postpone_event(%L, now() + interval ''1 day 3 hours'', null, %L)',
  pg_temp.id('soon_draft'), 'Speaker moved')) like '%Move the registration deadline first%',
  'postponing before the registration deadline is refused (CR-01.2.9)');

-- CR-01.5: date shown on the card.
select pg_temp.ok(pg_temp.err(format(
  'update events set card_date_mode = ''custom'', card_date_text = ''ab'' where id = %L',
  pg_temp.id('soon_draft'))) like '%3–40 characters%', 'own card text needs 3–40 characters');
select pg_temp.ok(pg_temp.err(format(
  'update events set card_date_mode = ''custom'', card_date_text = ''Round 1: 20 Nov · Final: 5 Dec'' where id = %L',
  pg_temp.id('soon_draft'))) = '', 'own card text is accepted');
select pg_temp.ok(pg_temp.err(format(
  'update events set card_date_mode = ''registration_deadline'', registration_closes_at = null, registration_opens_at = null where id = %L',
  pg_temp.id('soon_draft'))) like '%registration deadline only%', 'deadline label needs a deadline');
update events set card_date_mode = 'event' where id = pg_temp.id('soon_draft');

-- CR-09.5.14: only the toolbar's formatting is stored.
select pg_temp.ok(pg_temp.err(format(
  'update events set description_doc = %L where id = %L',
  '[{"insert":"Big "},{"insert":"news","attributes":{"bold":true,"color":"#C62828"}},{"insert":" for everyone at DIU\n","attributes":{"header":2}}]',
  pg_temp.id('soon_draft'))) = '', 'allowed formatting is accepted');
select pg_temp.ok((select description_text = 'Big news for everyone at DIU' and description_md = ''
                     from events where id = pg_temp.id('soon_draft')),
  'the plain-text copy is made by the database');
select pg_temp.ok(pg_temp.err(format(
  'update events set description_doc = %L where id = %L',
  '[{"insert":"Click me","attributes":{"link":"javascript:alert(1)"}},{"insert":"\n"}]',
  pg_temp.id('soon_draft'))) like '%formatting that isn''t allowed%', 'unsafe links in the description are refused');
select pg_temp.ok(pg_temp.err(format(
  'update events set description_doc = %L where id = %L',
  '[{"insert":{"image":"https://x.com/a.png"}},{"insert":"\n"}]',
  pg_temp.id('soon_draft'))) like '%formatting that isn''t allowed%', 'embedded images are refused');
select pg_temp.ok(pg_temp.err(format(
  'update events set description_doc = %L where id = %L',
  '[{"insert":"Comic\n","attributes":{"font":"comic"}}]',
  pg_temp.id('soon_draft'))) like '%formatting that isn''t allowed%', 'unknown formatting is refused');

-- CR-01.1.3: the window comes from a setting that stays between 14 and 60.
select pg_temp.as_admin_db();
select pg_temp.ok(pg_temp.err('update app_config set value = ''70'' where key = ''max_lead_days''') like '%outside%',
  'max_lead_days cannot be above 60');
select pg_temp.ok(pg_temp.err('update app_config set value = ''10'' where key = ''max_lead_days''') like '%outside%',
  'max_lead_days cannot be below 14');
select pg_temp.ok(pg_temp.err('update app_config set value = ''30'' where key = ''max_lead_days''') = '',
  'max_lead_days can be 30');
update app_config set value = '60' where key = 'max_lead_days';
select pg_temp.as_user('cpc_admin');

select pg_temp.as_user('ai_admin');
select pg_temp.ok(pg_temp.err(format('select cancel_event(%L, %L)', pg_temp.id('cpc_event'), 'Not mine')) like '%own organizer%',
  'an admin cannot cancel another organizer''s event');

-- ═════ 4. Interested (CR-13) ═════════════════════════════════════════════
select pg_temp.as_user('student');
select pg_temp.ok((select (toggle_interest(pg_temp.id('cpc_event')) ->> 'interested')::boolean), 'a User marks Interested');
select pg_temp.ok((select toggle_interest(pg_temp.id('ai_event')) ? 'count') = false,
  'toggle_interest never returns the number of interested people');
select toggle_interest(pg_temp.id('ai_event'));
select pg_temp.ok((select is_interested from feed_events where id = pg_temp.id('cpc_event')),
  'feed_events shows the User''s own Interested mark');
select pg_temp.ok((select count(*) from event_interests where user_id = pg_temp.id('student')) = 1,
  'a User reads their own Interested marks');
select pg_temp.as_user('employee');
select toggle_interest(pg_temp.id('cpc_event'));
select pg_temp.ok((select count(*) from event_interests where event_id = pg_temp.id('cpc_event')) = 1,
  'a User cannot read anyone else''s Interested marks');
select pg_temp.as_user('cpc_admin');
select pg_temp.ok((select count(*) from event_interests where event_id = pg_temp.id('cpc_event')) = 0,
  'the organizer''s admin cannot read who is interested');
select pg_temp.ok((select count(*) from feed_events where id = pg_temp.id('cpc_event') and is_interested) = 0,
  'the organizer''s admin sees only their own mark, not other people''s');
select pg_temp.as_user('super');
select pg_temp.ok((select count(*) from event_interests where event_id = pg_temp.id('cpc_event')) = 0,
  'a Super Admin cannot read who is interested either');
select pg_temp.ok(pg_temp.err(format('select * from event_audience(%L)', pg_temp.id('cpc_event'))) like '%permission denied%',
  'nobody in the app can list the interested people');
select pg_temp.ok(pg_temp.err(format('select toggle_going(%L)', pg_temp.id('cpc_event'))) like '%does not exist%',
  'the Going functions are gone');
select pg_temp.ok(pg_temp.err('select * from event_going') like '%does not exist%', 'the Going table is gone');

select pg_temp.as_user('student');
select toggle_interest(pg_temp.id('cpc_event'));
select pg_temp.ok((select count(*) from event_interests where event_id = pg_temp.id('cpc_event')) = 0,
  'tapping again removes the mark');
select pg_temp.ok(pg_temp.err(format('select toggle_interest(%L)', pg_temp.id('cpc_draft'))) like '%no longer available%',
  'drafts cannot be marked');
select pg_temp.as_admin_db();
insert into _ids values ('past_event', gen_random_uuid()), ('cancelled_event', gen_random_uuid());
-- Rows the app could never create (an event in the past, a mark on a
-- cancelled event) are written with the rule triggers paused. Only the
-- table owner can do this; everything is rolled back at the end.
alter table events disable trigger user;
alter table event_interests disable trigger interest_window;
insert into events (id, organizer_id, category_id, title, description_md, venue, starts_at, ends_at, status, status_note, delete_after)
values
  (pg_temp.id('past_event'), pg_temp.id('cpc'), pg_temp.id('tech'), 'Ended contest', 'This event already took place last week.',
   'Room 1002', now() - interval '3 hours', now() - interval '1 hour', 'published', null, now() + interval '23 hours'),
  (pg_temp.id('cancelled_event'), pg_temp.id('cpc'), pg_temp.id('tech'), 'Cancelled seminar', 'This seminar was cancelled by the club.',
   'Room 1003', now() + interval '4 days', null, 'cancelled', 'Speaker unavailable', now() + interval '5 days');
insert into event_interests (event_id, user_id) values (pg_temp.id('cancelled_event'), pg_temp.id('employee'))
  on conflict do nothing;
alter table events enable trigger user;
alter table event_interests enable trigger interest_window;
select pg_temp.as_user('student');
select pg_temp.ok(pg_temp.err(format('select toggle_interest(%L)', pg_temp.id('past_event'))) like '%ended%',
  'Interested closes when the event ends');
select pg_temp.ok(pg_temp.err(format('select toggle_interest(%L)', pg_temp.id('cancelled_event'))) like '%cancelled%',
  'Interested is not available on cancelled events');
select pg_temp.ok(pg_temp.err(format('insert into event_interests (event_id, user_id) values (%L, %L)',
  pg_temp.id('ai_event'), pg_temp.id('student'))) like '%permission denied%', 'marks are written only through toggle_interest()');

select pg_temp.as_user('suspended');
select pg_temp.ok(pg_temp.err(format('select toggle_interest(%L)', pg_temp.id('cpc_event'))) like '%suspended%',
  'suspended accounts cannot write');

-- ═════ 5. Profiles (CR-12) ═══════════════════════════════════════════════
select pg_temp.as_user('student');
select pg_temp.ok(pg_temp.err(format('update profiles set role = ''super_admin'' where id = %L', pg_temp.id('student')))
  like '%permission denied%', 'a User cannot make themselves an admin');
select pg_temp.ok(pg_temp.err('select update_my_mobile(''01811111111'')') like '%does not keep a mobile%',
  'Users have no mobile number to change');
select pg_temp.ok(pg_temp.err('select update_my_name(''Test Student Renamed'')') = '', 'a User changes their own name');
select pg_temp.ok((select full_name from profiles where id = pg_temp.id('student')) = 'Test Student Renamed',
  'the new name is stored');
select pg_temp.ok(pg_temp.err('select update_my_name(''R2-D2'')') like '%letters%', 'names with digits are refused');
select pg_temp.ok(pg_temp.err('select update_my_name(''Al'')') like '%3–60%', 'names shorter than 3 characters are refused');
select pg_temp.as_user('cpc_admin');
select pg_temp.ok(pg_temp.err('select update_my_mobile(''01811111111'')') = '', 'staff change their own mobile number');
select pg_temp.ok(pg_temp.err('select update_my_mobile(''12345'')') like '%11 digits%', 'mobile numbers are validated');
select pg_temp.ok(pg_temp.err('select update_my_name(''New Admin Name'')') like '%Super Admin%',
  'staff names are changed by a Super Admin only');

select pg_temp.as_user('outsider');
select pg_temp.ok(pg_temp.err('select complete_registration(''Out Sider'')') like '%official DIU email%',
  'registration refuses non-DIU emails');

select pg_temp.as_user('newbie');
select pg_temp.ok(pg_temp.err('select complete_registration(''N3w Student'')') like '%letters%', 'registration validates the name');
select pg_temp.ok(pg_temp.err('select complete_registration(''New Student'')') = '',
  'a DIU student registers with name and email only');
select pg_temp.ok((select person_type is null and mobile is null and id_number is null and department_id is null
                     from profiles where id = pg_temp.id('newbie')), 'a new User has no type, ID, department or mobile');
select pg_temp.ok((select count(*) from consent_records) = 2, 'registration stores Terms and Privacy consent');
select pg_temp.ok((select (my_profile() ->> 'role') = 'user'), 'new accounts are Users');
select pg_temp.ok(pg_temp.err('select complete_registration(''New Student'')') like '%already complete%',
  'one account per email');

select pg_temp.as_admin_db();
set local role service_role;
select pg_temp.ok(pg_temp.err(format('update profiles set role = ''admin'' where id = %L', pg_temp.id('newbie')))
  like '%profiles_staff_details%', 'promoting a User is refused until the staff details are filled in');
select pg_temp.ok(pg_temp.err(format(
  'update profiles set role = ''admin'', person_type = ''student'', mobile = ''01799999998'', id_number = ''9990002'', ' ||
  'department_id = %L where id = %L', pg_temp.id('cse'), pg_temp.id('newbie'))) like '%duplicate%',
  'two staff accounts cannot have the same ID number');
select pg_temp.ok(pg_temp.err(format(
  'update profiles set role = ''admin'', person_type = ''student'', mobile = ''01799999998'', id_number = ''242-35-042'', ' ||
  'department_id = %L where id = %L', pg_temp.id('cse'), pg_temp.id('newbie'))) = '',
  'promotion works with complete staff details');
update profiles set role = 'user' where id = pg_temp.id('newbie');
select pg_temp.ok((select person_type is null and mobile is null and id_number is null and department_id is null
                     and full_name = 'New Student' from profiles where id = pg_temp.id('newbie')),
  'an Admin who becomes a User again keeps only name and email');
select pg_temp.ok(pg_temp.err(format('update profiles set mobile = ''01700000009'' where id = %L', pg_temp.id('newbie')))
  like '%profiles_user_minimal%', 'Users cannot hold staff details');
reset role;

-- ═════ 6. Reports and inbox ═══════════════════════════════════════════════
select pg_temp.as_user('student');
select report_event(pg_temp.id('ai_event'), 'spam', 'Looks like spam');
select pg_temp.ok(pg_temp.err(format('select report_event(%L, ''spam'', null)', pg_temp.id('ai_event'))) like '%already reported%',
  'one open report per person per event');
select pg_temp.ok((select count(*) from my_inbox(30, null) where type = 'new_report') = 0, 'Users do not get report alerts');
select pg_temp.as_user('super');
select pg_temp.ok((select count(*) from my_inbox(30, null) where type = 'new_report') = 1, 'Super Admins get report alerts');
select pg_temp.ok((select count(*) from open_reports() where event_id = pg_temp.id('ai_event')) = 1, 'Super Admins list open reports');
select pg_temp.ok(unread_count() = 1, 'unread count works');
select mark_all_read();
select pg_temp.ok(unread_count() = 0, 'mark all as read works');

-- CR-18.3: deleting alerts affects only the person who deletes them.
select pg_temp.as_admin_db();
insert into _ids values ('shared_alert', gen_random_uuid());
insert into notifications (id, type, audience, event_id, organizer_id, category_id, title, body)
values (pg_temp.id('shared_alert'), 'new_event', 'everyone', pg_temp.id('cpc_event'), pg_temp.id('cpc'), pg_temp.id('tech'),
        'New event: CPC Hackathon 2026', 'Computer and Programming Club');
select pg_temp.as_user('student');
select pg_temp.ok((select count(*) from my_inbox(30, null) where id = pg_temp.id('shared_alert')) = 1, 'a shared alert is listed');
select pg_temp.ok(unread_count() >= 1, 'the shared alert is unread');
select pg_temp.ok(delete_notifications(array[pg_temp.id('shared_alert')]) = 1, 'a person deletes an alert');
select pg_temp.ok((select count(*) from my_inbox(30, null) where id = pg_temp.id('shared_alert')) = 0,
  'a deleted alert stays deleted after a refresh');
select pg_temp.ok((select count(*) from notification_dismissals) = 1, 'a person reads their own deletions');
select pg_temp.as_user('employee');
select pg_temp.ok((select count(*) from my_inbox(30, null) where id = pg_temp.id('shared_alert')) = 1,
  'deleting a shared alert leaves it in other people''s Alerts');
select pg_temp.ok((select count(*) from notification_dismissals) = 0, 'people cannot see other people''s deletions');
select pg_temp.ok(pg_temp.err(format('insert into notification_dismissals (notification_id, user_id) values (%L, %L)',
  pg_temp.id('shared_alert'), pg_temp.id('student'))) like '%permission denied%', 'deletions are written only through the functions');
select pg_temp.ok(clear_all_notifications() >= 1, 'Clear all removes every alert of the person');
select pg_temp.ok((select count(*) from my_inbox(100, null)) = 0 and unread_count() = 0, 'after Clear all the list is empty');
select pg_temp.as_user('student');
select pg_temp.ok(restore_notifications(array[pg_temp.id('shared_alert')]) = 1, 'Undo brings a deleted alert back');
select pg_temp.ok((select count(*) from my_inbox(30, null) where id = pg_temp.id('shared_alert')) = 1, 'the restored alert is listed again');

-- ═════ 7. Organizers, categories, storage ═════════════════════════════════
select pg_temp.as_user('cpc_admin');
select pg_temp.ok(pg_temp.err('insert into organizers (name, type) values (''Fake Club'', ''club'')') <> '',
  'admins cannot add organizers');
select pg_temp.ok(public.can_manage_organizer_folder(pg_temp.id('cpc')::text), 'admin may upload into their organizer''s folder');
select pg_temp.ok(not public.can_manage_organizer_folder(pg_temp.id('ai')::text), 'admin may not upload into another organizer''s folder');
-- Real dev data may already have other admins for this organizer, so check membership, not an exact count.
select pg_temp.ok(exists (select 1 from my_organizer_admins() where admin_id = pg_temp.id('cpc_admin') and is_me)
  and not exists (select 1 from my_organizer_admins() where admin_id = pg_temp.id('ai_admin')),
  'admins see their co-admins (and not another organizer''s admins)');

select pg_temp.ok((select upcoming from upcoming_event_counts() where kind = 'organizer' and ref_id = pg_temp.id('cpc')) >= 1,
  'everyone reads the upcoming-event counts (pulse icon)');
select pg_temp.ok(pg_temp.err(format('select category_active_events(%L)', pg_temp.id('tech'))) like '%Super Admins%',
  'only Super Admins check a category before deleting it');
select pg_temp.ok((select count(*) from organizers where type = 'club') = 57 and
                  (select count(*) from organizers where type = 'institute') = 12, '57 clubs and 12 institutes');

select pg_temp.as_user('super');
insert into categories (name) values ('Test Category');
select pg_temp.ok(category_active_events((select id from categories where name = 'Test Category')) = 0,
  'a new category has no active events');
update events set category_id = (select id from categories where name = 'Test Category') where id = pg_temp.id('ai_event');
select pg_temp.ok(category_active_events((select id from categories where name = 'Test Category')) = 1,
  'the delete confirmation counts the category''s active events');
select delete_category((select id from categories where name = 'Test Category'));
select pg_temp.ok((select category_id from events where id = pg_temp.id('ai_event')) = pg_temp.id('others'),
  'deleting a category moves its events to Others');
select pg_temp.ok(pg_temp.err(format('select delete_category(%L)', pg_temp.id('others'))) like '%cannot be deleted%',
  '"Others" cannot be deleted');
select pg_temp.ok((select (overview_stats() ->> 'admins')::int) >= 2, 'Super Admin overview works');
select pg_temp.ok((select count(*) from activity_log) > 0, 'Super Admins read the Activity Log');

-- ═════ 8. Notifications (Stage 9) ═════════════════════════════════════════
select pg_temp.as_user('student');
select pg_temp.ok(pg_temp.err('select public.verify_cron_key(''x'')') like '%permission denied%',
  'the app cannot test the shared secret');
select pg_temp.ok(pg_temp.err('select * from public.due_reminders(''1h'')') like '%permission denied%',
  'the app cannot list due reminders');
select pg_temp.ok(pg_temp.err('select public.call_edge(''notify'', ''{}'')') like '%permission denied%',
  'the app cannot call Edge Functions through the database');
select pg_temp.ok(pg_temp.err('select * from public.event_audience(gen_random_uuid())') like '%permission denied%',
  'the app cannot list who is interested in an event');
select pg_temp.ok(not exists (select 1 from pg_proc where proname in ('interest_summary', 'going_summary', 'count_interests')),
  'no function counts Interested marks');
select pg_temp.as_admin_db();
select pg_temp.ok(not exists (select 1 from cron.job where jobname = 'daily-admin-summary'),
  'the daily summary job is gone');
select pg_temp.as_user('student');
select pg_temp.ok(pg_temp.err('select * from public.inbox_items(gen_random_uuid())') like '%permission denied%',
  'nobody can read another person''s Alerts');
select pg_temp.ok(pg_temp.err('select count(*) from vault.decrypted_secrets') <> '', 'the app cannot read Vault');
select pg_temp.ok(pg_temp.err('select * from public.unfinished_registrations()') like '%permission denied%',
  'the app cannot list unfinished registrations (Stage 10)');
select pg_temp.ok(pg_temp.err('select * from public.orphan_photo_paths()') like '%permission denied%',
  'the app cannot list stored files (Stage 10)');

select register_device_token(repeat('a', 40), '1.0.0');
select pg_temp.ok((select count(*) from device_tokens where user_id = pg_temp.id('student')) = 1, 'a person registers this phone');
update notification_preferences set quiet_enabled = false, frequency = 'important' where user_id = pg_temp.id('student');
select pg_temp.ok((select frequency from notification_preferences where user_id = pg_temp.id('student')) = 'important',
  'a person changes their own notification settings');
insert into followed_organizers (user_id, organizer_id) values (pg_temp.id('student'), pg_temp.id('cpc'));
select pg_temp.ok((select count(*) from followed_organizers) = 1, 'a person follows an organizer');
select pg_temp.ok(pg_temp.err(format('insert into followed_organizers (user_id, organizer_id) values (%L, %L)',
  pg_temp.id('employee'), pg_temp.id('cpc'))) <> '', 'nobody can follow on someone else''s behalf');

select pg_temp.as_user('employee');
select pg_temp.ok((select count(*) from device_tokens) = 0, 'people cannot see other people''s phones');
select pg_temp.ok((select count(*) from notification_preferences) = 1, 'people see only their own notification settings');
select pg_temp.ok(pg_temp.err(format('update notification_preferences set master = false where user_id = %L',
  pg_temp.id('student'))) = '' and
  (select count(*) from notification_preferences where user_id = pg_temp.id('student')) = 0,
  'changing someone else''s notification settings has no effect');
select register_device_token(repeat('a', 40), '1.0.0');
select pg_temp.ok((select count(*) from device_tokens) = 1, 'a phone that changes hands moves to the new account');
select pg_temp.as_admin_db();
select pg_temp.ok((select user_id from device_tokens where token = repeat('a', 40)) = pg_temp.id('employee'),
  'the token now belongs only to the person signed in on it');

-- ═════ Phase 2: organizer pages (CR-03.5) ════════════════════════════════
select pg_temp.as_user('cpc_admin');
select pg_temp.ok(pg_temp.err(format(
  'select save_organizer_profile(%L, %L, null, %L::jsonb, %L::jsonb)', pg_temp.id('cpc'), 'We build things.',
  '[{"label":"WhatsApp group","url":"https://chat.whatsapp.com/AbC123"},{"label":"Website","url":"https://diu.edu.bd"}]',
  '[{"name":"Rafi Ahmed","position":"Communication Secretary","mobile":"01712345678","consent":true}]')) = '',
  'an Admin saves their organizer page');
select pg_temp.ok((select count(*) from organizer_links where organizer_id = pg_temp.id('cpc')) = 2
              and (select description from organizers where id = pg_temp.id('cpc')) = 'We build things.',
  'links and description are stored');
select pg_temp.ok(pg_temp.err(format(
  'select save_organizer_profile(%L, %L, null, %L::jsonb, %L::jsonb)', pg_temp.id('cpc'), '', '[]',
  '[{"name":"No Consent","mobile":"01712345678"}]')) like '%agreed to show%',
  'a contact with a mobile number needs the consent box (CR-03.5.5.1)');
select pg_temp.ok(pg_temp.err(format(
  'select save_organizer_profile(%L, %L, null, %L::jsonb, %L::jsonb)', pg_temp.id('cpc'), '',
  '[{"label":"Bad","url":"javascript:alert(1)"}]', '[]')) like '%doesn''t look like a web link%',
  'unsafe organizer links are refused');
select pg_temp.ok(pg_temp.err(format(
  'select save_organizer_profile(%L, %L, null, %L::jsonb, %L::jsonb)', pg_temp.id('ai'), 'x', '[]', '[]'))
  like '%Only this organizer%', 'an Admin cannot edit another organizer''s page');
update organizers set name = 'Renamed by admin' where id = pg_temp.id('cpc');
select pg_temp.ok((select name from organizers where id = pg_temp.id('cpc')) = 'Computer and Programming Club',
  'an Admin cannot rename the organizer (CR-03.5.4.5)');
select pg_temp.as_user('student');
select pg_temp.ok((select count(*) from organizer_contacts where organizer_id = pg_temp.id('cpc')) = 1,
  'organizer pages are visible to everyone signed in');
select pg_temp.ok(pg_temp.err(format('select save_organizer_profile(%L, %L, null, %L::jsonb, %L::jsonb)',
  pg_temp.id('cpc'), 'x', '[]', '[]')) like '%Only this organizer%', 'a User cannot edit organizer pages');

-- ═════ Phase 2: reports for organizers (CR-20) ═══════════════════════════
select pg_temp.as_user('employee');
select report_event(pg_temp.id('cpc_event'), 'false_information', 'Venue is wrong');
select pg_temp.as_user('cpc_admin');
select pg_temp.ok((select count(*) from my_organizer_reports() where event_id = pg_temp.id('cpc_event')) = 1,
  'the organizer''s Admin sees the report');
select pg_temp.ok(not exists (select 1 from pg_proc p, unnest(p.proargnames) a
                               where p.proname = 'my_organizer_reports' and a like 'reporter%'),
  'the Admin''s list has no reporter columns (CR-20.2)');
select pg_temp.ok((select count(*) from event_reports) = 0, 'Admins cannot read report rows directly');
select respond_to_report((select report_id from my_organizer_reports() limit 1), 'Venue corrected', true);
select pg_temp.ok((select status::text from my_organizer_reports() limit 1) = 'organizer_fixed',
  'the Admin responds and marks it fixed');
select pg_temp.as_user('ai_admin');
select pg_temp.ok((select count(*) from my_organizer_reports() where event_id = pg_temp.id('cpc_event')) = 0,
  'another organizer''s Admin does not see it (CR-20.8)');
select pg_temp.ok(pg_temp.err(format('select review_report(%L, %L)',
  (select id from event_reports limit 1), 'closed')) like '%Only Super Admins%', 'Admins cannot close reports');
select pg_temp.as_user('super');
select pg_temp.ok((select admin_response from open_reports() where event_id = pg_temp.id('cpc_event') limit 1) = 'Venue corrected',
  'the Super Admin sees the organizer''s response');
select review_report((select report_id from open_reports() where event_id = pg_temp.id('cpc_event') limit 1), 'closed');
select pg_temp.ok((select count(*) from open_reports() where event_id = pg_temp.id('cpc_event')) = 0,
  'the Super Admin closes the report');

-- ═════ Phase 2: rate limits (CR-27.3) ════════════════════════════════════
-- The employee reported once above; four more reports in the hour are fine.
select pg_temp.as_user('employee');
select pg_temp.ok((select count(*) from generate_series(1, 4) g
                    where pg_temp.err('select check_rate_limit(''report_event'', 5, interval ''1 hour'')') = '') = 4,
  'five reports an hour are fine');
select pg_temp.ok(pg_temp.err(format('select report_event(%L, %L, %L)', pg_temp.id('ai_event'), 'spam', 'x'))
  like '%Too many tries%', 'the sixth report within an hour is refused');

-- ═════ Phase 2: Super Admin contacts and staff directory (CR-21, CR-23) ══
select pg_temp.as_user('student');
select pg_temp.ok(pg_temp.err('select * from super_admin_contacts()') like '%Only Admins and Super Admins%',
  'Users never see the Super Admin list (CR-21.5)');
select pg_temp.as_user('super');
select set_show_mobile_to_admins(false);
select pg_temp.as_user('cpc_admin');
select pg_temp.ok((select mobile from super_admin_contacts() where id = pg_temp.id('super')) is null
              and (select email from super_admin_contacts() where id = pg_temp.id('super')) is not null,
  'with the switch off, Admins see the email only (CR-21.4)');
select pg_temp.ok(pg_temp.err('select * from staff_directory()') like '%Only Super Admins%',
  'Admins cannot get the staff directory data (CR-23.5)');
select pg_temp.ok(pg_temp.err('select * from photo_storage_used()') like '%Only Super Admins%',
  'Admins cannot see storage use');
select pg_temp.as_user('super');
select pg_temp.ok((select count(*) from staff_directory() where kind = 'admin') >= 2, 'the Super Admin gets the directory');
select pg_temp.as_admin_db();
select pg_temp.ok(exists (select 1 from activity_log where action = 'staff_directory.exported'),
  'the export is in the Activity Log (CR-23.4)');

-- ═════ Phase 2: email and registration helpers are server-only ═══════════
select pg_temp.as_user('super');
select pg_temp.ok(pg_temp.err('select email_link_key()') like '%permission denied%', 'nobody reads the email signing key');
select pg_temp.ok(pg_temp.err(format('select turn_off_email_alerts(%L)', pg_temp.id('student'))) like '%permission denied%',
  'the turn-off function is server-only');
select pg_temp.ok(pg_temp.err('select * from due_registration_closing(10)') like '%permission denied%',
  'registration alert helpers are server-only');
select pg_temp.ok(pg_temp.err('select * from email_queue') like '%permission denied%', 'the email queue is server-only');

-- ═════ Phase 2: Insights (CR-07) ════════════════════════════════════════
select pg_temp.as_admin_db();
create temp table _ins_expect as
  select count(*)::int as n from events
   where status in ('published', 'postponed') and coalesce(ends_at, starts_at) >= now();
grant select on _ins_expect to authenticated;
select pg_temp.as_user('student');
delete from followed_organizers where user_id = pg_temp.id('student');
delete from followed_categories where user_id = pg_temp.id('student');
select pg_temp.ok((select total from insights_summary()) = (select n from _ins_expect),
  'Insights counts published and postponed events that have not ended; never drafts or cancelled (CR-07.3)');
select pg_temp.ok((select following from insights_summary()) is null,
  '"From what you follow" is hidden for a person who follows nothing (CR-07.4.1)');
select pg_temp.ok((select coalesce(sum((c ->> 'event_count')::int), 0) from insights_summary(),
                          jsonb_array_elements(categories) c) = (select total from insights_summary()),
  'the category rows add up to the total, and no category is listed without events (CR-07.3.2)');
select pg_temp.as_admin_db();
set local role anon;
select pg_temp.ok(pg_temp.err('select * from insights_summary()') like '%permission denied%',
  'signed-out visitors get no Insights');
reset role;

-- ═════ Phase 3: feedback (CR-03.6) ═══════════════════════════════════════
select pg_temp.as_admin_db();
alter table event_interests disable trigger interest_window;
insert into event_interests (event_id, user_id) values
  (pg_temp.id('past_event'), pg_temp.id('student')), (pg_temp.id('past_event'), pg_temp.id('employee'))
  on conflict do nothing;
alter table event_interests enable trigger interest_window;
select pg_temp.as_user('student');
select pg_temp.ok(feedback_state(pg_temp.id('past_event')) = 'open', 'an interested person can rate after the end');
select pg_temp.ok(pg_temp.err(format('select rate_event(%L, 4, %L)', pg_temp.id('cpc_event'), 'x')) like '%after it ends%',
  'no rating before the event ends');
select rate_event(pg_temp.id('past_event'), 3, 'Good but long');
select rate_event(pg_temp.id('past_event'), 5, 'Great contest');
select pg_temp.ok((select count(*) from event_feedback where event_id = pg_temp.id('past_event')) = 1
              and (select stars from event_feedback where event_id = pg_temp.id('past_event')) = 5,
  'one rating per person; changing it replaces it (CR-03.6.4)');
select pg_temp.ok(pg_temp.err(format('select rate_event(%L, 6, null)', pg_temp.id('past_event'))) like '%1 to 5%',
  'stars must be 1–5');
select pg_temp.ok(pg_temp.err(format('select rate_event(%L, 4, %L)', pg_temp.id('past_event'), repeat('x', 201))) like '%200%',
  'comments have at most 200 characters');
select pg_temp.as_user('outsider');
select pg_temp.ok(pg_temp.err(format('select rate_event(%L, 4, null)', pg_temp.id('past_event'))) like '%Only people who marked%'
               or pg_temp.err(format('select rate_event(%L, 4, null)', pg_temp.id('past_event'))) like '%profile%',
  'people who did not mark the event cannot rate it');
select pg_temp.as_user('employee');
select pg_temp.ok(pg_temp.err(format('select rate_event(%L, 4, null)', pg_temp.id('cancelled_event'))) like '%Cancelled events%',
  'cancelled events ask for no feedback (CR-03.6.5)');
select rate_event(pg_temp.id('past_event'), 2, null);
select pg_temp.ok((select count(*) from event_feedback) = 1, 'everyone reads only their own rating');
select pg_temp.as_user('cpc_admin');
select pg_temp.ok((select count(*) from event_feedback) = 0, 'Admins cannot read feedback rows (authors stay hidden, CR-27.10)');
select pg_temp.ok((event_feedback_summary(pg_temp.id('past_event')) ->> 'average')::numeric = 3.5
              and (event_feedback_summary(pg_temp.id('past_event')) ->> 'count')::int = 2,
  'the Admin sees the average and the number of ratings (CR-03.6.2)');
select pg_temp.ok(event_feedback_summary(pg_temp.id('past_event'))::text not like '%' || pg_temp.id('student')::text || '%'
              and (event_feedback_summary(pg_temp.id('past_event')) -> 'comments' -> 0 ->> 'number') = '1',
  'comments are numbered, without who wrote them');
select hide_feedback((event_feedback_summary(pg_temp.id('past_event')) -> 'comments' -> 0 ->> 'id')::uuid, true);
select pg_temp.ok((event_feedback_summary(pg_temp.id('past_event')) -> 'comments' -> 0 ->> 'hidden')::boolean
              and (event_feedback_summary(pg_temp.id('past_event')) ->> 'average')::numeric = 3.5,
  'a hidden comment is marked hidden and the average is unchanged (CR-03.6.6)');
select pg_temp.ok(pg_temp.err(format('select delete_feedback(%L)',
  (event_feedback_summary(pg_temp.id('past_event')) -> 'comments' -> 0 ->> 'id'))) like '%Only Super Admins%',
  'Admins cannot delete comments');
select pg_temp.as_user('ai_admin');
select pg_temp.ok(pg_temp.err(format('select event_feedback_summary(%L)', pg_temp.id('past_event'))) like '%Only the organizer%',
  'another organizer''s Admin cannot see the feedback');
select pg_temp.ok(pg_temp.err(format('select hide_feedback(%L, true)', gen_random_uuid())) like '%no longer exists%',
  'hiding needs an existing comment');
select pg_temp.as_user('super');
select delete_feedback((event_feedback_summary(pg_temp.id('past_event')) -> 'comments' -> 0 ->> 'id')::uuid);
select pg_temp.ok(jsonb_array_length(event_feedback_summary(pg_temp.id('past_event')) -> 'comments') = 0
              and (event_feedback_summary(pg_temp.id('past_event')) ->> 'count')::int = 2,
  'a Super Admin deletes the comment; the rating stays');
select pg_temp.as_admin_db();
select pg_temp.ok((select count(*) from activity_log where action in ('feedback.hidden', 'feedback.deleted')) = 2,
  'hiding and deleting comments are in the Activity Log');
select pg_temp.ok(exists (select 1 from due_feedback_requests(500) where event_id = pg_temp.id('past_event')) = false,
  'no feedback request once the person rated');
delete from event_feedback where event_id = pg_temp.id('past_event') and user_id = pg_temp.id('employee');
select pg_temp.ok(exists (select 1 from due_feedback_requests(500)
                           where event_id = pg_temp.id('past_event') and user_id = pg_temp.id('employee'))
              and not exists (select 1 from due_feedback_requests(500) where event_id = pg_temp.id('cancelled_event')),
  'feedback requests go to interested people of ended events, never for cancelled ones (CR-03.6.1)');
select pg_temp.as_user('super');
select pg_temp.ok(pg_temp.err('select * from due_feedback_requests(10)') like '%permission denied%',
  'feedback requests are server-only');

-- ═════ Phase 3: My Club dashboard (CR-04.1) ═════════════════════════════
select pg_temp.as_user('cpc_admin');
select pg_temp.ok((club_dashboard(pg_temp.id('cpc')) ->> 'drafts')::int >= 1
              and (club_dashboard(pg_temp.id('cpc')) ->> 'rating_count')::int = 1
              and club_dashboard(pg_temp.id('cpc')) -> 'event_ratings' ? pg_temp.id('past_event')::text
              and club_dashboard(pg_temp.id('cpc')) ? 'next_draft_deletion'
              and not (club_dashboard(pg_temp.id('cpc')) ? 'interested'),
  'the dashboard has upcoming, drafts, reports and the rating, and no Interested number (D-1.1-5)');
select pg_temp.ok(pg_temp.err(format('select club_dashboard(%L)', pg_temp.id('ai'))) like '%Only the organizer%',
  'another organizer''s dashboard is refused');

-- ═════ Phase 3: organizer messages (CR-04.4) ════════════════════════════
select pg_temp.as_user('cpc_admin');
select send_event_message(pg_temp.id('cpc_event'), 'Room changed to 702');
select send_event_message(pg_temp.id('cpc_event'), 'Bring your student ID');
select send_event_message(pg_temp.id('cpc_event'), 'Doors open at 9:30');
select pg_temp.ok(pg_temp.err(format('select send_event_message(%L, %L)', pg_temp.id('cpc_event'), 'Fourth'))
  like '%at most 3 messages%', 'a fourth message on the same day is refused (CR-04.4.4)');
select pg_temp.ok((select count(*) from event_messages where event_id = pg_temp.id('cpc_event')) = 3,
  'the event''s Admins see its messages');
select pg_temp.ok(pg_temp.err(format('select send_event_message(%L, %L)', pg_temp.id('cpc_draft'), 'Hello'))
  like '%published or postponed%', 'drafts get no messages');
select pg_temp.as_user('ai_admin');
select pg_temp.ok(pg_temp.err(format('select send_event_message(%L, %L)', pg_temp.id('cpc_event'), 'Hi'))
  like '%Only the organizer%', 'another organizer''s Admin cannot message');
select pg_temp.ok((select count(*) from event_messages) = 0, 'and cannot read the messages');
select pg_temp.as_user('student');
select pg_temp.ok((select count(*) from event_messages) = 0, 'Users cannot read the message list');
select pg_temp.as_admin_db();
select pg_temp.ok((select count(*) from activity_log where action = 'event.message') = 3, 'messages are in the Activity Log');

-- ═════ Phase 3: announcements (CR-05.3) ═════════════════════════════════
select pg_temp.as_user('cpc_admin');
select pg_temp.ok(pg_temp.err('select send_announcement(''Hello all'', ''Campus is closed tomorrow.'', null)')
  like '%Only Super Admins%', 'Admins cannot send announcements');
select pg_temp.as_user('super');
select pg_temp.ok(announcement_audience() = (select count(*) from profiles where status = 'active')
               or announcement_audience() > 0, '"This will notify all N people"');
select pg_temp.ok(pg_temp.err('select send_announcement(''Campus closed'', ''The campus is closed tomorrow.'', ''javascript:alert(1)'')')
  like '%safe web link%', 'announcement links follow the link rules');
select send_announcement('Campus closed tomorrow', 'The campus is closed tomorrow for maintenance.', 'https://daffodilvarsity.edu.bd');
select pg_temp.ok(pg_temp.err('select send_announcement(''Again'', ''A second one today.'', null)')
  like '%one announcement%', 'a second announcement on the same day is refused (CR-05.3.3)');
select pg_temp.as_user('student');
select pg_temp.ok((select count(*) from announcements) = 1, 'everyone signed in can read announcements');

-- ═════ Phase 3: Unpublish (CR-05.2) ═════════════════════════════════════
select pg_temp.as_admin_db();
insert into event_reports (event_id, reporter_id, reason, details)
select pg_temp.id('ai_event'), pg_temp.id('student'), 'false_information', 'Wrong date'
 where not exists (select 1 from event_reports where event_id = pg_temp.id('ai_event')
                      and reporter_id = pg_temp.id('student') and status = 'open');
insert into event_interests (event_id, user_id) values (pg_temp.id('ai_event'), pg_temp.id('student')) on conflict do nothing;
select pg_temp.as_user('ai_admin');
select pg_temp.ok(pg_temp.err(format('select unpublish_event(%L, %L)', pg_temp.id('ai_event'), 'Fix the date'))
  like '%Only Super Admins%', 'Admins cannot unpublish');
select pg_temp.as_user('super');
select pg_temp.ok(pg_temp.err(format('select unpublish_event(%L, %L)', pg_temp.id('ai_event'), 'x')) like '%3–300%',
  'Unpublish needs a reason of 3–300 characters');
select unpublish_event(pg_temp.id('ai_event'), 'Wrong date — please fix it');
select pg_temp.as_user('student');
select pg_temp.ok((select count(*) from feed_events where id = pg_temp.id('ai_event')) = 0,
  'an unpublished event disappears from the Feed at once (CR-05.2.2)');
select pg_temp.as_user('ai_admin');
select pg_temp.ok((select status::text from events where id = pg_temp.id('ai_event')) = 'draft'
              and (select unpublish_reason from events where id = pg_temp.id('ai_event')) like 'Wrong date%',
  'it is a draft with the reason for its Admins');
select pg_temp.ok((select status::text from my_organizer_reports() where event_id = pg_temp.id('ai_event') limit 1) = 'unpublished',
  'its open reports become "Unpublished"');
select publish_event(pg_temp.id('ai_event'));
select pg_temp.as_user('student');
select pg_temp.ok((select is_interested from feed_events where id = pg_temp.id('ai_event')),
  'publishing again brings back the Interested marks');
select pg_temp.as_admin_db();
select pg_temp.ok((select unpublished_at from events where id = pg_temp.id('ai_event')) is null
              and exists (select 1 from activity_log where action = 'event.unpublished'),
  'publishing again clears the note; the unpublish is in the Activity Log');

-- ═════ Phase 3: statistics and Overview (CR-05.1, CR-05.4) ══════════════
select pg_temp.as_user('cpc_admin');
select pg_temp.ok(pg_temp.err('select overview_trends()') like '%Only Super Admins%'
              and pg_temp.err('select needs_attention()') like '%Only Super Admins%'
              and pg_temp.err('select monthly_report(current_date)') like '%Only Super Admins%',
  'Admins get no Overview numbers or monthly report');
select pg_temp.as_user('super');
select pg_temp.ok(pg_temp.err('select * from stats_daily') like '%permission denied%', 'statistics tables are read only through functions');
select pg_temp.ok(jsonb_array_length(overview_trends() -> 'weeks') = 8, 'the chart has 8 weeks (CR-05.1.4)');
select pg_temp.ok((needs_attention() ->> 'drafts')::int >= 1 and needs_attention() ? 'starting_24h'
              and needs_attention() ? 'organizers_without_admin' and needs_attention() ? 'email_limit_reached',
  'Needs attention has its items');
select pg_temp.ok((monthly_report(dhaka_today()) -> 'totals' ->> 'messages')::int = 3
              and (monthly_report(dhaka_today()) -> 'totals' ->> 'announcements')::int = 1
              and (monthly_report(dhaka_today()) -> 'totals' ->> 'reports_unpublished')::int >= 1
              and monthly_report(dhaka_today())::text not ilike '%interested%',
  'the monthly report counts messages, announcements and report outcomes, and has no Interested total');
select pg_temp.as_admin_db();
delete from events where id = pg_temp.id('past_event');
select pg_temp.ok((select count(*) from event_feedback where event_id = pg_temp.id('past_event')) = 0
              and (select rating_count from stats_monthly_ratings where organizer_id = pg_temp.id('cpc')
                    order by month desc limit 1) >= 1,
  'after deletion no rating remains, but the month''s numbers for the organizer do (CR-03.6.3)');
select pg_temp.as_user('cpc_admin');
select pg_temp.ok((club_dashboard(pg_temp.id('cpc')) ->> 'rating_count')::int = 1,
  'the 30-day rating still counts the deleted event''s rating');

-- ═════ Phase 3: App settings (CR-05.5) and Activity Log (CR-05.6) ═══════
select pg_temp.as_user('cpc_admin');
select pg_temp.ok(pg_temp.err('select update_app_setting(''max_lead_days'', ''30''::jsonb)') like '%Only Super Admins%',
  'only Super Admins change App settings');
select pg_temp.as_user('super');
select pg_temp.ok(pg_temp.err('update app_config set value = ''30'' where key = ''max_lead_days''') like '%permission denied%',
  'nobody writes app_config directly');
select update_app_setting('max_lead_days', '30'::jsonb);
select pg_temp.ok(config_int('max_lead_days', 60) = 30, 'a Super Admin sets max_lead_days to 30');
select pg_temp.ok(pg_temp.err('select update_app_setting(''max_lead_days'', ''70''::jsonb)') like '%outside the allowed range%'
              and pg_temp.err('select update_app_setting(''max_lead_days'', ''10''::jsonb)') like '%outside the allowed range%',
  '… but not to 70 or 10');
select pg_temp.ok(pg_temp.err('select update_app_setting(''max_photo_mb'', ''21''::jsonb)') like '%outside%'
              and pg_temp.err('select update_app_setting(''max_photo_mb'', ''20''::jsonb)') = ''
              and pg_temp.err('select update_app_setting(''email_daily_budget'', ''251''::jsonb)') like '%outside%'
              and pg_temp.err(format('select update_app_setting(''support_reply_text'', %L::jsonb)', to_jsonb(repeat('x', 61)))) like '%3–60%',
  'the ranges of CR-05.5 hold (photo size 5–20 MB, email budget 0–250, reply text ≤ 60)');
select pg_temp.ok(pg_temp.err('select update_app_setting(''min_app_version'', ''"1.1.0"''::jsonb)') like '%Original Super Admin%',
  'only the Original Super Admin changes the minimum version (CR-05.5.3)');
select pg_temp.ok(pg_temp.err('select update_app_setting(''apk_url'', ''"https://example.com/diu-pulse.apk"''::jsonb)') like '%diu-pulse-releases%'
              and pg_temp.err('select update_app_setting(''apk_url'', ''"https://github.com/someone/else/releases/download/v1/x.apk"''::jsonb)') like '%diu-pulse-releases%'
              and pg_temp.err('select update_app_setting(''apk_url'', ''"https://github.com/Redwan-Hossain-Hridoy/diu-pulse-releases/releases/download/v1.1.1/diu-pulse-1.1.1.apk"''::jsonb)') = '',
  'APK links outside the release repository are refused (CR-25.5.2)');
select pg_temp.ok(pg_temp.err('select update_app_setting(''apk_sha256'', ''"abc"''::jsonb)') like '%64 characters%',
  'the SHA-256 must have 64 hex characters');
select pg_temp.ok(pg_temp.err('select update_app_setting(''latest_app_notes'', to_jsonb(E''1\n2\n3\n4\n5\n6''::text))') like '%5 lines%',
  'release notes have at most 5 lines');
select pg_temp.ok(pg_temp.err('select update_app_setting(''service_key'', ''"x"''::jsonb)') like '%can''t be changed%',
  'unknown settings are refused');
select pg_temp.ok((select details ->> 'old' from activity_log where action = 'settings.changed' and target_label = 'max_lead_days'
                    order by id desc limit 1) = '60',
  'each change is logged with the old and new value (CR-05.5.4)');
select pg_temp.ok((select count(*) from activity_log_search('reports', null, null, null, null, null, 200)
                    where activity_type_of(action) <> 'reports') = 0
              and (select count(*) from activity_log_search('settings', null, null, null, 'max_lead', null, 50)) >= 1,
  'Activity Log filters by type and text (CR-05.6.1)');
select log_activity_export(3, '{"type":"settings"}'::jsonb);
select pg_temp.ok(exists (select 1 from activity_log where action = 'activity_log.exported'), 'the export is logged (CR-05.6.2)');
select pg_temp.as_user('cpc_admin');
select pg_temp.ok(pg_temp.err('select * from activity_log_search()') like '%Only Super Admins%', 'Admins cannot search the log');

-- ═════ Phase 3: storage rules for covers and logos (CR-27.6) ════════════
select pg_temp.as_admin_db();
insert into storage.objects (bucket_id, name, metadata) values
  ('event-photos', pg_temp.id('cpc') || '/' || pg_temp.id('cpc_event') || '/cover_ok.webp', '{"size": 60000, "mimetype": "image/webp"}'),
  ('event-photos', pg_temp.id('cpc') || '/' || pg_temp.id('cpc_event') || '/cover_big.webp', '{"size": 300000, "mimetype": "image/webp"}'),
  ('event-photos', pg_temp.id('cpc') || '/' || pg_temp.id('cpc_event') || '/cover.png', '{"size": 50000, "mimetype": "image/png"}'),
  ('event-photos', pg_temp.id('cpc') || '/logo/ok.webp', '{"size": 150000, "mimetype": "image/webp"}'),
  ('event-photos', pg_temp.id('cpc') || '/logo/big.webp', '{"size": 250000, "mimetype": "image/webp"}');
select pg_temp.as_user('cpc_admin');
select pg_temp.ok(pg_temp.err(format('update events set video_url = %L, video_cover_source = %L, video_cover_path = %L where id = %L',
  'https://youtu.be/dQw4w9WgXcQ', 'picked', pg_temp.id('cpc') || '/' || pg_temp.id('cpc_event') || '/cover_ok.webp', pg_temp.id('cpc_event'))) = '',
  'a WebP cover of 60 KB is accepted');
select pg_temp.ok(pg_temp.err(format('update events set video_cover_path = %L where id = %L',
  pg_temp.id('cpc') || '/' || pg_temp.id('cpc_event') || '/cover_big.webp', pg_temp.id('cpc_event'))) like '%at most 100 KB%'
              and pg_temp.err(format('update events set video_cover_path = %L where id = %L',
  pg_temp.id('cpc') || '/' || pg_temp.id('cpc_event') || '/cover.png', pg_temp.id('cpc_event'))) like '%WebP or JPEG%',
  'covers over 100 KB or of another type are refused (CR-27.6.1)');
select pg_temp.ok(pg_temp.err(format('update events set video_cover_path = %L where id = %L',
  pg_temp.id('ai') || '/x/cover.webp', pg_temp.id('cpc_event'))) like '%organizer''s folder%',
  'a cover from another organizer''s folder is refused');
select pg_temp.as_admin_db();
select pg_temp.ok(pg_temp.err(format('update organizers set logo_path = %L where id = %L',
  pg_temp.id('cpc') || '/logo/big.webp', pg_temp.id('cpc'))) like '%at most 200 KB%'
              and pg_temp.err(format('update organizers set logo_path = %L where id = %L',
  pg_temp.id('cpc') || '/logo/ok.webp', pg_temp.id('cpc'))) = '',
  'logos must be WebP or JPEG of at most 200 KB');

-- ═════ Phase 3: CR-27.10 summary checks ═════════════════════════════════
select pg_temp.as_user('cpc_admin');
select pg_temp.ok((select count(*) from event_interests) = 0
              and not exists (select 1 from pg_proc p where p.proname in ('club_dashboard', 'needs_attention', 'monthly_report')
                                and pg_get_functiondef(p.oid) ilike '%event_interests%'),
  'nobody can read who is interested, and no Phase 3 number counts Interested marks (D-1.1-5)');
select pg_temp.as_admin_db();
set local role anon;
select pg_temp.ok(pg_temp.err('select * from events') like '%permission denied%', 'signed-out visitors cannot read events');
select pg_temp.ok((select count(*) from app_config) > 0, 'signed-out visitors can read app_config (version check)');
reset role;

do $$ begin raise notice 'ALL SECURITY TESTS PASSED (% checks)', (select n from _passed); end $$;
select 'ALL SECURITY TESTS PASSED (' || n || ' checks)' as result from _passed;
rollback;
