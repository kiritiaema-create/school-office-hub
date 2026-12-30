-- Allow teachers to add or correct student records only in their assigned classes.
-- School administrators and office administrators retain their existing permissions.
begin;

drop policy if exists "assigned teachers add students to their classes" on public.students;
create policy "assigned teachers add students to their classes"
on public.students for insert to authenticated
with check (
  public.user_role() = 'teacher'
  and class_id is not null
  and exists (
    select 1 from public.teacher_assignments ta
    where ta.teacher_id = auth.uid() and ta.class_id = students.class_id
  )
);

drop policy if exists "assigned teachers update students in their classes" on public.students;
create policy "assigned teachers update students in their classes"
on public.students for update to authenticated
using (
  public.user_role() = 'teacher'
  and exists (
    select 1 from public.teacher_assignments ta
    where ta.teacher_id = auth.uid() and ta.class_id = students.class_id
  )
)
with check (
  public.user_role() = 'teacher'
  and class_id is not null
  and exists (
    select 1 from public.teacher_assignments ta
    where ta.teacher_id = auth.uid() and ta.class_id = students.class_id
  )
);

commit;
