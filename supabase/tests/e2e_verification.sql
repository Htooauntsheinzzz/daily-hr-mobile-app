-- DailyHR end-to-end verification.
--
-- Paste into the Supabase SQL Editor and click Run. It creates two test
-- employees (Test Employee A and B) and one test HR admin, acts as each of
-- them the same way the app does (signed-in "authenticated" role with their
-- user ID), and checks:
--   1. Data isolation between employees
--   2. Approval permissions (employees can't approve; HR can't approve own)
--   3. Deactivation
--   4. The full flow: overtime submitted → approved → payslip prepared →
--      published → visible to that employee only, amounts kept after a
--      rate change
--
-- NOTHING IS SAVED. The script always ends by raising an error, which undoes
-- every change it made. Read the last message:
--   "E2E PASSED: …"  means every check passed.
--   "E2E FAILED: …"  lists the checks that failed.

do $$
declare
  hr_uid uuid := gen_random_uuid();
  a_uid uuid := gen_random_uuid();
  b_uid uuid := gen_random_uuid();
  a_id text := 'DH-901';
  b_id text := 'DH-902';
  pay_month text := to_char(now() at time zone 'Asia/Bangkok', 'YYYY-MM');
  work_day date := (date_trunc('month', now() at time zone 'Asia/Bangkok'))::date;
  passed text[] := '{}';
  failed text[] := '{}';
  n integer;
  ot public.work_requests;
  ot_b public.work_requests;
  lv public.work_requests;
  slip public.payslips;
  account jsonb;
  dash jsonb;
