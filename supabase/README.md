# School Office Hub · Supabase trial setup

This school portal uses Supabase Auth and Postgres. Review the live records and access policies before changing the schema or importing additional student information.

## Connect the project

1. In the Supabase dashboard, open **SQL Editor** and run `schema.sql`.
2. Add your project URL and **publishable key** (or legacy anon key) to `supabase/config.js`.
3. Never place a `service_role` or `sb_secret_...` key in a browser file. The portal uses the public key with database Row Level Security.
4. For a project where `schema.sql` was already applied, run `admin_setup_migration.sql` once. It adds profile emails and lets school admins manage staff roles in the setup page.
5. Create staff and parent accounts in Supabase Auth. New accounts default to the `guardian` role. Use the SQL statement at the bottom of `schema.sql` to promote the first school administrator.
6. Open `admin-setup.html` and add terms, classes, subjects, and students, or import the provided CSV templates. Assign staff roles and link guardians there.
7. Add the school's grade bands and assessment weights in `results.html` before entering marks.

Run the static site from a web server (for example, VS Code Live Server). Direct `file://` opening blocks the JavaScript modules used for sign-in and database access. A Node server is included: run `node serve.mjs` from the project folder, then open `http://127.0.0.1:4174/` on the PC. To reach it from a phone on the same Wi-Fi, use the PC's Wi-Fi IPv4 address with port `4174`.

## Included pages

- `../login.html` — sign-in choice for parents/guardians and teachers/school staff.
- `../family.html` — family portal for published marks, fee balances, and in-portal notifications.
- `../admin-setup.html` — school setup forms, account roles, and CSV imports.
- `../serve.mjs` — local-only static server that serves the portal pages and browser config.
- `../results.html` — staff sign-in, weekly assessment entry, grading preview, result file upload, and publishing.
- `../public.html` — public news and activity listing; only published public records are returned.
- `../index.html` — staff dashboard with current database counts and direct links to the working workflows.

## Grading and notifications

The `grade_bands` and `assessment_categories` tables hold editable grade thresholds and assessment weights. A term result is calculated from weighted category averages. Configure the school's real bands, rounding convention, subjects, year groups, and category weights before publishing results. No assumed scale should be treated as school policy.

Publishing an assessment creates an in-portal notification for each linked guardian whose child has a score. The email/SMS provider is not configured in this trial. Add a trusted notification provider and server-side Edge Function before promising email or SMS delivery; never send marks in email/SMS content.

## Trial limits and real student data

Supabase currently lists its Free plan with 500 MB database, 1 GB file storage, 50,000 monthly active users, no automatic backups, and pausing after a week of inactivity. That is suitable for a pilot with synthetic or carefully minimized data, not a substitute for the school's production privacy, retention, backup, and safeguarding review. Check current limits before launch.

Before importing identifiable student records, confirm school approval and the applicable privacy/data residency requirements. Use least privilege, enable MFA for administrators, use strong account recovery settings, and test parent-child access with separate accounts.
