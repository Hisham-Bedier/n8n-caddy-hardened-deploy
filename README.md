# Hardening an Exposed n8n Deployment (Docker + Postgres + Caddy)

[![Validate](https://github.com/Hisham-Bedier/n8n-caddy-hardened-deploy/actions/workflows/validate.yaml/badge.svg)](https://github.com/Hisham-Bedier/n8n-caddy-hardened-deploy/actions/workflows/validate.yaml)

A case study and reusable config for replacing an insecure, ad-hoc n8n
container with a properly hardened Docker Compose stack: authenticated,
HTTPS-only, backed by Postgres instead of SQLite, and verified — not
assumed — to actually recover from a crash and persist state.

## The situation found on recon

Before any of this was built, an n8n container was already running,
started by hand rather than via Compose:

- **No authentication at all.** `showSetupOnFirstLoad: true` — the instance
  had never had an owner account claimed.
- **Plain HTTP**, `N8N_SECURE_COOKIE=false`, webhook URL pointing at a bare
  public IP.
- **SQLite**, not Postgres — no `DB_TYPE` set, so it silently defaulted.
- The checked-in compose file for this instance mapped the n8n port to
  **all interfaces** (`5678:5678`), not loopback. Re-running that file as-is
  would have made an unauthenticated instance publicly reachable over plain
  HTTP — a landmine, found before it was tripped.

**Decision:** rebuild clean rather than migrate in place. There was no
workflow data worth preserving, and the existing setup had four independent
security defects — reusing it "as is" would have just carried all of them
forward.

## What this hardens

### 1. The owner-account race condition
n8n's owner setup is first-come-first-served: whoever calls the setup
endpoint first claims the instance. If the instance is reachable at all
before an owner is claimed — even briefly, even just on localhost before a
reverse proxy exists — that's a real exposure window. `scripts/claim-owner-account.sh`
closes it immediately after the stack comes up healthy, generating a
strong password server-side and verifying the setup gate actually closed
(`showSetupOnFirstLoad` flips to `false`) before anything is made
internet-facing.

### 2. Loopback-only binding + reverse proxy
`docker-compose.yml` binds n8n to `127.0.0.1:5678` only — Caddy
(`Caddyfile`) is the sole path in, terminating TLS and forcing an
HTTP→HTTPS redirect.

**Gotcha documented here because it cost real debugging time:** if a Caddy
site block doesn't explicitly `bind` to the server's public IP, and another
site on the same box already does, Caddy's default of listening on all
interfaces collides with it (`listen tcp :443: bind: address already in
use`) and the reload fails. Fix: bind every site block on a multi-site box
to the same explicit IP so they share one server group.

### 3. Postgres instead of SQLite
`DB_TYPE=postgresdb` against a dedicated `postgres:16-alpine` service with
a healthcheck gate (`depends_on: condition: service_healthy`) — verified by
watching n8n run its full migration set against Postgres on first boot, not
just by checking the env var was set.

### 4. Verified, not assumed
Two things that are easy to write down and never actually test:

- **Crash recovery.** `scripts/verify-restart-policy.sh` — the only valid
  way to test `restart: unless-stopped` for real is to kill the container's
  process at the host OS level, not through the Docker CLI. `docker kill` /
  `docker stop` are treated as *intentional* stops and correctly don't
  trigger a restart; `docker exec ... kill -9 1` does nothing, because
  signals sent to PID 1 from inside its own PID namespace are specially
  exempted by the kernel. The script documents why and does it the way that
  actually proves the policy works.
- **State persistence.** Confirmed `showSetupOnFirstLoad` stayed `false`
  across both a simulated crash and a full container recreate — proving
  owner/auth state is genuinely Postgres-backed, not sitting in memory.

## Structure

```
.github/workflows/validate.yaml       # CI: ShellCheck, compose validation, loopback-bind and image-pin guards
docker-compose.yml                    # n8n + Postgres, loopback-only, healthcheck-gated, pinned n8n version
Caddyfile                             # HTTPS reverse proxy, explicit bind
scripts/claim-owner-account.sh        # close the owner-setup race before going live
scripts/verify-restart-policy.sh      # prove crash recovery at the OS level, not the CLI level
```

## Usage

```bash
cp .env.example .env   # fill in a real Postgres password, your domain and the n8n version you tested
docker compose up -d
./scripts/claim-owner-account.sh you@example.com First Last
# point DNS + Caddy at this host, then:
./scripts/verify-restart-policy.sh
```
