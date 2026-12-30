-- Run once on an existing project before using admin-setup.html.
-- Adds profile emails so CSV files can link guardians and teachers by email.
alter table public.profiles add column if not exists email text;
create unique index if not exists profiles_email_lower_unique
  on public.profiles (lower(email)) where email is not null;

create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id, full_name, email, role)
  values (new.id, coalesce(new.raw_user_meta_data->>'full_name',''), new.email, 'guardian')
  on conflict (id) do nothing;
  return new;
end;
$$;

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

drop policy if exists "school admin manages profile roles" on public.profiles;
create policy "school admin manages profile roles" on public.profiles for update to authenticated
using (public.is_school_admin()) with check (public.is_school_admin());
grant update (role) on public.profiles to authenticated;
