# FLEET and TAXI • disposable local staging

From this directory on a Mac with Docker Desktop, Bash, curl and Python 3, run
`bash start.sh` and then `bash verify.sh`. Open [FLEET](http://127.0.0.1:18761/)
or [TAXI](http://127.0.0.1:18761/taxi). Only the numeric loopback origin is accepted.
Use `docker compose down` to stop. Stopping either database discards its synthetic rows.
No hosted resources, account credentials or .env file are required. The initial build
needs internet access for images, the existing Python dependencies and a hash-checked SDK.

- The ingress has one fixed Unix socket and no database network. App and database
  containers are on Docker internal networks. Each database has its own PostgreSQL 17
  instance on tmpfs. Test roles and passwords are local fixtures only.
- FLEET serves the existing nikcar-pilot interface with a synthetic owner, a local
  Supabase JS client and PostgREST. The adapter replaces boot code at runtime.
  It skips auth, realtime, refresh, external notifications and service workers.
  Read-only finance fixtures, 31 table shapes and car editing support basic testing.
  Production RLS, RPCs, payment execution, maps and storage are not replicated.
- TAXI uses taxi-staging/app.py make_order and a fixed seven-kilometre route.
  Rates are test values. No Telegram credentials, bot traffic, geocoding or billing.
- The verifier checks binding, network settings, blocked writes and pg_dump/pg_restore
  to temporary databases in the respective local clusters. This is not validation
  of production backups. Never import real records, enable cloud credentials, expose
  the port on the LAN or deploy this directory to Render. Any local user can reach
  the synthetic owner. Use only test data.
- The hosted v085 test site points at the production FLEET project. Never target it
  for test mutations. Hosted TAXI isolation remains unverified.

## P1.1 · rental reminders

[Reminder list](http://127.0.0.1:18761/reminders) and the FLEET call history RPC
use the same read-only queue. One decision addresses one weekly charge or an
opening balance on an exact contract, driver and car. Only approved net targets
may enter. Do not put a week already included in the opening into the active set.
An unknown identity, missing approval, disputed call without explicit resolution,
closed balance or nonpositive remainder produces no reminder. Prior calls remain
in history. Pending claims do not count. The posted paid amount already includes
allocations. Do not subtract claims again. Excess remains unallocated.

The queue is calculated on request. The list is not a sender. Scheduled calls
are not automatically generated from the due date. Real deployments would need
the native authorization model, verified allocation snapshot and a final
eligibility check at dispatch. No production SQL is installed by this work.
Run bash verify.sh for SQL rollback scenarios, HTTP checks and restore checks.
New clusters load fleet.sql automatically. For an older ephemeral cluster,
preserve any needed test fixtures before rebuilding. Never load real data.

## P1.1 · simulate a due reminder

Run `bash simulate.sh` for one local batch of at most 50 due reminders.
The only effect is a record in reminder_fixture.simulations. Nothing is sent.
An operator's call task remains open. The next run skips recorded occurrences.
Only the private fixture database session can execute this function.

The scheduler captures identifiers and the appointment time, never an amount.
After locking the reviewed decision, contract, charge and call history, the
worker rechecks the latest call and current queue in READ COMMITTED. Stale
selections and settled or disputed balances produce no record. The recorded
balance reflects intervening partial payments. Keys cover both the call sequence
and the debt plus timestamp. A new call with a new appointment is independent.
A rollback allows retry. A lost response after commit cannot create a second row.
The journal is local to this ephemeral cluster and is lost when it is discarded.

`bash verify.sh` exercises rollback cases, then runs concurrent sessions on a
throwaway restored copy. It checks competing commits, a paid balance, a dispute
and a replay after acknowledgement loss. These tests cover only database
simulation. They provide no guarantee of delivery to any external service.

## P1.1 · Monday cutover regression

The verifier runs the Monday scenario inside a rollback transaction on the
disposable FLEET restore. PostgreSQL uses UTC while the fixture computes the
boundary in Europe/Kyiv. A missing historical week and the next future week
are present in the generated input. Only the new current week accrues.
The approved opening already includes a historical payment. The fixture
blocks its replay by claim ID, even when its confirmation time equals cutover.
A new partial payment settles the opening first. Three further refreshes
preserve the weekly row, the reminder amount and historical allocations.

This exercise uses a synthetic refresh function with explicit candidate weeks
and the staging reminder queue. The hosted accrual generator and reconciliation
functions require a separate acceptance run on a protected restore.
