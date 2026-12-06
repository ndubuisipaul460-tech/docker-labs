#!/usr/bin/env bash
# Lab 01: images, containers and volumes.
# Run from the repo root:  bash 01-basics/basics.sh
set -euo pipefail
export MSYS_NO_PATHCONV=1   # stop Git Bash on Windows rewriting /paths

step() { echo; echo "=== $* ==="; }

step "1. Pull an image (a read-only template)"
docker pull nginx:alpine
docker image ls nginx:alpine

step "2. Image layers: each Dockerfile instruction adds one"
docker image history --format '{{.CreatedBy}}' nginx:alpine | head -5

step "3. Run a container (a running copy of the image) on host port 8081"
docker rm -f lab01-web >/dev/null 2>&1 || true
docker run -d --name lab01-web -p 8081:80 nginx:alpine
sleep 2
docker ps --filter name=lab01-web --format 'table {{.Names}}\t{{.Status}}\t{{.Ports}}'

step "4. Talk to it from the host"
# -I asks only for the headers; the first line is the HTTP status
curl -sI http://localhost:8081 | head -1

step "5. Look inside the running container"
docker exec lab01-web sh -c 'hostname; cat /etc/os-release | head -1'

step "6. Logs (nginx writes access logs to stdout)"
docker logs --tail 2 lab01-web

step "7. Containers are disposable: remove it"
docker rm -f lab01-web

step "8. Volumes keep data after a container is gone"
docker volume rm lab01-data >/dev/null 2>&1 || true
docker volume create lab01-data
docker run --rm -v lab01-data:/data alpine sh -c 'echo "written at $(date -u +%H:%M:%S)" > /data/note.txt'
echo "First container is gone. A new container reads the same volume:"
docker run --rm -v lab01-data:/data alpine cat /data/note.txt

step "9. Without a volume, data dies with the container"
docker run --rm alpine sh -c 'echo hello > /tmp/x.txt'
docker run --rm alpine sh -c 'cat /tmp/x.txt 2>&1 || true'

step "Clean up"
docker volume rm lab01-data
echo "Done."
