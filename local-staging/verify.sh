#!/usr/bin/env bash
# Synthetic local stack only. No database URLs or external Docker contexts.
set -euo pipefail
cd "$(dirname "$0")"
unset COMPOSE_FILE COMPOSE_PROJECT_NAME
[[ "${DOCKER_HOST:-unix://}" == unix://* ]]
[[ $(docker context inspect --format '{{.Endpoints.docker.Host}}') == unix://* ]]
compose() { docker compose -f compose.yaml "$@"; }
for net in fleet taxi; do
  [[ $(docker network inspect "nikcar-local_$net" --format '{{.Internal}}') == true ]]
done
[[ $(compose port ingress 8000) == 127.0.0.1:18761 ]]
for svc in fleet-db taxi-db rest web; do
  [[ -z $(docker port "$(compose ps -q "$svc")") ]]
done
compose exec -T web python - <<'PY'
from pathlib import Path
assert not Path('/srv/fleet/config.js').exists()
assert not any(x.split()[1]=='00000000' for x in Path('/proc/net/route').read_text().splitlines()[1:])
PY
python3 - <<'PY'
import json,urllib.request as http, urllib.error
base='http://127.0.0.1:18761'
local=http.build_opener(http.ProxyHandler({}))
def call(path,method='GET',origin=base):
    req=http.Request(base+path,method=method,headers={'Origin':origin,'Content-Type':'application/json'})
    try:
        with local.open(req,timeout=6) as res:
            return res.status,res.read()
    except urllib.error.HTTPError as e:
        return e.code,b''
assert json.loads(call('/health')[1])['environment']=='local-synthetic'
assert call('/config.js')[0]==404
assert call('/telegram/webhook','POST')[0] in [404,405]
assert call('/taxi','POST','https://example.invalid')[0]==403
assert call('/rest/v1/payment_claims','POST')[0]==403
assert call('/rest/v1/nikcar_weekly_rent','PATCH')[0]==403
assert b'TEST-01' in call('/rest/v1/cars')[1]
assert b'supabase.co/' not in call('/app.js')[1]
assert b'TAXI' in call('/taxi')[1]
assert call('/reminders')[0]==200
assert call('/rest/v1/rpc/nikcar_debt_calls_overview_v1','POST','https://example.invalid')[0]==403
rpc=base+'/rest/v1/rpc/nikcar_debt_calls_overview_v1'
req=http.Request(rpc,method='POST',headers={'Origin':base,'Content-Type':'application/json'},
  data=json.dumps(dict(p_days=30,p_limit=60,p_outcome='all')).encode())
with local.open(req,timeout=5) as response:
    overview=json.load(response)
    assert 'followstats' in overview
    assert all(x['outstanding']>0 for x in overview['followups'])
PY
compose exec -T fleet-db psql -X -U postgres -d fleet_fixture -v ON_ERROR_STOP=1 < reminders.test.sql
compose exec -T fleet-db psql -X -U postgres -d fleet_fixture -v ON_ERROR_STOP=1 < dispatch.test.sql
# Rehearse restore in fresh disposable databases only. Never restore over a source.
for app in fleet taxi; do
  service=$app-db
  db=${app}_fixture
  dest=check_${app}_$$
  run() { compose exec -T "$service" "$@"; }
  [[ $(run psql -U postgres -Atq -d "$db" -c 'select current_database()') == "$db" ]]
  if [[ $app == fleet ]]; then
    query="select count(*),sum(amount_due),sum(paid_amount) from nikcar_weekly_rent; select count(*) from cars; select count(*),sum(outstanding) from reminder_fixture.queue; select count(*),sum(outstanding) from reminder_fixture.simulations; select count(*) from reminder_fixture.dispatch_candidates; select count(*) from pg_policies where tablename='cars'; select has_table_privilege('fleet_viewer','payment_claims','INSERT');"
  else
    query="select count(*),coalesce(sum(base_price),0) from nikcar_taxi.orders; select count(*) from nikcar_taxi.settings; select count(*) from nikcar_taxi.users;"
  fi
  manifest() { run psql -U postgres -Atq -v ON_ERROR_STOP=1 -d "$1" -c "$query"; }
  before=$(manifest "$db")
  run createdb -U postgres -T template0 "$dest"
  trap 'run dropdb -U postgres "$dest"' EXIT
  run pg_dump -U postgres -Fc -d "$db" | run pg_restore -U postgres --exit-on-error --single-transaction -d "$dest"
  [[ -n "$before" && "$before" == "$(manifest "$dest")" && "$before" == "$(manifest "$db")" ]]
  if [[ $app == fleet ]]; then [[ "$before" == *f ]]; fi
  if [[ $app == fleet ]]; then
    run psql -X -U postgres -d "$dest" -v ON_ERROR_STOP=1 -c "set time zone 'UTC'" -f - < cutover-monday.test.sql
    [[ $(manifest "$dest") == "$before" ]]
    python3 dispatch.race.py "$dest"
    [[ $(manifest "$db") == "$before" ]]
  fi
  run dropdb -U postgres "$dest"
  trap - EXIT
  echo "$app: synthetic recovery and source comparison passed"
done
