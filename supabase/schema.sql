-- School Office Hub: trial schema for Supabase Postgres.
-- Apply in the Supabase SQL Editor. Uses Auth + Row Level Security.

create extension if not exists pgcrypto;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null default '',
  email text,
  role text not null default 'guardian' check (role in ('guardian','teacher','office_admin','school_admin')),
  created_at timestamptz not null default now()
);
alter table public.profiles add column if not exists email text;
create unique index if not exists profiles_email_lower_unique on public.profiles (lower(email)) where email is not null;

create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id, full_name, email, role)
  values (new.id, coalesce(new.raw_user_meta_data->>'full_name',''), new.email, 'guardian')
  on conflict (id) do nothing;
  return new;
end;
$$;
drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
for each row execute procedure public.handle_new_user();

create or replace function public.sync_profile_email()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  update public.profiles set email = new.email where id = new.id;
  return new;
end;
$$;
drop trigger if exists on_auth_user_email_updated on auth.users;
create trigger on_auth_user_email_updated after update of email on auth.users
for each row execute procedure public.sync_profile_email();

update public.profiles p set email = u.email
from auth.users u where u.id = p.id and p.email is distinct from u.email;

create or replace function public.user_role()
returns text language sql stable security definer set search_path = public as $$
  select role from public.profiles where id = auth.uid()
$$;
create or replace function public.is_school_admin()
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.user_role() = 'school_admin', false)
$$;
create or replace function public.is_office_staff()
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.user_role() in ('school_admin','office_admin'), false)
$$;

create table if not exists public.academic_terms (
  id uuid primary key default gen_random_uuid(),
  label text not null,
  academic_year text not null,
  starts_on date,
  ends_on date,
  is_current boolean not null default false
);
create table if not exists public.classes (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  year_group text not null,
  academic_year text not null
);
create table if not exists public.subjects (
  id uuid primary key default gen_random_uuid(),
  name text not null unique
);
create table if not exists public.students (
  id uuid primary key default gen_random_uuid(),
  admission_no text unique,
  full_name text not null,
  year_group text not null,
  class_id uuid references public.classes(id) on delete set null,
  status text not null default 'active' check (status in ('active','withdrawn','graduated')),
  created_at timestamptz not null default now()
);
create table if not exists public.guardian_students (
  guardian_id uuid not null references public.profiles(id) on delete cascade,
  student_id uuid not null references public.students(id) on delete cascade,
  relationship text not null default 'Parent/guardian',
  primary key (guardian_id, student_id)
);
create table if not exists public.teacher_assignments (
  teacher_id uuid not null references public.profiles(id) on delete cascade,
  class_id uuid not null references public.classes(id) on delete cascade,
  subject_id uuid not null references public.subjects(id) on delete cascade,
  primary key (teacher_id, class_id, subject_id)
);

create or replace function public.is_guardian_for(target_student uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.guardian_students gs
    where gs.guardian_id = auth.uid() and gs.student_id = target_student)
