-- ════════════════════════════════════════════════════════════════════════
-- DIU Pulse · Migration 1 · Types and tables (backend spec 5.1–5.3)
-- Apply with:  supabase db push   (see docs/STAGE_2_DATABASE.md)
-- ════════════════════════════════════════════════════════════════════════

create extension if not exists pgcrypto with schema extensions;

-- ── 5.2 Enumerated types ────────────────────────────────────────────────
create type public.user_role      as enum ('user', 'admin', 'super_admin');
create type public.person_type    as enum ('student', 'employee');
create type public.account_status as enum ('active', 'suspended');
create type public.organizer_type as enum ('club', 'institute');
create type public.event_status   as enum ('draft', 'published', 'cancelled', 'postponed');
create type public.report_reason  as enum ('false_information', 'inappropriate', 'spam', 'harmful_link', 'other');
create type public.report_status  as enum ('open', 'dismissed', 'actioned');
create type public.audience_type  as enum ('user', 'organizer_followers', 'category_followers',
                                           'everyone', 'organizer_admins', 'super_admins');
create type public.notif_frequency as enum ('all', 'important', 'minimal');
create type public.notif_type as enum (
  'new_event', 'event_updated', 'event_cancelled', 'event_postponed',
  'going_reminder', 'going_summary', 'coadmin_change', 'new_report',
  'account_change', 'admin_change', 'general'
);

-- ── Configuration and allow-lists ───────────────────────────────────────
create table public.app_config (
  key        text primary key,
  value      jsonb not null,
  updated_at timestamptz not null default now()
);
comment on table public.app_config is 'terms_version, privacy_version, min_app_version and rule values; changed by migration only';

create table public.allowed_email_domains (
  domain text primary key check (domain = lower(domain) and domain !~ '\s')
);

create table public.email_exceptions (
  email text primary key check (email = lower(email)),
  note  text
);

-- ── Reference lists (B10) ───────────────────────────────────────────────
create table public.departments (
  id         uuid primary key default gen_random_uuid(),
  name       text not null check (char_length(btrim(name)) between 2 and 100),
  sort_order int  not null default 0,
  created_at timestamptz not null default now()
);
create unique index departments_name_key on public.departments (lower(name));

-- ── People ──────────────────────────────────────────────────────────────
create table public.profiles (
  id                      uuid primary key references auth.users (id) on delete cascade,
  role                    public.user_role      not null default 'user',
  person_type             public.person_type    not null,
  full_name               text not null check (char_length(btrim(full_name)) between 3 and 80),
  email                   text not null check (email = lower(email) and position('@' in email) > 1),
  mobile                  text not null check (mobile ~ '^01[0-9]{9}$'),
  department_id           uuid references public.departments (id) on delete restrict,
  office_or_department    text check (office_or_department is null
                                      or char_length(btrim(office_or_department)) between 2 and 120),
  id_number               text not null check (char_length(id_number) between 4 and 20
                                               and id_number ~ '^[A-Za-z0-9]+(-[A-Za-z0-9]+)*$'),
  designation             text check (designation is null or char_length(btrim(designation)) between 2 and 80),
  status                  public.account_status not null default 'active',
  is_original_super_admin boolean not null default false,
  created_at              timestamptz not null default now(),
  updated_at              timestamptz not null default now(),
  -- R2.4 / R2.5: students pick a department and use digit IDs;
  -- employees type their office and designation and may use letters.
  constraint profiles_student_department check (person_type <> 'student' or department_id is not null),
  constraint profiles_student_id_digits  check (person_type <> 'student' or id_number ~ '^[0-9]+(-[0-9]+)*$'),
  constraint profiles_employee_office    check (person_type <> 'employee'
                                                or (office_or_department is not null and designation is not null)),
  constraint profiles_original_is_super  check (not is_original_super_admin or role = 'super_admin')
);
create unique index profiles_email_key on public.profiles (email);
-- R2.3: one DIU ID belongs to one account (the Original Super Admin is the only exception).
create unique index profiles_id_number_key on public.profiles (lower(id_number)) where not is_original_super_admin;
-- Only one Original Super Admin can exist.
create unique index profiles_one_original on public.profiles (is_original_super_admin) where is_original_super_admin;
create index profiles_role_idx on public.profiles (role);

