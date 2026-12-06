#!/usr/bin/env bash
# Lab 02: bridge vs host vs none network modes.
# Run from the repo root:  bash 02-network-modes/network-modes.sh
set -uo pipefail
export MSYS_NO_PATHCONV=1

# For each mode: show the interfaces the container sees, its default route,
# and whether it can reach the internet (ping 1.1.1.1).
show() {
  local mode=$1
  echo
  echo "=== --network $mode ==="
  docker run --rm --network "$mode" alpine sh -c '
    echo "interfaces:"; ip -o -4 addr | awk "{print \"  \" \$2, \$4}" | head -6
    echo "default route: $(ip route | grep default || echo none)"
    if ping -c1 -W2 1.1.1.1 >/dev/null 2>&1; then echo "internet: REACHABLE"; else echo "internet: NOT reachable"; fi'
}

show bridge
show host
show none

echo
echo "=== user-defined bridge: containers find each other by name ==="
docker network rm lab02-net >/dev/null 2>&1 || true
docker network create lab02-net >/dev/null
docker run -d --rm --name lab02-a --network lab02-net alpine sleep 30 >/dev/null
docker run --rm --network lab02-net alpine ping -c1 -W2 lab02-a | head -2
echo
echo "=== default bridge: no name lookup between containers ==="
docker run -d --rm --name lab02-b alpine sleep 30 >/dev/null
docker run --rm alpine ping -c1 -W2 lab02-b 2>&1 | head -1
docker rm -f lab02-a lab02-b >/dev/null
docker network rm lab02-net >/dev/null
echo
echo "Done."
