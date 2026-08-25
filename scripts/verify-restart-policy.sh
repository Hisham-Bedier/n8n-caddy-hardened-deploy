#!/usr/bin/env bash
# Proves the container actually recovers from a genuine crash — not just
# that "restart: unless-stopped" is present in the compose file.
#
# Naive ways to "test" this don't actually work:
#   - `docker exec <container> kill -9 1` does nothing: signals sent to PID 1
#     from *inside* its own PID namespace are exempted by the kernel
#     (pid_namespaces(7)) unless the process installs a handler for them.
#   - `docker kill` / `docker stop` from the host are treated by Docker's
#     restart-policy engine as intentional operator stops, not crashes —
#     `unless-stopped` correctly does NOT restart after either, by design.
#
# The only valid way to simulate a real crash: find the container's
# host-level PID and kill -9 it directly at the OS level, bypassing the
# Docker CLI/API entirely.
set -euo pipefail

SERVICE="${1:-n8n}"

CID=$(docker compose ps -q "$SERVICE")
HOST_PID=$(docker inspect --format '{{.State.Pid}}' "$CID")

echo "Container: $CID  Host PID: $HOST_PID"
echo "Killing at the OS level (bypassing Docker) to simulate a real crash..."
sudo kill -9 "$HOST_PID"

sleep 5
NEW_CID=$(docker compose ps -q "$SERVICE")
RESTART_COUNT=$(docker inspect --format '{{.RestartCount}}' "$NEW_CID")
STARTED_AT=$(docker inspect --format '{{.State.StartedAt}}' "$NEW_CID")

echo "RestartCount: $RESTART_COUNT   StartedAt: $STARTED_AT"
echo "Expect RestartCount > 0 and a fresh StartedAt timestamp."
