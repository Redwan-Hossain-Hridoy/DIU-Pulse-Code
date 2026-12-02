-- ════════════════════════════════════════════════════════════════════════
-- DIU Pulse 1.1 · Migration 29 · Legal versions 1.1 (B16; your decision P1-1)
--
-- The Privacy Policy and the Terms & Conditions were updated during the
-- three phases (assets/legal and the legal website). Raising both versions
-- once asks everyone to accept the new texts at their next sign-in
-- (CR-05.5.2). Run last, after the legal website shows version 1.1.
-- ════════════════════════════════════════════════════════════════════════

update public.app_config set value = '"1.1"'::jsonb where key in ('terms_version', 'privacy_version');
