-- Staff daily check-in/out, duty approvals, weekly class reports, and family reminders.
-- Apply once after schema.sql and office_modules_migration.sql.
begin;

alter table public.parent_notifications
  add column if not exists source_type text,
  add column if not exists source_id uuid;

create unique index if not exists parent_notifications_source_unique
  on public.parent_notifications (guardian_id, student_id, source_type, source_id)
  where source_type is not null and source_id is not null;

create table if not exists public.staff_daily_attendance (
  id uuid primary key default gen_random_uuid(),
  staff_id uuid not null references public.profiles(id) on delete cascade,
  work_date date not null,
  clocked_in_at timestamptz not null default now(),
  clocked_out_at timestamptz,
  created_at timestamptz not null default now(),
  unique (staff_id, work_date),
  check (clocked_out_at is null or clocked_out_at >= clocked_in_at)
);

create table if not exists public.staff_duties (
  id uuid primary key default gen_random_uuid(),
  assignee_id uuid not null references public.profiles(id) on delete cascade,
  assignee_name text not null default '',
  title text not null,
  description text not null default '',
  due_date date,
  status text not null default 'assigned'
    check (status in ('assigned','in_progress','submitted','approved','needs_revision')),
  staff_note text not null default '',
  reviewer_note text not null default '',
  assigned_by uuid not null references public.profiles(id),
  reviewed_by uuid references public.profiles(id),
  reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.weekly_class_updates (
  id uuid primary key default gen_random_uuid(),
  class_id uuid not null references public.classes(id) on delete cascade,
  class_name text not null,
  subject_id uuid not null references public.subjects(id) on delete cascade,
  subject_name text not null,
  teacher_id uuid not null references public.profiles(id) on delete cascade,
  teacher_name text not null default '',
  week_start date not null,
  activity_summary text not null,
  learning_highlights text not null default '',
  homework text not null default '',
  status text not null default 'submitted'
    check (status in ('draft','submitted','approved','needs_revision')),
  review_note text not null default '',
  reviewed_by uuid references public.profiles(id),
  reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (teacher_id, class_id, subject_id, week_start)
);

alter table public.staff_daily_attendance enable row level security;
alter table public.staff_duties enable row level security;
alter table public.weekly_class_updates enable row level security;

drop policy if exists "staff attendance read own or office" on public.staff_daily_attendance;
create policy "staff attendance read own or office" on public.staff_daily_attendance
  for select to authenticated
  using (staff_id = auth.uid() or public.is_office_staff());
drop policy if exists "staff attendance check in own" on public.staff_daily_attendance;
create policy "staff attendance check in own" on public.staff_daily_attendance
  for insert to authenticated
  with check (staff_id = auth.uid() and public.user_role() in ('teacher','office_admin','school_admin'));
drop policy if exists "staff attendance check out own" on public.staff_daily_attendance;
create policy "staff attendance check out own" on public.staff_daily_attendance
  for update to authenticated
  using (staff_id = auth.uid() and clocked_out_at is null)
  with check (staff_id = auth.uid() and clocked_out_at is not null and clocked_out_at >= clocked_in_at);

drop policy if exists "duty assignee or office read" on public.staff_duties;
create policy "duty assignee or office read" on public.staff_duties
  for select to authenticated
  using (assignee_id = auth.uid() or public.is_office_staff());
drop policy if exists "school admin assigns duties" on public.staff_duties;
create policy "school admin assigns duties" on public.staff_duties
  for insert to authenticated
  with check (public.is_school_admin() and assigned_by = auth.uid());
drop policy if exists "assignee submits duty" on public.staff_duties;
create policy "assignee submits duty" on public.staff_duties
  for update to authenticated
  using (assignee_id = auth.uid() and status in ('assigned','in_progress','needs_revision'))
  with check (assignee_id = auth.uid() and status in ('in_progress','submitted'));
drop policy if exists "office reviews duties" on public.staff_duties;
create policy "office reviews duties" on public.staff_duties
  for update to authenticated
  using (public.is_office_staff())
  with check (public.is_office_staff());

drop policy if exists "weekly update staff or linked family read" on public.weekly_class_updates;
create policy "weekly update staff or linked family read" on public.weekly_class_updates
  for select to authenticated
  using (
    public.is_office_staff()
    or teacher_id = auth.uid()
    or (status = 'approved' and exists (
      select 1 from public.guardian_students gs
      join public.students s on s.id = gs.student_id
      where gs.guardian_id = auth.uid() and s.class_id = weekly_class_updates.class_id
    ))
  );
drop policy if exists "assigned teacher submits weekly update" on public.weekly_class_updates;
create policy "assigned teacher submits weekly update" on public.weekly_class_updates
  for insert to authenticated
  with check (
    teacher_id = auth.uid() and public.user_role() = 'teacher' and status in ('draft','submitted')
    and exists (select 1 from public.teacher_assignments ta
      where ta.teacher_id = auth.uid() and ta.class_id = weekly_class_updates.class_id
        and ta.subject_id = weekly_class_updates.subject_id)
  );
drop policy if exists "teacher revises weekly update" on public.weekly_class_updates;
create policy "teacher revises weekly update" on public.weekly_class_updates
  for update to authenticated
  using (teacher_id = auth.uid() and status in ('draft','needs_revision'))
  with check (
    teacher_id = auth.uid() and status in ('draft','submitted')
    and exists (select 1 from public.teacher_assignments ta
      where ta.teacher_id = auth.uid() and ta.class_id = weekly_class_updates.class_id
        and ta.subject_id = weekly_class_updates.subject_id)
  );
drop policy if exists "office reviews weekly updates" on public.weekly_class_updates;
create policy "office reviews weekly updates" on public.weekly_class_updates
  for update to authenticated
  using (public.is_office_staff())
  with check (public.is_office_staff());

create or replace function public.guard_staff_workflow_edits()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if public.user_role() = 'teacher' and tg_table_name = 'staff_duties' then
    if new.assignee_id is distinct from old.assignee_id
      or new.assignee_name is distinct from old.assignee_name
      or new.title is distinct from old.title
      or new.description is distinct from old.description
      or new.due_date is distinct from old.due_date
      or new.reviewer_note is distinct from old.reviewer_note
      or new.reviewed_by is distinct from old.reviewed_by
      or new.reviewed_at is distinct from old.reviewed_at
      or new.assigned_by is distinct from old.assigned_by then
      raise exception 'Teachers can update duty progress and completion notes only';
    end if;
  end if;
  if public.user_role() = 'teacher' and tg_table_name = 'weekly_class_updates' then
    if new.class_id is distinct from old.class_id
      or new.class_name is distinct from old.class_name
      or new.subject_id is distinct from old.subject_id
      or new.subject_name is distinct from old.subject_name
      or new.teacher_id is distinct from old.teacher_id
      or new.teacher_name is distinct from old.teacher_name
      or new.week_start is distinct from old.week_start
      or new.review_note is distinct from old.review_note
      or new.reviewed_by is distinct from old.reviewed_by
      or new.reviewed_at is distinct from old.reviewed_at then
      raise exception 'Teachers can revise the weekly update content only';
    end if;
  end if;
  return new;
end;
$$;
drop trigger if exists guard_staff_duty_edits on public.staff_duties;
create trigger guard_staff_duty_edits before update on public.staff_duties
  for each row execute procedure public.guard_staff_workflow_edits();
drop trigger if exists guard_weekly_update_edits on public.weekly_class_updates;
create trigger guard_weekly_update_edits before update on public.weekly_class_updates
  for each row execute procedure public.guard_staff_workflow_edits();

create or replace function public.notify_guardians_of_published_results()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.published = true and old.published = false then
    insert into public.parent_notifications
      (guardian_id, student_id, assessment_id, source_type, source_id, title, message)
    select gs.guardian_id, sc.student_id, new.id, 'assessment_result', new.id,
           'New assessment result available',
           'A result has been published. Sign in to the family portal to view it.'
    from public.assessment_scores sc
    join public.guardian_students gs on gs.student_id = sc.student_id
    where sc.assessment_id = new.id
    on conflict do nothing;
  end if;
  return new;
end;
$$;

create or replace function public.notify_guardians_of_fee_invoice()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into public.parent_notifications
    (guardian_id, student_id, source_type, source_id, title, message)
  select gs.guardian_id, new.student_id, 'fee_invoice', new.id,
         'School fee invoice available',
         format('%s: %s %s is due %s. Sign in to review fee progress.',
           new.invoice_no, trim(to_char(new.amount, 'FM999999999990.00')), trim(new.currency),
           coalesce(new.due_date::text, 'on the date shown in the family portal'))
  from public.guardian_students gs
  where gs.student_id = new.student_id
  on conflict do nothing;
  return new;
end;
$$;
drop trigger if exists fee_invoice_parent_notice on public.fee_invoices;
create trigger fee_invoice_parent_notice after insert on public.fee_invoices
  for each row execute procedure public.notify_guardians_of_fee_invoice();

create or replace function public.notify_guardians_of_school_activity()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.published and new.public and
     (tg_op = 'INSERT' or not old.published or not old.public) then
    insert into public.parent_notifications
      (guardian_id, student_id, source_type, source_id, title, message)
    select gs.guardian_id, gs.student_id, 'school_activity', new.id,
           'School activity: ' || new.title,
           format('%s%s%s Sign in to see the event details.', new.starts_at::date,
             case when new.location <> '' then ' · ' || new.location else '' end,
             case when new.description <> '' then ' · ' || left(new.description, 240) else '' end)
    from public.guardian_students gs
    on conflict do nothing;
  end if;
  return new;
end;
$$;
drop trigger if exists school_activity_parent_notice on public.school_activities;
create trigger school_activity_parent_notice after insert or update of published, public
  on public.school_activities for each row execute procedure public.notify_guardians_of_school_activity();

create or replace function public.notify_guardians_of_approved_weekly_update()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.status = 'approved' and (tg_op = 'INSERT' or old.status is distinct from 'approved') then
    insert into public.parent_notifications
      (guardian_id, student_id, source_type, source_id, title, message)
    select gs.guardian_id, gs.student_id, 'weekly_class_update', new.id,
           'Weekly class update: ' || new.class_name,
           format('%s · %s · %s%s%s Sign in to the family portal to read the full weekly review.',
             new.week_start, new.subject_name, left(new.activity_summary, 300),
             case when new.learning_highlights <> '' then ' · Learning: ' || left(new.learning_highlights, 200) else '' end,
             case when new.homework <> '' then ' · Homework: ' || left(new.homework, 200) else '' end)
    from public.guardian_students gs
    join public.students s on s.id = gs.student_id and s.class_id = new.class_id
    on conflict do nothing;
  end if;
  return new;
end;
$$;
drop trigger if exists weekly_update_parent_notice on public.weekly_class_updates;
create trigger weekly_update_parent_notice after insert or update of status
  on public.weekly_class_updates for each row execute procedure public.notify_guardians_of_approved_weekly_update();

create or replace function public.create_daily_fee_reminders()
returns void language plpgsql security definer set search_path = public as $$
declare
  today_local date := (now() at time zone 'Africa/Dar_es_Salaam')::date;
begin
  insert into public.parent_notifications
    (guardian_id, student_id, source_type, source_id, title, message)
  select gs.guardian_id, i.student_id,
         case when i.due_date = today_local + 3 then 'fee_due_soon' else 'fee_overdue' end,
         i.id,
         case when i.due_date = today_local + 3 then 'School fee due soon' else 'Overdue school fee reminder' end,
         format('%s: outstanding balance %s %s, due %s. Sign in to review fee progress.',
           i.invoice_no, trim(to_char(i.amount - coalesce(p.paid, 0), 'FM999999999990.00')),
           trim(i.currency), i.due_date)
  from public.fee_invoices i
  left join (select invoice_id, sum(amount) as paid from public.fee_payments group by invoice_id) p
    on p.invoice_id = i.id
  join public.guardian_students gs on gs.student_id = i.student_id
  where i.due_date is not null and i.amount - coalesce(p.paid, 0) > 0
    and (i.due_date = today_local + 3 or i.due_date < today_local)
  on conflict do nothing;
end;
$$;

-- Supabase Cron uses UTC. 05:00 UTC is 08:00 in Tanzania (Africa/Dar_es_Salaam).
create extension if not exists pg_cron with schema pg_catalog;
grant usage on schema cron to postgres;
grant all privileges on all tables in schema cron to postgres;
select cron.schedule('school-fee-daily-reminders', '0 5 * * *',
  'select public.create_daily_fee_reminders()');

revoke all on function public.create_daily_fee_reminders() from public, anon, authenticated;
grant execute on function public.create_daily_fee_reminders() to postgres;
grant select, insert on public.staff_daily_attendance, public.staff_duties,
  public.weekly_class_updates to authenticated;
grant update (clocked_out_at) on public.staff_daily_attendance to authenticated;
grant update (status, staff_note, reviewer_note, reviewed_by, reviewed_at, updated_at)
  on public.staff_duties to authenticated;
grant update (activity_summary, learning_highlights, homework, status, review_note,
  reviewed_by, reviewed_at, updated_at) on public.weekly_class_updates to authenticated;

commit;
