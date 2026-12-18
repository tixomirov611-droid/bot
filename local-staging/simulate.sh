#!/usr/bin/env bash
# Only local synthetic data. No transport API, service token or recipient.
set -euo pipefail
cd "$(dirname "$0")"
unset COMPOSE_FILE COMPOSE_PROJECT_NAME
[[ "${DOCKER_HOST:-unix://}" == unix://* ]]
[[ $(docker context inspect --format '{{.Endpoints.docker.Host}}') == unix://* ]]
[[ $(docker network inspect nikcar-local_fleet --format '{{.Internal}}') == true ]]
docker compose -f compose.yaml exec -T fleet-db psql -X -U postgres -d fleet_fixture -v ON_ERROR_STOP=1 <<'SQL'
begin isolation level read committed;
set local lock_timeout='3s';
set local statement_timeout='15s';
do $$ begin
 if current_database()<>'fleet_fixture' then raise exception 'fixture required'; end if;
end $$;
with due as materialized (
 select c as job from reminder_fixture.dispatch_candidates c
 order by c.follow_up_at,c.debt_id limit 50
), results as materialized (
 select reminder_fixture.simulate_one(job) as result from due
)
select count(*) as selected, count(*) filter(where result='simulated') as simulated,
 count(*) filter(where result='duplicate') as duplicates,
 count(*) filter(where result in ('suppressed','stale','not_due')) as skipped
from results;
commit;
SQL
