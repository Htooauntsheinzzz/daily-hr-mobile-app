-- HR CRUD: HR can delete an employee record that was added by mistake.
-- Only records with no login and no history (attendance, leave, overtime,
-- payslips, balances, notices) can be deleted; for anyone else, deactivate.
-- Departments and positions can already be renamed (employees follow the
-- new name) and deleted when no employee uses them.
-- Run once in the SQL Editor.

create function public.guard_employee_delete()
returns trigger language plpgsql set search_path = '' as $$
begin
  if public.is_trusted_role() then
    return old;
  end if;
  if old.id = public.current_employee_id() then
    raise exception 'You can''t delete your own record.';
  end if;
  if old.user_id is not null then
    raise exception 'This employee has a login. Deactivate them instead.';
  end if;
  if exists (select 1 from public.shifts where employee_id = old.id)
     or exists (select 1 from public.work_requests where employee_id = old.id)
     or exists (select 1 from public.payslips where employee_id = old.id)
     or exists (select 1 from public.leave_balances where employee_id = old.id)
     or exists (select 1 from public.notices where employee_id = old.id) then
    raise exception 'This employee has attendance, requests or payslips. Deactivate them instead.';
  end if;
  return old;
end;
$$;

create trigger employees_guard_delete before delete on public.employees
  for each row execute function public.guard_employee_delete();

create policy "HR deletes employees" on public.employees
  for delete to authenticated using ((select public.is_hr()));
grant delete on public.employees to authenticated;