-- ── Organizers and categories (B3) ──────────────────────────────────────
create table public.organizers (
  id         uuid primary key default gen_random_uuid(),
  name       text not null check (char_length(btrim(name)) between 2 and 100),
  type       public.organizer_type not null,
  is_active  boolean not null default true,
  created_by uuid references public.profiles (id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create unique index organizers_name_key on public.organizers (lower(name));

create table public.categories (
  id         uuid primary key default gen_random_uuid(),
  name       text not null check (char_length(btrim(name)) between 2 and 60),
  is_system  boolean not null default false,  -- "Others" cannot be deleted
  sort_order int not null default 100,
  created_by uuid references public.profiles (id) on delete set null,
  created_at timestamptz not null default now()
);
create unique index categories_name_key on public.categories (lower(name));

-- R3.4: one organizer per admin, several admins per organizer.
create table public.organizer_admins (
  admin_id     uuid primary key references public.profiles (id) on delete cascade,
  organizer_id uuid not null references public.organizers (id) on delete cascade,
  assigned_by  uuid references public.profiles (id) on delete set null,
  assigned_at  timestamptz not null default now()
);
create index organizer_admins_org_idx on public.organizer_admins (organizer_id);

-- ── Events (B4) ─────────────────────────────────────────────────────────
create table public.events (
  id               uuid primary key default gen_random_uuid(),
  organizer_id     uuid not null references public.organizers (id) on delete restrict,
  category_id      uuid not null references public.categories (id) on delete restrict,
  title            text not null check (char_length(title) <= 120),
  description_md   text not null default '' check (char_length(description_md) <= 3000),
  venue            text not null default '' check (char_length(venue) <= 150),
  starts_at        timestamptz not null,
  ends_at          timestamptz,
  delete_after     timestamptz not null,           -- coalesce(ends_at, starts_at) + 24 h (trigger)
  status           public.event_status not null default 'draft',
  status_note      text check (status_note is null or char_length(status_note) <= 300),
  video_url        text check (video_url is null or char_length(video_url) <= 500),
  registration_url text check (registration_url is null or (char_length(registration_url) <= 500
                                                             and registration_url ~ '^https://[^\s]+$')),
  going_count      integer not null default 0 check (going_count >= 0),
  saved_count      integer not null default 0 check (saved_count >= 0),
  created_by       uuid references public.profiles (id) on delete set null,
  updated_by       uuid references public.profiles (id) on delete set null,
  published_at     timestamptz,
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now(),
  constraint events_end_after_start check (ends_at is null or ends_at >= starts_at),
  constraint events_max_duration    check (ends_at is null or ends_at <= starts_at + interval '7 days')
);
create index events_status_start_idx on public.events (status, starts_at);
create index events_org_status_idx   on public.events (organizer_id, status);
create index events_category_idx     on public.events (category_id);
create index events_delete_after_idx on public.events (delete_after);

create table public.event_photos (
  id         uuid primary key default gen_random_uuid(),
  event_id   uuid not null references public.events (id) on delete cascade,
  full_path  text not null,
  thumb_path text not null,
  width      int,
  height     int,
  bytes      int,
  sort_order smallint not null default 0 check (sort_order between 0 and 2),
  created_at timestamptz not null default now()
);
create index event_photos_event_idx on public.event_photos (event_id, sort_order);

create table public.event_going (
  event_id   uuid not null references public.events (id) on delete cascade,
  user_id    uuid not null references public.profiles (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (event_id, user_id)
);
create index event_going_user_idx on public.event_going (user_id);

create table public.event_saves (
  event_id   uuid not null references public.events (id) on delete cascade,
  user_id    uuid not null references public.profiles (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (event_id, user_id)
);
create index event_saves_user_idx on public.event_saves (user_id);

create table public.event_reports (
  id          uuid primary key default gen_random_uuid(),
  event_id    uuid not null references public.events (id) on delete cascade,
  reporter_id uuid references public.profiles (id) on delete set null,
  reason      public.report_reason not null,
  details     text check (details is null or char_length(details) <= 500),
  status      public.report_status not null default 'open',
  reviewed_by uuid references public.profiles (id) on delete set null,
  reviewed_at timestamptz,
  created_at  timestamptz not null default now()
);
-- One open report per person per event.
create unique index event_reports_one_open on public.event_reports (event_id, reporter_id) where status = 'open';
create index event_reports_status_idx on public.event_reports (status, created_at desc);

-- ── Notifications (spec 9) ──────────────────────────────────────────────
create table public.notifications (
  id           uuid primary key default gen_random_uuid(),
  type         public.notif_type not null,
  audience     public.audience_type not null,
  target_user  uuid references public.profiles (id) on delete cascade,   -- audience = user
  organizer_id uuid references public.organizers (id) on delete cascade, -- followers / organizer_admins
  category_id  uuid references public.categories (id) on delete cascade, -- category followers
  event_id     uuid references public.events (id) on delete cascade,
  title        text not null check (char_length(title) <= 200),
  body         text not null default '' check (char_length(body) <= 1000),
  data         jsonb not null default '{}'::jsonb,
  created_at   timestamptz not null default now(),
  constraint notifications_user_target check (audience <> 'user' or target_user is not null)
);
create index notifications_audience_idx on public.notifications (audience, target_user, created_at desc);
create index notifications_org_idx      on public.notifications (organizer_id, created_at desc);
create index notifications_created_idx  on public.notifications (created_at desc);
create index notifications_event_idx    on public.notifications (event_id);

create table public.notification_reads (
  notification_id uuid not null references public.notifications (id) on delete cascade,
  user_id         uuid not null references public.profiles (id) on delete cascade,
  read_at         timestamptz not null default now(),
  primary key (notification_id, user_id)
);
create index notification_reads_user_idx on public.notification_reads (user_id);

-- Defaults follow the Build Request Form B3.
create table public.notification_preferences (
  user_id                uuid primary key references public.profiles (id) on delete cascade,
  master                 boolean not null default true,
  new_events             boolean not null default true,
  updates                boolean not null default true,
  cancellations          boolean not null default true,
  reminder_1d            boolean not null default true,
  reminder_1h            boolean not null default true,
  frequency              public.notif_frequency not null default 'all',
  quiet_enabled          boolean not null default true,
  quiet_start            time not null default '23:00',
  quiet_end              time not null default '07:00',
  notif_vibration        boolean not null default true,
  touch_haptics          boolean not null default true,
  admin_going_summary    boolean not null default true,   -- admins (B5)
  admin_coadmin_changes  boolean not null default true,   -- admins
  super_new_reports      boolean not null default true,   -- super admins
  super_admin_changes    boolean not null default true,   -- super admins
  updated_at             timestamptz not null default now()
);

create table public.followed_organizers (
  user_id      uuid not null references public.profiles (id) on delete cascade,
  organizer_id uuid not null references public.organizers (id) on delete cascade,
  created_at   timestamptz not null default now(),
  primary key (user_id, organizer_id)
);
create index followed_organizers_org_idx on public.followed_organizers (organizer_id);

create table public.followed_categories (
  user_id     uuid not null references public.profiles (id) on delete cascade,
  category_id uuid not null references public.categories (id) on delete cascade,
  created_at  timestamptz not null default now(),
  primary key (user_id, category_id)
);
create index followed_categories_cat_idx on public.followed_categories (category_id);

create table public.device_tokens (
  token        text primary key check (char_length(token) between 20 and 4096),
  user_id      uuid not null references public.profiles (id) on delete cascade,
  platform     text not null default 'android' check (platform in ('android', 'ios')),
  app_version  text,
  last_seen_at timestamptz not null default now(),
  created_at   timestamptz not null default now()
);
create index device_tokens_user_idx on public.device_tokens (user_id);

create table public.reminders_sent (
  event_id uuid not null references public.events (id) on delete cascade,
  user_id  uuid not null references public.profiles (id) on delete cascade,
  kind     text not null check (kind in ('1d', '1h')),
  sent_at  timestamptz not null default now(),
  primary key (event_id, user_id, kind)
);

-- ── Consent and audit ───────────────────────────────────────────────────
create table public.consent_records (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references public.profiles (id) on delete cascade,
  document    text not null check (document in ('terms', 'privacy')),
  version     text not null check (char_length(version) <= 20),
  accepted_at timestamptz not null default now()
);
create index consent_records_user_idx on public.consent_records (user_id, document, accepted_at desc);

create table public.activity_log (
  id           bigint generated always as identity primary key,
  actor_id     uuid references public.profiles (id) on delete set null,
  actor_name   text,
  action       text not null,
  target_type  text,
  target_id    uuid,
  target_label text,
  details      jsonb not null default '{}'::jsonb,
  created_at   timestamptz not null default now()
);
create index activity_log_created_idx on public.activity_log (created_at desc);

-- Row Level Security is switched on for every table here; the access rules
-- themselves are added in migration 4 (Stage 3). A table without policies
-- is closed to the app.
alter table public.app_config               enable row level security;
alter table public.allowed_email_domains    enable row level security;
alter table public.email_exceptions         enable row level security;
alter table public.departments              enable row level security;
alter table public.profiles                 enable row level security;
alter table public.organizers               enable row level security;
alter table public.categories               enable row level security;
alter table public.organizer_admins         enable row level security;
alter table public.events                   enable row level security;
alter table public.event_photos             enable row level security;
alter table public.event_going              enable row level security;
alter table public.event_saves              enable row level security;
alter table public.event_reports            enable row level security;
alter table public.notifications            enable row level security;
alter table public.notification_reads       enable row level security;
alter table public.notification_preferences enable row level security;
alter table public.followed_organizers      enable row level security;
alter table public.followed_categories      enable row level security;
alter table public.device_tokens            enable row level security;
alter table public.reminders_sent           enable row level security;
alter table public.consent_records          enable row level security;
alter table public.activity_log             enable row level security;
