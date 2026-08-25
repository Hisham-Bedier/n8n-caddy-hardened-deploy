#!/usr/bin/env bash
# n8n's owner-account setup has a first-come-first-served race: whoever hits
# the setup endpoint first claims the instance as owner. If the instance is
# ever reachable (even briefly, even just on localhost before the reverse
# proxy is wired up) before this runs, that window is a real exposure —
# anyone who wins the race owns the instance. Run this immediately after the
# stack comes up healthy, before configuring any public-facing proxy.
set -euo pipefail

OWNER_EMAIL="${1:?usage: claim-owner-account.sh <email> <first-name> <last-name>}"
FIRST_NAME="${2:?first name required}"
LAST_NAME="${3:?last name required}"
PASSWORD="$(openssl rand -base64 32 | tr -d '=+/\n' | head -c 32)"

echo "Claiming owner account for ${OWNER_EMAIL}..."
curl -sf -X POST http://127.0.0.1:5678/rest/owner/setup \
  -H 'Content-Type: application/json' \
  -d "{\"email\":\"${OWNER_EMAIL}\",\"firstName\":\"${FIRST_NAME}\",\"lastName\":\"${LAST_NAME}\",\"password\":\"${PASSWORD}\"}" \
  > /dev/null

echo "Verifying the setup gate is now closed..."
STILL_OPEN=$(curl -sf http://127.0.0.1:5678/rest/settings | grep -o '"showSetupOnFirstLoad":[a-z]*')
echo "$STILL_OPEN"
if [[ "$STILL_OPEN" == *"true"* ]]; then
  echo "FAILED: setup is still open — do not expose this instance." >&2
  exit 1
fi

echo "Owner claimed. Store this password in your secrets manager now — it is not printed again:"
echo "$PASSWORD"