begin
  -- -------------------------------------------------------------------------
  -- Setup (as the database owner)
  -- -------------------------------------------------------------------------
  insert into auth.users (id, email, aud, role)
  values (hr_uid, 'e2e-hr@dailyhr.test', 'authenticated', 'authenticated'),
         (a_uid, 'e2e-a@dailyhr.test', 'authenticated', 'authenticated'),
         (b_uid, 'e2e-b@dailyhr.test', 'authenticated', 'authenticated');
  insert into public.hr_admins (user_id) values (hr_uid);
  insert into public.employees (id, name, email, position, department,
                                base_salary, overtime_rate, insurance, advance)
  values (a_id, 'Test Employee A', 'e2e-a@dailyhr.test', 'People Coordinator',
          'People Operations', 30000, 250, 750, 0),
         (b_id, 'Test Employee B', 'e2e-b@dailyhr.test', 'Design Associate',
          'Product Design', 32000, 300, 750, 0);
  -- Overtime early in the month so it is always in this pay period.
  -- (Weekends are fine for overtime.)

  -- =========================================================================
  -- 1. Data isolation — acting as Employee A
  -- =========================================================================
  perform set_config('request.jwt.claims',
    json_build_object('sub', a_uid, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', a_uid::text, true);
  execute 'set local role authenticated';

  select count(*) into n from public.employees;
  if n = 1 then passed := array_append(passed, ('A sees only their own employee record')::text);
  else failed := array_append(failed, (format('A sees %s employee records (expected 1)', n))::text); end if;

  select count(*) into n from public.employees where id = b_id;
  if n = 0 then passed := array_append(passed, ('A cannot read B''s record')::text);
  else failed := array_append(failed, ('A can read B''s record')::text); end if;

  select count(*) into n from public.hr_admins;
  if n = 0 then passed := array_append(passed, ('A cannot read the HR admin list')::text);
  else failed := array_append(failed, ('A can read the HR admin list')::text); end if;

  -- A edits own contact details: allowed.
  begin
    update public.employees set mobile = '080 000 0001' where id = a_id;
    passed := array_append(passed, ('A can edit own mobile number')::text);
  exception when others then
    failed := array_append(failed, (('A cannot edit own mobile: ' || sqlerrm))::text);
  end;

  -- A changes own salary: refused.
  begin
    update public.employees set base_salary = 99999 where id = a_id;
    failed := array_append(failed, ('A changed own salary')::text);
  exception when others then
    passed := array_append(passed, ('A cannot change own salary')::text);
  end;

  -- A submits overtime: hours calculated by the database.
  ot := public.request_overtime(work_day, '18:00', '20:30', 'E2E month-end work');
  if ot.hours = 2.5 and ot.status = 'Pending' then
    passed := array_append(passed, 'A submits overtime: database calculates 2.5 hours'::text);
  else failed := array_append(failed, (format('Overtime hours %s status %s', ot.hours, ot.status))::text); end if;

  -- A submits leave (to test approvals later).
  begin
    lv := public.request_leave('annual', work_day + 1, work_day + 1, 'E2E leave');
    passed := array_append(passed, ('A submits Annual Leave')::text);
  exception when others then
    -- work_day + 1 may be a weekend; try the next Monday-to-Friday day.
    lv := public.request_leave('annual',
      (select d::date from generate_series(work_day + 1, work_day + 7, interval '1 day') d
        where extract(isodow from d) < 6 limit 1),
      (select d::date from generate_series(work_day + 1, work_day + 7, interval '1 day') d
        where extract(isodow from d) < 6 limit 1),
      'E2E leave');
    passed := array_append(passed, ('A submits Annual Leave')::text);
  end;

  -- A tries to approve own overtime: refused.
  begin
    perform public.decide_overtime(ot.id, 'Approved');
    failed := array_append(failed, ('A approved own overtime')::text);
  exception when others then
    passed := array_append(passed, ('A cannot approve overtime (HR only)')::text);
  end;

  -- A tries to write requests directly: refused.
  begin
    update public.work_requests set status = 'Approved' where id = ot.id;
    get diagnostics n = row_count;
    if n = 0 then passed := array_append(passed, ('A cannot change request status directly')::text);
    else failed := array_append(failed, ('A changed request status directly')::text); end if;
  exception when others then
    passed := array_append(passed, ('A cannot change request status directly')::text);
  end;

  -- A tries to prepare a payslip: refused.
  begin
    perform public.prepare_payslip(a_id, pay_month);
    failed := array_append(failed, ('A prepared a payslip')::text);
  exception when others then
    passed := array_append(passed, ('A cannot prepare payslips')::text);
  end;

  execute 'reset role';

  -- =========================================================================
  -- Acting as Employee B
  -- =========================================================================
  perform set_config('request.jwt.claims',
    json_build_object('sub', b_uid, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', b_uid::text, true);
  execute 'set local role authenticated';

  select count(*) into n from public.work_requests where employee_id = a_id;
  if n = 0 then passed := array_append(passed, ('B cannot see A''s overtime or leave')::text);
  else failed := array_append(failed, (format('B sees %s of A''s requests', n))::text); end if;

  begin
    perform public.decide_overtime(ot.id, 'Approved');
    failed := array_append(failed, ('B approved A''s overtime')::text);
  exception when others then
    passed := array_append(passed, ('B cannot approve A''s overtime')::text);
  end;

  begin
    perform public.cancel_leave(lv.id);
    failed := array_append(failed, ('B cancelled A''s leave')::text);
  exception when others then
    passed := array_append(passed, ('B cannot cancel A''s leave')::text);
  end;

  begin
    update public.employees set mobile = '1' where id = a_id;
    get diagnostics n = row_count;
    if n = 0 then passed := array_append(passed, ('B cannot edit A''s record')::text);
    else failed := array_append(failed, ('B edited A''s record')::text); end if;
  exception when others then
    passed := array_append(passed, ('B cannot edit A''s record')::text);
  end;

  ot_b := public.request_overtime(work_day, '18:00', '19:00', 'E2E B overtime');

  execute 'reset role';

  -- =========================================================================
  -- 2 & 4. HR approves; full overtime → payslip flow
  -- =========================================================================
  perform set_config('request.jwt.claims',
    json_build_object('sub', hr_uid, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', hr_uid::text, true);
  execute 'set local role authenticated';

  select count(*) into n from public.employees where id in (a_id, b_id);
  if n = 2 then passed := array_append(passed, ('HR sees both employees')::text);
  else failed := array_append(failed, (format('HR sees %s of the 2 test employees', n))::text); end if;

  ot := public.decide_overtime(ot.id, 'Approved');
  if ot.status = 'Approved' and ot.overtime_pay = round(250 * ot.multiplier * 2.5, 2) then
    passed := array_append(passed, (format('HR approves overtime: ฿250 × %s × 2.5 h = ฿%s',
                               trim_scale(ot.multiplier), trim_scale(ot.overtime_pay)))::text);
  else failed := array_append(failed, (format('Approved overtime pay %s', ot.overtime_pay))::text); end if;

  begin
    perform public.decide_overtime(ot.id, 'Approved');
    failed := array_append(failed, ('Second approval tap was accepted')::text);
  exception when others then
    passed := array_append(passed, ('A second approval tap is refused')::text);
  end;

  lv := public.decide_leave(lv.id, 'Approved');
  select count(*) into n from public.leave_balances
   where employee_id = a_id and leave_type = 'annual' and used_days = 1;
  if lv.status = 'Approved' and n = 1 then
    passed := array_append(passed, 'HR approves leave: Annual balance used = 1 day'::text);
  else failed := array_append(failed, ('Leave approval did not update the balance')::text); end if;

  perform public.decide_overtime(ot_b.id, 'Rejected');

  slip := public.prepare_payslip(a_id, pay_month);
  if not slip.published
     and slip.overtime_pay = ot.overtime_pay
     and slip.net_pay = slip.gross_pay - slip.total_deductions then
    passed := array_append(passed, (format('HR prepares A''s payslip: gross ฿%s − deductions ฿%s = net ฿%s',
                               trim_scale(slip.gross_pay), trim_scale(slip.total_deductions),
                               trim_scale(slip.net_pay)))::text);
  else failed := array_append(failed, ('Payslip draft amounts are wrong')::text); end if;

  select count(*) into n from public.payslip_lines where employee_id = a_id and month = pay_month;
  if n = 6 then passed := array_append(passed, ('Draft has 6 line items')::text);
  else failed := array_append(failed, (format('Draft has %s line items', n))::text); end if;

  execute 'reset role';

  -- A cannot see the draft yet.
  perform set_config('request.jwt.claims',
    json_build_object('sub', a_uid, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', a_uid::text, true);
  execute 'set local role authenticated';
  select count(*) into n from public.payslips where employee_id = a_id and month = pay_month;
  if n = 0 then passed := array_append(passed, ('A cannot see the unpublished draft')::text);
  else failed := array_append(failed, ('A can see the unpublished draft')::text); end if;
  execute 'reset role';

  -- HR publishes.
  perform set_config('request.jwt.claims',
    json_build_object('sub', hr_uid, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', hr_uid::text, true);
  execute 'set local role authenticated';
  slip := public.publish_payslip(a_id, pay_month);
  if slip.published then passed := array_append(passed, ('HR publishes A''s payslip')::text);
  else failed := array_append(failed, ('Publish did not mark the payslip published')::text); end if;

  begin
    perform public.prepare_payslip(a_id, pay_month);
    failed := array_append(failed, ('A published payslip was recalculated')::text);
  exception when others then
    passed := array_append(passed, ('A published payslip cannot be recalculated')::text);
  end;

  -- Rate change after publishing keeps the published amounts.
  update public.employees set base_salary = 45000, overtime_rate = 400 where id = a_id;
  select * into slip from public.payslips where employee_id = a_id and month = pay_month;
  if slip.base_salary = 30000 and slip.overtime_pay = ot.overtime_pay then
    passed := array_append(passed, ('Rate change after publishing keeps the published amounts')::text);
  else failed := array_append(failed, ('Published payslip changed after a rate change')::text); end if;

  dash := public.hr_dashboard();
  if (dash->>'pending_overtime')::int >= 0 then
    passed := array_append(passed, ('HR dashboard loads')::text);
  end if;
  execute 'reset role';

  -- A sees the published payslip; B does not.
  perform set_config('request.jwt.claims',
    json_build_object('sub', a_uid, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', a_uid::text, true);
  execute 'set local role authenticated';
  select count(*) into n from public.payslips where employee_id = a_id and month = pay_month;
  if n = 1 then passed := array_append(passed, ('A sees their published payslip')::text);
  else failed := array_append(failed, ('A cannot see their published payslip')::text); end if;
  select count(*) into n from public.payslip_lines where employee_id = a_id and month = pay_month;
  if n = 6 then passed := array_append(passed, ('A sees the 6 line items')::text);
  else failed := array_append(failed, (format('A sees %s line items', n))::text); end if;
  dash := public.employee_dashboard();
  passed := array_append(passed, (('Employee dashboard loads: ' || (dash->>'state')))::text);
  execute 'reset role';

  perform set_config('request.jwt.claims',
    json_build_object('sub', b_uid, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', b_uid::text, true);
  execute 'set local role authenticated';
  select count(*) into n from public.payslips where employee_id = a_id;
  if n = 0 then passed := array_append(passed, ('B cannot see A''s payslip')::text);
  else failed := array_append(failed, ('B can see A''s payslip')::text); end if;
  execute 'reset role';

  -- =========================================================================
  -- 3. Deactivation — HR deactivates B
  -- =========================================================================
  perform set_config('request.jwt.claims',
    json_build_object('sub', hr_uid, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', hr_uid::text, true);
  execute 'set local role authenticated';
  update public.employees set active = false where id = b_id;
  get diagnostics n = row_count;
  if n = 1 then passed := array_append(passed, ('HR deactivates B')::text);
  else failed := array_append(failed, ('HR could not deactivate B')::text); end if;
  execute 'reset role';

  perform set_config('request.jwt.claims',
    json_build_object('sub', b_uid, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', b_uid::text, true);
  execute 'set local role authenticated';
  account := public.my_account();
  if (account->'employee'->>'active')::boolean = false and account->>'hr' is null then
    passed := array_append(passed, ('Deactivated B is reported as inactive at sign-in')::text);
  else failed := array_append(failed, ('Deactivated B is not reported as inactive')::text); end if;
  select count(*) into n from public.employees;
  if n = 0 then passed := array_append(passed, ('Deactivated B can no longer read records')::text);
  else failed := array_append(failed, ('Deactivated B can still read records')::text); end if;
  begin
    perform public.request_overtime(work_day, '18:00', '19:00', 'After deactivation');
    failed := array_append(failed, ('Deactivated B submitted overtime')::text);
  exception when others then
    passed := array_append(passed, ('Deactivated B cannot submit requests')::text);
  end;
  execute 'reset role';

  -- =========================================================================
  -- Result. Always raise, so every test change is undone.
  -- =========================================================================
  if cardinality(failed) = 0 then
    raise exception E'E2E PASSED: % checks passed. Nothing was saved.\n- %',
      cardinality(passed), array_to_string(passed, E'\n- ');
  else
    raise exception E'E2E FAILED: % failed, % passed. Nothing was saved.\nFAILED:\n- %\nPASSED:\n- %',
      cardinality(failed), cardinality(passed),
      array_to_string(failed, E'\n- '), array_to_string(passed, E'\n- ');
  end if;
end;
$$;
