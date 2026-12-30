# School Office Hub

Source repository for the School Office Hub website and Supabase schema.

## Supabase

The public pages connect to the existing Supabase project through `supabase/config.js` using the browser-safe publishable key. Never add a Supabase service-role key, database password, or access token to this repository. `supabase/config.toml` identifies the project for local Supabase CLI work; the CLI still needs an account login before it can link to the hosted project.

The current schema is kept in `supabase/schema.sql`. Do not run it again against the live database as a migration without first reviewing it. The hosted tables and row-level security policies were already applied. Pull the live schema into a proper baseline migration before managing future database changes with the CLI.

Teachers can add or correct student records only in their assigned classes after `supabase/student_entry_migration.sql` is applied in the Supabase SQL Editor. Office administrators and school administrators can manage the student register using the existing policies. Do not rerun the full schema for this change.

The office workflows page also needs the one-time `supabase/office_modules_migration.sql` setup. It adds role-protected admissions, attendance, visitor logs, office requests, facilities requests, and fee structures. Apply this migration after the existing schema; do not rerun `schema.sql`. Teachers can view and mark attendance only for their assigned classes. Fee structures are school-admin managed, while office admins can issue invoices and record payments.

The staff and family update workflows need `supabase/staff_family_workflows_migration.sql`, applied after the office modules migration. It adds staff daily check-in/out, assigned duties with office review, weekly class updates with family visibility after approval, source-linked parent notifications, and a daily Tanzania-time fee reminder job using Supabase Cron. Parent reminders are in the family portal; outbound email/SMS requires a school mail or messaging provider to be configured separately.

## Cloudflare Pages deployment

This project uses the existing Direct Upload Pages site. Deploy the contents of `dist/` to the existing `school-office-hub` Pages project after the required Supabase migrations are applied. The generated `dist/` folder is intentionally excluded from Git so source files remain the canonical project files.

## Pages

- `public.html` — public school news and activity agenda
- `login.html` — parent and staff sign-in chooser
- `family.html` — family results, notifications, and fee progress
- `results.html` — staff assessment and grading workspace
- `content.html` — staff publishing workspace
- `admin-setup.html` — school data and access setup
- `office-workflows.html` — admissions, attendance, fees, visitors, office requests, and facilities forms
- `staff-workflows.html` — staff daily attendance, duties, and weekly class reviews
- `index.html` — staff dashboard
