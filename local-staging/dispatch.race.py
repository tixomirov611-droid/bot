"""Run only against verify.sh's disposable restore, never the source database."""
import re
import subprocess
import sys
import time

db = sys.argv[1]
if not re.fullmatch(r"check_fleet_[0-9]+", db):
    raise SystemExit("temporary restore required")

cmd = ["docker", "compose", "-f", "compose.yaml", "exec", "-T", "fleet-db",
       "psql", "-XAtq", "-v", "ON_ERROR_STOP=1", "-U", "postgres", "-d", db]


def run(sql):
    return subprocess.check_output(cmd, input=sql, text=True, timeout=15).strip()


def check(actual, expected):
    if actual != expected:
        raise RuntimeError(f"Expected {expected!r}, got {actual!r}")


# The restored copy is thrown away after the tests. Capture the same stale
# candidate for both workers before either session locks the source.
run("""
set search_path=reminder_fixture,public;
create table race_target as
select id from decisions where rental_id='00000000-0000-4000-8000-000000000005'
 and weekly_id is not null limit 1;
insert into calls(debt_id,outcome,follow_up_at)
select id,'contacted',clock_timestamp()-interval '5 seconds' from race_target;
create table saved_job as select c as job from dispatch_candidates c
join race_target t on t.id=c.debt_id;
""")
check(run("select count(*) from reminder_fixture.saved_job;"), "1")
attempt = "select reminder_fixture.simulate_one(job) from reminder_fixture.saved_job;"
count = "select count(*) from reminder_fixture.simulations s join reminder_fixture.saved_job t on (t.job).call_seq=s.call_seq;"


def compete(first_sql, expected_first, expected_second):
    # Hold the first transaction open until pg_blocking_pids proves a real wait.
    holder = subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
    waiter = None
    try:
        def ask(sql):
            holder.stdin.write(sql + "\n")
            holder.stdin.flush()
            line = holder.stdout.readline()
            if not line:
                raise RuntimeError("locking session ended")
            return line.strip()

        pid = int(ask("begin; set local idle_in_transaction_session_timeout='20s'; select pg_backend_pid();"))
        check(ask(first_sql), expected_first)
        waiter = subprocess.Popen(cmd + ["-c", "set statement_timeout='15s'; " + attempt],
                                   stdout=subprocess.PIPE, text=True)
        end = time.monotonic() + 10
        # pg_stat_activity can retain the snapshot from before the waiter connected.
        # Inspect current ungranted locks in this DB and require this exact blocker.
        probe = ("select exists(select from pg_locks where not granted "
                 f"and {pid}=any(pg_blocking_pids(pid)));")
        while ask(probe) != "t":
            if waiter.poll() is not None or time.monotonic() > end:
                raise RuntimeError("no observed lock contention")
            time.sleep(0.05)
        check(ask("commit; select 'committed';"), "committed")
        result, _ = waiter.communicate(timeout=15)
        check(waiter.returncode, 0)
        check(result.strip(), expected_second)
    finally:
        holder.stdin.close()
        holder.wait(timeout=10)
        if waiter and waiter.poll() is None:
            waiter.kill()
            waiter.wait()


week = "where id=(select (job).weekly_id from reminder_fixture.saved_job)"
compete("update nikcar_weekly_rent set paid_amount=amount_due " + week + " returning 'paid';",
        "paid", "suppressed")
check(run(count), "0")
run("update nikcar_weekly_rent set paid_amount=3500 " + week + ";")
compete(attempt, "simulated", "duplicate")
check(run(count), "1")
# A new connection retrying after a lost commit acknowledgement.
check(run(attempt), "duplicate")
check(run(count), "1")
check(run("select outstanding from reminder_fixture.simulations s join reminder_fixture.saved_job t on (t.job).call_seq=s.call_seq;"), "2000.00")
print("Concurrent payment suppressed; competing attempts and post-commit retry recorded one simulation.")

# A later dispute inserted during selection also invalidates the cached job.
run("""
insert into reminder_fixture.calls(debt_id,outcome,follow_up_at)
select id,'contacted',clock_timestamp()-interval '1 second' from reminder_fixture.race_target;
update reminder_fixture.saved_job set job=(
 select c from reminder_fixture.dispatch_candidates c
 join reminder_fixture.race_target t on t.id=c.debt_id
);
""")
compete("insert into reminder_fixture.calls(debt_id,outcome) "
        "select id,'disputed' from reminder_fixture.race_target returning 'disputed';",
        "disputed", "stale")
check(run(count), "0")
print("Concurrent dispute invalidated the selected job.")
