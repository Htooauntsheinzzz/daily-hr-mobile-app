-- Presentation mode: check in and check out at any time, anywhere in the
-- Rangsit area (not only on the Rangsit University campus).
-- Run PART 1 before the presentation and PART 2 afterwards.
-- No app change is needed: the app follows these settings.

-- ===========================================================================
-- PART 1 — turn presentation mode on
-- ===========================================================================

-- 1. Allow check-in and check-out all day. The original rule required the
--    check-out window to start after check-in closes, so remove it first.
alter table public.workplaces drop constraint if exists workplaces_hours_check;
update public.workplaces
   set check_in_from = '00:00', check_in_until = '23:59',
       check_out_from = '00:00', check_out_until = '23:59';

-- 2. Accept the whole Rangsit area: centre on Rangsit (13.9833, 100.6167)
--    with a 5 km radius. That covers Rangsit town and the university campus
--    (about 3.6 km from the centre). 5 km is the largest radius allowed.
update public.workplaces
   set name = 'Rangsit area', latitude = 13.9833, longitude = 100.6167,
       radius_m = 5000
 where name = 'Rangsit University';

-- 3. Only one check-in per day is allowed. To check in again during the
--    demo, run this to clear today's check-ins first:
-- delete from public.shifts
--  where work_date = (now() at time zone 'Asia/Bangkok')::date;

-- ===========================================================================
-- PART 2 — after the presentation, put the real rules back
-- ===========================================================================
-- update public.workplaces
--    set name = 'Rangsit University', latitude = 13.9648750,
--        longitude = 100.5864611, radius_m = 500,
--        check_in_from = '09:00', check_in_until = '09:30',
--        check_out_from = '18:00', check_out_until = '20:00'
--  where name = 'Rangsit area';
-- alter table public.workplaces add constraint workplaces_hours_check check (
--   check_in_from < check_in_until
--   and check_in_until <= check_out_from
--   and check_out_from < check_out_until);
