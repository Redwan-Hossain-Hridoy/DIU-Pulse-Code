-- DIU Pulse 1.1 · report_status values, split out of 20261201000900_reports.sql.
-- PostgreSQL cannot use a newly added enum value in the same transaction
-- (SQLSTATE 55P04), so these run in their own migration first.

do $$
begin
  if exists (select 1 from pg_enum e join pg_type t on t.oid = e.enumtypid
              where t.typname = 'report_status' and e.enumlabel = 'actioned') then
    alter type public.report_status rename value 'actioned' to 'closed';
  end if;
end $$;
alter type public.report_status add value if not exists 'organizer_fixed';
alter type public.report_status add value if not exists 'unpublished';
