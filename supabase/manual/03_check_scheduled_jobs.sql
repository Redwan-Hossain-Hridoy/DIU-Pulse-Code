-- ════════════════════════════════════════════════════════════════════════
-- DIU Pulse · Stage 10 · Look at the scheduled jobs (read-only, safe anytime)
-- Dashboard → SQL Editor → paste → Run. Run each block separately if you like.
-- ════════════════════════════════════════════════════════════════════════

-- 1. The jobs and their schedules (times are UTC; Dhaka = UTC+6). Six in 1.1:
--    cleanup-events, nightly-purge, purge-cron-history, purge-statistics,
--    reminders, send-emails (the 1.0 daily admin summary is removed).
select jobid, jobname, schedule, active from cron.job order by jobname;

-- 2. The last 20 runs: "succeeded" means the job queued its call.
select j.jobname, d.status, d.start_time, d.return_message
  from cron.job_run_details d join cron.job j using (jobid)
 order by d.start_time desc limit 20;

-- 3. What the Edge Functions answered (kept about 6 hours by pg_net).
select created, status_code, left(content::text, 300) as answer
  from net._http_response order by created desc limit 20;
