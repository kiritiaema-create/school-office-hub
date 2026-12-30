-- Optional office workflows for admissions, attendance, visits, requests,
-- facilities and fee schedules. Run once after schema.sql has already been applied.
begin;

create table if not exists public.admission_applications (
  id uuid primary key default gen_random_uuid(),
  student_name text not null,
  date_of_birth date,
  year_group text not null,
  guardian_name text not null,
  guardian_email text not null,
  guardian_phone text not null default '',
  requested_term_id uuid references public.academic_terms(id) on delete set null,
  status text not null default 'submitted' check (status in ('submitted','reviewing','accepted','declined')),
  notes text not null default '',
  created_by uuid not null references public.profiles(id),
  created_at timestamptz not null default now()
);

create table if not exists public.attendance_records (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.students(id) on delete cascade,
  class_id uuid not null references public.classes(id) on delete cascade,
  attendance_date date not null default current_date,
  status text not null check (status in ('present','absent','late','excused')),
  notes text not null default '',
  marked_by uuid not null references public.profiles(id),
  created_at timestamptz not null default now(),
  unique (student_id, attendance_date)
);

create table if not exists public.visitor_logs (
  id uuid primary key default gen_random_uuid(),
  visitor_name text not null,
  organization text not null default '',
  purpose text not null,
  person_to_visit text not null default '',
  checked_in_at timestamptz not null default now(),
  checked_out_at timestamptz,
  logged_by uuid not null references public.profiles(id),
  created_at timestamptz not null default now()
);

create table if not exists public.office_requests (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  category text not null default 'General',
  description text not null default '',
  status text not null default 'open' check (status in ('open','in_progress','closed')),
  requested_by uuid not null references public.profiles(id),
  created_at timestamptz not null default now()
);

create table if not exists public.facility_requests (
  id uuid primary key default gen_random_uuid(),
  location text not null,
  title text not null,
  description text not null default '',
  priority text not null default 'normal' check (priority in ('low','normal','high','urgent')),
  status text not null default 'open' check (status in ('open','in_progress','closed')),
  requested_by uuid not null references public.profiles(id),
  created_at timestamptz not null default now()
);

create table if not exists public.fee_structures (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  year_group text not null default 'All year groups',
  amount numeric(12,2) not null check (amount >= 0),
  currency char(3) not null default 'TZS',
  active boolean not null default true,
  created_by uuid not null references public.profiles(id),
  created_at timestamptz not null default now(),
  unique (name, year_group)
);

alter table public.admission_applications enable row level security;
alter table public.attendance_records enable row level security;
alter table public.visitor_logs enable row level security;
alter table public.office_requests enable row level security;
alter table public.facility_requests enable row level security;
alter table public.fee_structures enable row level security;

drop policy if exists "admissions office staff read" on public.admission_applications;
create policy "admissions office staff read" on public.admission_applications for select to authenticated using (public.is_office_staff());
drop policy if exists "admissions office staff add" on public.admission_applications;
create policy "admissions office staff add" on public.admission_applications for insert to authenticated with check (public.is_office_staff() and created_by = auth.uid());
drop policy if exists "admissions office staff update" on public.admission_applications;
create policy "admissions office staff update" on public.admission_applications for update to authenticated using (public.is_office_staff()) with check (public.is_office_staff());

drop policy if exists "attendance assigned staff read" on public.attendance_records;
create policy "attendance assigned staff read" on public.attendance_records for select to authenticated
using (public.is_office_staff() or exists (select 1 from public.teacher_assignments ta where ta.teacher_id = auth.uid() and ta.class_id = attendance_records.class_id));
drop policy if exists "attendance assigned staff add" on public.attendance_records;
create policy "attendance assigned staff add" on public.attendance_records for insert to authenticated
with check (marked_by = auth.uid() and exists (select 1 from public.students s where s.id = attendance_records.student_id and s.class_id = attendance_records.class_id)
  and (public.is_office_staff() or exists (select 1 from public.teacher_assignments ta where ta.teacher_id = auth.uid() and ta.class_id = attendance_records.class_id)));
drop policy if exists "attendance assigned staff update" on public.attendance_records;
create policy "attendance assigned staff update" on public.attendance_records for update to authenticated
using (public.is_office_staff() or exists (select 1 from public.teacher_assignments ta where ta.teacher_id = auth.uid() and ta.class_id = attendance_records.class_id))
with check (marked_by = auth.uid() and exists (select 1 from public.students s where s.id = attendance_records.student_id and s.class_id = attendance_records.class_id)
  and (public.is_office_staff() or exists (select 1 from public.teacher_assignments ta where ta.teacher_id = auth.uid() and ta.class_id = attendance_records.class_id)));

drop policy if exists "visitor logs office read" on public.visitor_logs;
create policy "visitor logs office read" on public.visitor_logs for select to authenticated using (public.is_office_staff());
drop policy if exists "visitor logs office add" on public.visitor_logs;
create policy "visitor logs office add" on public.visitor_logs for insert to authenticated with check (public.is_office_staff() and logged_by = auth.uid());
drop policy if exists "visitor logs office update" on public.visitor_logs;
create policy "visitor logs office update" on public.visitor_logs for update to authenticated using (public.is_office_staff()) with check (public.is_office_staff());

drop policy if exists "office requests read own or office" on public.office_requests;
create policy "office requests read own or office" on public.office_requests for select to authenticated using (requested_by = auth.uid() or public.is_office_staff());
drop policy if exists "office requests add own" on public.office_requests;
create policy "office requests add own" on public.office_requests for insert to authenticated with check (requested_by = auth.uid() and public.user_role() in ('teacher','office_admin','school_admin'));
drop policy if exists "office requests office update" on public.office_requests;
create policy "office requests office update" on public.office_requests for update to authenticated using (public.is_office_staff()) with check (public.is_office_staff());

drop policy if exists "facility requests read own or office" on public.facility_requests;
create policy "facility requests read own or office" on public.facility_requests for select to authenticated using (requested_by = auth.uid() or public.is_office_staff());
drop policy if exists "facility requests add own" on public.facility_requests;
create policy "facility requests add own" on public.facility_requests for insert to authenticated with check (requested_by = auth.uid() and public.user_role() in ('teacher','office_admin','school_admin'));
drop policy if exists "facility requests office update" on public.facility_requests;
create policy "facility requests office update" on public.facility_requests for update to authenticated using (public.is_office_staff()) with check (public.is_office_staff());

drop policy if exists "fee structures signed in read" on public.fee_structures;
create policy "fee structures signed in read" on public.fee_structures for select to authenticated using (true);
drop policy if exists "fee structures school admin add" on public.fee_structures;
create policy "fee structures school admin add" on public.fee_structures for insert to authenticated with check (public.is_school_admin() and created_by = auth.uid());
drop policy if exists "fee structures school admin update" on public.fee_structures;
create policy "fee structures school admin update" on public.fee_structures for update to authenticated using (public.is_school_admin()) with check (public.is_school_admin());

grant select, insert, update on public.admission_applications, public.attendance_records,
  public.visitor_logs, public.office_requests, public.facility_requests, public.fee_structures to authenticated;

commit;
