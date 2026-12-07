#!/usr/bin/env bash
# Proves the three-tier stack is segmented and hardened.
# Start the stack first:  (cd 03-three-tier && docker compose up -d --build)
# Then run from the repo root:  bash tests/test-segmentation.sh
set -uo pipefail
export MSYS_NO_PATHCONV=1

WEB=docker-labs-web-1
API=docker-labs-api-1
DB=docker-labs-db-1
pass=0; fail=0

ok()  { echo "  PASS  $*"; pass=$((pass+1)); }
bad() { echo "  FAIL  $*"; fail=$((fail+1)); }
# expect_ok "description" command...   -> PASS if the command succeeds
expect_ok()   { local d=$1; shift; if "$@" >/dev/null 2>&1; then ok "$d"; else bad "$d"; fi; }
# expect_fail "description" command... -> PASS if the command FAILS
expect_fail() { local d=$1; shift; if "$@" >/dev/null 2>&1; then bad "$d"; else ok "$d"; fi; }

DB_IP=$(docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' "$DB")
echo "Database IP on the backend network: $DB_IP"

echo
echo "[1] Allowed paths"
expect_ok "host -> web -> api -> db (GET /api/health returns status ok)" \
  sh -c "curl -s --max-time 5 http://localhost:8080/api/health | grep -q '\"status\":\"ok\"'"
expect_ok "web container can reach the API (api:5000)" \
  docker exec "$WEB" wget -q -T 3 -O /dev/null http://api:5000/api/health
expect_ok "API container can reach the database (db:5432)  [positive control]" \
  docker exec "$API" python -c "import socket; socket.create_connection(('db', 5432), timeout=3)"

echo
echo "[2] Blocked paths"
expect_fail "web container cannot resolve the name 'db'" \
  docker exec "$WEB" nslookup db 127.0.0.11
expect_fail "web container cannot reach the database by IP ($DB_IP:5432)" \
  docker exec "$WEB" nc -z -w 3 "$DB_IP" 5432
expect_fail "a new container on the frontend network cannot reach db:5432" \
  docker run --rm --network docker-labs_frontend alpine nc -z -w 3 db 5432
expect_fail "database cannot reach the internet (backend is internal)" \
  docker exec "$DB" wget -q -T 3 -O /dev/null http://1.1.1.1
expect_fail "database port 5432 is not published on the host" \
  sh -c "docker port $DB | grep -q 5432"

echo
echo "[3] Hardening"
for c in "$WEB" "$API" "$DB"; do
  uid=$(docker exec "$c" id -u 2>/dev/null)
  # an empty uid means the container is not running: that must FAIL, not pass
  if [ -n "$uid" ] && [ "$uid" != "0" ]; then ok "$c runs as non-root (uid $uid)"; else bad "$c runs as root or is not running (uid '$uid')"; fi
  # check the container is running first, so a stopped container cannot "pass"
  if [ "$(docker inspect -f '{{.State.Running}}' "$c")" = "true" ]; then
    expect_fail "$c root filesystem is read-only" docker exec "$c" touch /should-fail
  else
    bad "$c is not running"
  fi
  health=$(docker inspect -f '{{.State.Health.Status}}' "$c")
  if [ "$health" = "healthy" ]; then ok "$c healthcheck is healthy"; else bad "$c health is '$health'"; fi
  mem=$(docker inspect -f '{{.HostConfig.Memory}}' "$c")
  if [ "$mem" -gt 0 ]; then ok "$c has a memory limit ($((mem/1024/1024)) MiB)"; else bad "$c has no memory limit"; fi
  caps=$(docker inspect -f '{{.HostConfig.CapDrop}}' "$c")
  if [ "$caps" = "[ALL]" ]; then ok "$c drops all Linux capabilities"; else bad "$c CapDrop is $caps"; fi
done

echo
echo "Result: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