$$;
create or replace function public.can_access_student(target_student uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select public.is_office_staff() or exists (
    select 1 from public.students s join public.teacher_assignments ta on ta.class_id = s.class_id
    where s.id = target_student and ta.teacher_id = auth.uid())
$$;
-- The grading scale and category weights are school-configurable.
create table if not exists public.grade_bands (
  id uuid primary key default gen_random_uuid(),
  year_group text not null,
  grade text not null,
  min_percent numeric(5,2) not null check (min_percent between 0 and 100),
  description text not null default '',
  unique (year_group, grade)
);
create table if not exists public.assessment_categories (
  id uuid primary key default gen_random_uuid(),
  year_group text not null,
  subject_id uuid references public.subjects(id) on delete cascade,
  name text not null,
  weight numeric(6,2) not null check (weight > 0),
  unique (year_group, subject_id, name)
);
create table if not exists public.assessments (
  id uuid primary key default gen_random_uuid(),
  term_id uuid not null references public.academic_terms(id) on delete cascade,
  class_id uuid not null references public.classes(id) on delete cascade,
  subject_id uuid not null references public.subjects(id) on delete cascade,
  category_id uuid not null references public.assessment_categories(id) on delete restrict,
  title text not null,
  week_number integer not null check (week_number > 0),
  assessment_date date not null default current_date,
  max_score numeric(8,2) not null check (max_score > 0),
  published boolean not null default false,
  created_by uuid not null references public.profiles(id),
  created_at timestamptz not null default now()
);
create table if not exists public.assessment_scores (
  id uuid primary key default gen_random_uuid(),
  assessment_id uuid not null references public.assessments(id) on delete cascade,
  student_id uuid not null references public.students(id) on delete cascade,
  score numeric(8,2) not null check (score >= 0),
  feedback text not null default '',
  updated_by uuid references public.profiles(id),
  updated_at timestamptz not null default now(),
  unique (assessment_id, student_id)
);

create or replace function public.can_manage_assessment(target_assessment uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select public.is_office_staff() or exists (
    select 1 from public.assessments a
    join public.teacher_assignments ta on ta.class_id = a.class_id and ta.subject_id = a.subject_id
    where a.id = target_assessment and ta.teacher_id = auth.uid()
  )
$$;

create table if not exists public.fee_invoices (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.students(id) on delete cascade,
  term_id uuid references public.academic_terms(id) on delete set null,
  invoice_no text not null unique,
  description text not null,
  amount numeric(12,2) not null check (amount >= 0),
  currency char(3) not null default 'USD',
  due_date date,
  created_at timestamptz not null default now()
);
create table if not exists public.fee_payments (
  id uuid primary key default gen_random_uuid(),
  invoice_id uuid not null references public.fee_invoices(id) on delete cascade,
  amount numeric(12,2) not null check (amount > 0),
  paid_on date not null default current_date,
  reference text,
  recorded_by uuid references public.profiles(id),
  created_at timestamptz not null default now()
);

create table if not exists public.school_news (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  summary text not null default '',
  body text not null default '',
  image_url text,
  published boolean not null default false,
  public boolean not null default true,
  published_at timestamptz,
  created_by uuid references public.profiles(id),
  created_at timestamptz not null default now()
);
create table if not exists public.school_activities (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  description text not null default '',
  location text not null default '',
  starts_at timestamptz not null,
  ends_at timestamptz,
  published boolean not null default false,
  public boolean not null default true,
  created_by uuid references public.profiles(id),
  created_at timestamptz not null default now()
);
create table if not exists public.parent_notifications (
  id uuid primary key default gen_random_uuid(),
  guardian_id uuid not null references public.profiles(id) on delete cascade,
  student_id uuid references public.students(id) on delete cascade,
  assessment_id uuid references public.assessments(id) on delete cascade,
  title text not null,
  message text not null,
  read_at timestamptz,
  created_at timestamptz not null default now(),
  unique (guardian_id, student_id, assessment_id)
);

-- Family-safe report views. Scores are weighted by configured category weights;
-- the grade is assigned from the editable grade_bands table.
create or replace view public.term_result_summary with (security_invoker = true) as
with category_marks as (
  select s.id as student_id, s.full_name as student_name, s.year_group,
         a.term_id, t.label as term_label, a.subject_id, sub.name as subject_name,
         a.category_id, c.name as category_name, c.weight,
         avg((sc.score / nullif(a.max_score,0)) * 100) as category_percent
  from public.assessment_scores sc
  join public.assessments a on a.id = sc.assessment_id
  join public.students s on s.id = sc.student_id
  join public.academic_terms t on t.id = a.term_id
  join public.subjects sub on sub.id = a.subject_id
  join public.assessment_categories c on c.id = a.category_id
  group by s.id, s.full_name, s.year_group, a.term_id, t.label, a.subject_id,
           sub.name, a.category_id, c.name, c.weight
), totals as (
  select student_id, student_name, year_group, term_id, term_label, subject_id,
         subject_name, sum(category_percent * weight) / nullif(sum(weight),0) as percent
  from category_marks
  group by student_id, student_name, year_group, term_id, term_label, subject_id, subject_name
)
select x.student_id, x.student_name, x.year_group, x.term_id, x.term_label,
       x.subject_id, x.subject_name, round(x.percent,2) as percent,
       b.grade, b.description as grade_description
from totals x
left join lateral (
  select gb.grade, gb.description from public.grade_bands gb
  where gb.year_group in (x.year_group,'default') and gb.min_percent <= x.percent
  order by (gb.year_group = x.year_group) desc, gb.min_percent desc limit 1
) b on true;

create or replace view public.fee_progress with (security_invoker = true) as
select i.student_id, s.full_name as student_name, i.id as invoice_id, i.invoice_no,
       i.term_id, i.description, i.currency, i.amount as billed,
       coalesce(sum(p.amount),0) as paid,
       greatest(i.amount - coalesce(sum(p.amount),0),0) as balance,
       i.due_date
from public.fee_invoices i
join public.students s on s.id = i.student_id
left join public.fee_payments p on p.invoice_id = i.id
group by i.id, s.full_name;

create or replace function public.notify_guardians_of_published_results()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.published = true and old.published = false then
    insert into public.parent_notifications (guardian_id, student_id, assessment_id, title, message)
    select gs.guardian_id, sc.student_id, new.id, 'New assessment result available',
           'A new result has been published in the family portal.'
    from public.assessment_scores sc
    join public.guardian_students gs on gs.student_id = sc.student_id
    where sc.assessment_id = new.id
    on conflict do nothing;
  end if;
  return new;
end;
$$;
drop trigger if exists assessment_published_notice on public.assessments;
create trigger assessment_published_notice after update of published on public.assessments
for each row execute procedure public.notify_guardians_of_published_results();

alter table public.profiles enable row level security;
alter table public.academic_terms enable row level security;
alter table public.classes enable row level security;
alter table public.subjects enable row level security;
alter table public.students enable row level security;
alter table public.guardian_students enable row level security;
alter table public.teacher_assignments enable row level security;
alter table public.grade_bands enable row level security;
alter table public.assessment_categories enable row level security;
alter table public.assessments enable row level security;
alter table public.assessment_scores enable row level security;
alter table public.fee_invoices enable row level security;
alter table public.fee_payments enable row level security;
alter table public.school_news enable row level security;
alter table public.school_activities enable row level security;
alter table public.parent_notifications enable row level security;

create policy "profiles read self or admin" on public.profiles for select to authenticated
using (id = auth.uid() or public.is_school_admin());
create policy "school admin manages profile roles" on public.profiles for update to authenticated
using (public.is_school_admin()) with check (public.is_school_admin());
create policy "terms read signed in" on public.academic_terms for select to authenticated using (true);
create policy "terms admin write" on public.academic_terms for all to authenticated using (public.is_school_admin()) with check (public.is_school_admin());
create policy "classes assigned staff read" on public.classes for select to authenticated
using (public.is_office_staff() or exists(select 1 from public.teacher_assignments ta where ta.class_id = classes.id and ta.teacher_id = auth.uid()));
create policy "classes admin write" on public.classes for all to authenticated using (public.is_school_admin()) with check (public.is_school_admin());
create policy "subjects read signed in" on public.subjects for select to authenticated using (true);
create policy "subjects admin write" on public.subjects for all to authenticated using (public.is_school_admin()) with check (public.is_school_admin());
create policy "students guardian or staff read" on public.students for select to authenticated
using (public.is_guardian_for(id) or public.can_access_student(id));
create policy "students admin write" on public.students for all to authenticated using (public.is_office_staff()) with check (public.is_office_staff());
create policy "guardian links read own or staff" on public.guardian_students for select to authenticated
using (guardian_id = auth.uid() or public.is_office_staff());
create policy "guardian links admin write" on public.guardian_students for all to authenticated using (public.is_office_staff()) with check (public.is_office_staff());
create policy "assignments teacher or admin read" on public.teacher_assignments for select to authenticated
using (teacher_id = auth.uid() or public.is_office_staff());
create policy "assignments admin write" on public.teacher_assignments for all to authenticated using (public.is_office_staff()) with check (public.is_office_staff());
create policy "grade bands read signed in" on public.grade_bands for select to authenticated using (true);
create policy "grade bands admin write" on public.grade_bands for all to authenticated using (public.is_school_admin()) with check (public.is_school_admin());
create policy "categories read signed in" on public.assessment_categories for select to authenticated using (true);
create policy "categories admin write" on public.assessment_categories for all to authenticated using (public.is_school_admin()) with check (public.is_school_admin());
create policy "assessment guardian published or assigned staff read" on public.assessments for select to authenticated
using ((published and exists (select 1 from public.students s where s.class_id = assessments.class_id and public.is_guardian_for(s.id)))
       or public.can_manage_assessment(id));
create policy "assessment assigned staff create" on public.assessments for insert to authenticated
with check (created_by = auth.uid() and (public.is_office_staff() or exists (
  select 1 from public.teacher_assignments ta where ta.teacher_id = auth.uid()
    and ta.class_id = assessments.class_id and ta.subject_id = assessments.subject_id)));
create policy "assessment assigned staff update" on public.assessments for update to authenticated
using (public.can_manage_assessment(id)) with check (public.can_manage_assessment(id));
create policy "scores guardian published or assigned staff read" on public.assessment_scores for select to authenticated
using ((public.is_guardian_for(student_id) and exists(select 1 from public.assessments a where a.id = assessment_id and a.published))
       or public.can_manage_assessment(assessment_id));
create policy "scores assigned staff insert" on public.assessment_scores for insert to authenticated
with check (public.can_manage_assessment(assessment_id) and exists (
  select 1 from public.assessments a join public.students s on s.class_id = a.class_id
  where a.id = assessment_id and s.id = student_id and score <= a.max_score));
create policy "scores assigned staff update" on public.assessment_scores for update to authenticated
using (public.can_manage_assessment(assessment_id)) with check (public.can_manage_assessment(assessment_id) and exists (
  select 1 from public.assessments a where a.id = assessment_scores.assessment_id and assessment_scores.score <= a.max_score));
create policy "invoices guardian or staff read" on public.fee_invoices for select to authenticated
using (public.is_guardian_for(student_id) or public.is_office_staff());
create policy "invoice office staff write" on public.fee_invoices for all to authenticated using (public.is_office_staff()) with check (public.is_office_staff());
create policy "payments guardian or staff read" on public.fee_payments for select to authenticated
using (exists(select 1 from public.fee_invoices i where i.id = invoice_id and (public.is_guardian_for(i.student_id) or public.is_office_staff())));
create policy "payments office staff write" on public.fee_payments for all to authenticated using (public.is_office_staff()) with check (public.is_office_staff());
create policy "news public read" on public.school_news for select to anon, authenticated
using (published and public);
create policy "news staff read all" on public.school_news for select to authenticated using (public.is_office_staff());
create policy "news staff manage" on public.school_news for all to authenticated using (public.is_office_staff()) with check (public.is_office_staff());
create policy "activities public read" on public.school_activities for select to anon, authenticated
using (published and public);
create policy "activities staff read all" on public.school_activities for select to authenticated using (public.is_office_staff());
create policy "activities staff manage" on public.school_activities for all to authenticated using (public.is_office_staff()) with check (public.is_office_staff());
create policy "notifications guardian read and update" on public.parent_notifications for select to authenticated using (guardian_id = auth.uid());
create policy "notifications guardian mark read" on public.parent_notifications for update to authenticated
using (guardian_id = auth.uid()) with check (guardian_id = auth.uid());
create policy "notifications office read" on public.parent_notifications for select to authenticated using (public.is_office_staff());

-- Private result documents. Object path format: <student UUID>/<assessment UUID>/<filename>.
insert into storage.buckets (id, name, public, file_size_limit)
values ('student-results','student-results',false,10485760)
on conflict (id) do nothing;
create policy "assigned staff upload result documents" on storage.objects for insert to authenticated
with check (bucket_id = 'student-results' and exists (
  select 1 from public.assessments a join public.students s on s.class_id = a.class_id
  where a.id::text = split_part(storage.objects.name,'/',2)
    and s.id::text = split_part(storage.objects.name,'/',1)
    and public.can_manage_assessment(a.id)));
create policy "assigned staff replace result documents" on storage.objects for update to authenticated
using (bucket_id = 'student-results' and exists (
  select 1 from public.assessments a join public.students s on s.class_id = a.class_id
  where a.id::text = split_part(storage.objects.name,'/',2)
    and s.id::text = split_part(storage.objects.name,'/',1)
    and public.can_manage_assessment(a.id)))
with check (bucket_id = 'student-results' and exists (
  select 1 from public.assessments a join public.students s on s.class_id = a.class_id
  where a.id::text = split_part(storage.objects.name,'/',2)
    and s.id::text = split_part(storage.objects.name,'/',1)
    and public.can_manage_assessment(a.id)));
create policy "guardian downloads published child result documents" on storage.objects for select to authenticated
using (bucket_id = 'student-results' and exists (
  select 1 from public.guardian_students gs
  join public.assessments a on a.id::text = split_part(storage.objects.name,'/',2)
  join public.students s on s.id = gs.student_id and s.class_id = a.class_id
  where gs.guardian_id = auth.uid() and gs.student_id::text = split_part(storage.objects.name,'/',1) and a.published));
create policy "assigned staff reads result documents" on storage.objects for select to authenticated
using (bucket_id = 'student-results' and exists (
  select 1 from public.assessments a where a.id::text = split_part(storage.objects.name,'/',2)
    and public.can_manage_assessment(a.id)));

-- Seed an editable example scale. Replace these bands and category weights for the school.
insert into public.grade_bands (year_group, grade, min_percent, description) values
('default','A',80,'Excellent'),('default','B',70,'Very good'),('default','C',60,'Good'),
('default','D',50,'Developing'),('default','F',0,'Needs support')
on conflict (year_group, grade) do nothing;

-- PostgREST privileges. RLS above remains the row-by-row authorization layer.
grant usage on schema public to anon, authenticated;
grant select on public.school_news, public.school_activities to anon;
grant select on public.profiles, public.academic_terms, public.classes, public.subjects,
  public.students, public.guardian_students, public.teacher_assignments,
  public.grade_bands, public.assessment_categories, public.assessments,
  public.assessment_scores, public.fee_invoices, public.fee_payments,
  public.school_news, public.school_activities, public.parent_notifications to authenticated;
grant select on public.term_result_summary, public.fee_progress to authenticated;
grant insert, update on public.students, public.guardian_students, public.teacher_assignments,
  public.academic_terms, public.classes, public.subjects, public.grade_bands,
  public.assessment_categories, public.assessments, public.assessment_scores,
  public.fee_invoices, public.fee_payments, public.school_news, public.school_activities to authenticated;
grant update (read_at) on public.parent_notifications to authenticated;
grant update (role) on public.profiles to authenticated;

-- First school_admin account must be promoted by the project owner in the SQL editor:
-- update public.profiles set role='school_admin' where id=(select id from auth.users where email='YOUR_ADMIN_EMAIL');
