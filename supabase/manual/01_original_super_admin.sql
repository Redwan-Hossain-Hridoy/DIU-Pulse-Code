-- ════════════════════════════════════════════════════════════════════════
-- DIU Pulse · One-time step: create the Original Super Admin's profile
-- (backend spec 4.11, v2.0 B9). Run once in EACH project (dev and prod).
--
-- BEFORE running this file:
--   Dashboard → Authentication → Users → Add user → Create new user
--     Email:    mdredwan717@gmail.com
--     Password: (your own strong password – never share it)
--     Auto Confirm User: ON  → Create user
--
-- THEN: SQL Editor → paste this file → Run. It prints the new profile.
-- The first sign-in (Admin Portal) asks you to accept the Terms once.
-- ════════════════════════════════════════════════════════════════════════

insert into public.profiles (id, role, person_type, full_name, email, mobile,
                             department_id, id_number, is_original_super_admin)
select u.id, 'super_admin', 'student', 'Md. Redwan Hossain', lower(u.email), '01822998878',
       (select id from public.departments where name = 'Computer Science & Engineering'),
       '0242310005101727', true
  from auth.users u
 where lower(u.email) = 'mdredwan717@gmail.com'
on conflict (id) do update
  set role = 'super_admin', is_original_super_admin = true;

insert into public.activity_log (actor_name, action, target_type, target_id, target_label)
select 'System', 'original.seeded', 'profile', id, full_name
  from public.profiles where is_original_super_admin;

select id, full_name, email, role, is_original_super_admin from public.profiles
 where is_original_super_admin;
