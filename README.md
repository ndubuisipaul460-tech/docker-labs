# docker-labs

![tests](https://github.com/ndubuisipaul460-tech/docker-labs/actions/workflows/tests.yml/badge.svg)

Docker from the basics to a small production-style stack, built and tested on my own Windows laptop.

## What this lab proves

I can run and explain containers, images, volumes and the three Docker network modes. I can build a three-tier app (nginx, Python API, PostgreSQL) where the database sits on an internal network that the web tier cannot reach. I harden every container and I prove the design with a test script, not just a diagram. The test also catches it when I break the design on purpose.

## Architecture

```mermaid
flowchart LR
    user([Browser / curl]) -->|":8080 (only published port)"| web

    subgraph frontend["frontend network"]
        web["web<br/>nginx-unprivileged<br/>uid 101"]
        api["api<br/>Flask + gunicorn<br/>uid 10001"]
    end

    subgraph backend["backend network (internal: true)"]
        api2(("api"))
        db[("db<br/>PostgreSQL 17<br/>uid 70")]
    end

    web -->|"/api/* → api:5000"| api
    api --- api2
    api2 -->|"db:5432"| db
    web -. "blocked: no route, no DNS" .-x db
    db -. "blocked: no internet" .-x internet([Internet])
```

- `web` is only on **frontend**. `db` is only on **backend**. Only `api` is on both.
- `backend` is `internal: true`, so it has no gateway to the outside world.
- Only port 8080 is published to the host. The database port is not.

## Repository layout

```
01-basics/basics.sh                 images, containers, logs, exec, volumes
02-network-modes/network-modes.sh   bridge vs host vs none, container DNS
03-three-tier/
  compose.yaml                      the stack, networks, hardening, limits
  nginx/nginx.conf                  reverse proxy, runs as non-root on 8080
  api/app.py, Dockerfile            Flask notes API, non-root, healthcheck
  db/init.sql                       creates the notes table
  .env.example                      copy to .env and set a password
tests/test-segmentation.sh          23 checks: allowed paths, blocked paths, hardening
```

## Prerequisites

- Docker Desktop with the WSL2 backend (tested with Docker Engine 29.10, Compose v5.8)
- Hardware virtualization turned on in the BIOS/UEFI (see the Troubleshooting log)
- Git Bash on Windows, or any Linux/macOS shell
- Python only if you want to generate a random password (any method is fine)

## How to run it

```bash
git clone https://github.com/ndubuisipaul460-tech/docker-labs.git
cd docker-labs

# Lab 01 and 02: short scripts, they clean up after themselves
bash 01-basics/basics.sh
bash 02-network-modes/network-modes.sh

# Lab 03: the three-tier stack
cd 03-three-tier
cp .env.example .env          # then set your own POSTGRES_PASSWORD in .env
docker compose up -d --build
docker compose ps
curl -s localhost:8080/api/health
curl -s -X POST -H 'Content-Type: application/json' -d '{"text":"hello"}' localhost:8080/api/notes
curl -s localhost:8080/api/notes
cd ..
```

Stop it with `docker compose down` (keeps the data) or `docker compose down -v` (deletes the database volume too).

## How to test it

```bash
bash tests/test-segmentation.sh
```

The same test runs in GitHub Actions on every push (see the badge at the top): it builds the stack on Ubuntu, waits for the healthchecks, and runs all 23 checks.

Real output from my laptop:

```
Database IP on the backend network: 172.19.0.2

[1] Allowed paths
  PASS  host -> web -> api -> db (GET /api/health returns status ok)
  PASS  web container can reach the API (api:5000)
  PASS  API container can reach the database (db:5432)  [positive control]

[2] Blocked paths
  PASS  web container cannot resolve the name 'db'
  PASS  web container cannot reach the database by IP (172.19.0.2:5432)
  PASS  a new container on the frontend network cannot reach db:5432
  PASS  database cannot reach the internet (backend is internal)
  PASS  database port 5432 is not published on the host

[3] Hardening
  PASS  docker-labs-web-1 runs as non-root (uid 101)
  PASS  docker-labs-web-1 root filesystem is read-only
  PASS  docker-labs-web-1 healthcheck is healthy
  PASS  docker-labs-web-1 has a memory limit (64 MiB)
  PASS  docker-labs-web-1 drops all Linux capabilities
  PASS  docker-labs-api-1 runs as non-root (uid 10001)
  ...
  PASS  docker-labs-db-1 drops all Linux capabilities

Result: 23 passed, 0 failed
```

### Why I trust the "blocked" tests

A "blocked" test passes when its command fails. That is dangerous: it would also pass if the tool was missing. So I checked the real errors:

- `nslookup db` from web answers **NXDOMAIN**. The web tier cannot even see the name.
- `nc` from web **works** to `api:5000` (exit 0) but **fails** to the database IP (exit 1). The tool is fine; the path is blocked.
- `wget` from the database to 1.1.1.1 says **Network unreachable**.

### Breaking it on purpose

I connected the web container to the backend network and ran the test again:

```
docker network connect docker-labs_backend docker-labs-web-1
[2] Blocked paths
  FAIL  web container cannot resolve the name 'db'
  FAIL  web container cannot reach the database by IP (172.18.0.2:5432)
  ...
Result: 21 passed, 2 failed
```

After `docker network disconnect` it went back to 23 passed. The test catches a real mistake.

## What each lab shows

**01-basics** - an image is a read-only template, a container is a running copy. The nginx log showed the request coming from `172.17.0.1`, the bridge gateway. A file written to a named volume was still there in a new container; a file written without a volume was gone.

**02-network-modes** - real output:

```
=== --network bridge ===
  lo 127.0.0.1/8
  eth0 172.17.0.2/16
default route: default via 172.17.0.1 dev eth0
internet: REACHABLE

=== --network host ===
  lo 127.0.0.1/8
  services1 192.168.65.6/32
  eth0 192.168.65.3/24
  docker0 172.17.0.1/16
internet: REACHABLE

=== --network none ===
  lo 127.0.0.1/8
default route: none
internet: NOT reachable

=== user-defined bridge: containers find each other by name ===
64 bytes from 172.18.0.2: seq=0 ttl=64 time=0.154 ms

=== default bridge: no name lookup between containers ===
ping: bad address 'lab02-b'
```

On Docker Desktop, "host" means the small Linux VM (192.168.65.x), not Windows itself.

**03-three-tier hardening, per service**

| Setting | Why |
|---|---|
| `read_only: true` + `tmpfs` for /tmp | An attacker cannot change binaries or drop files on disk |
| non-root user (101, 10001, 70) | A break-out from the app is not root |
| `cap_drop: [ALL]` | No Linux capabilities the app does not need |
| `no-new-privileges` | setuid binaries cannot raise privileges |
| memory, CPU and pids limits | One service cannot starve the others |
| healthchecks + `depends_on: service_healthy` | db starts first, then api, then web |
| password only in `.env` (gitignored) | No secrets in the repo |

## Troubleshooting log

Real problems I hit while building this, and how I fixed them.

1. **Docker would not start: "Virtualization Enabled In Firmware: No".** Docker Desktop needs WSL2, and WSL2 needs VT-x. I enabled it in the BIOS but the change did not save. On my HP laptop I set `Virtualization Technology (VTx)` to Enable through HP's BIOS WMI interface from an admin PowerShell, then restarted. After that `systeminfo` said "A hypervisor has been detected".
2. **`wsl --install` hung at 0.0%.** The default download from the Microsoft Store never started. `wsl --install --web-download --no-distribution` downloads from GitHub instead and worked.
3. **curl exited with code 23 (write error) in basics.sh.** I set `MSYS_NO_PATHCONV=1` so Git Bash stops rewriting paths like `/data` in docker commands. That also stopped it translating `-o /dev/null` for the Windows build of curl, which has no `/dev/null`. Fix: `curl -sI ... | head -1` to print only the status line.
4. **`ip -br addr` printed a usage message.** Alpine uses BusyBox, whose `ip` has no `-br`. Fix: `ip -o -4 addr`.
5. **Compose refused to start: "can't set distinct values on 'pids_limit' and 'deploy.resources.limits.pids'".** You cannot use both. Fix: put the limit inside `deploy.resources.limits.pids`.
6. **The API became unhealthy the next day.** Gunicorn workers kept exiting with code 1 and the healthcheck timed out. There was no Python error. `docker stats` showed 104 MiB of a 128 MiB limit, and `/sys/fs/cgroup/memory.events` showed `max 19`: the container hit its memory ceiling 19 times. Raising the limit to 256 MiB with `docker update` made it healthy at once (about 94 MiB used), so I changed it in `compose.yaml`. Lesson: set limits from measured usage plus headroom, not a guess.
7. **My own test gave a false PASS.** When the web container was stopped, `id -u` returned nothing and the test printed `PASS ... runs as non-root (uid )`. An empty result is not "non-root". Fix: an empty uid or a stopped container now fails. I proved it by stopping web: the test reported 5 failures instead of passing.

## What I learned

- Network segmentation in Docker is just like VLANs and firewall zones: put each tier only on the networks it needs, and the database cannot be reached from the front end.
- `internal: true` also removes the internet route, which is good for a database.
- A test that expects failure must be checked: make sure it fails for the right reason, and break the system on purpose to see the test catch it.
- Resource limits need real numbers. Too tight is as bad as none: it caused random crashes that only showed up as a failing healthcheck.
- Docker Desktop on Windows has its own quirks (WSL2, the VM behind "host" mode, Git Bash path rewriting) that matter when you troubleshoot.
