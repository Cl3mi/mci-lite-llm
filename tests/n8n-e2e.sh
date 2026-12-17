#!/usr/bin/env bash
# n8n end to end: real n8n (compose.n8n.yml) -> proxy -> fake uni API. Runs the demo workflow, which uses both the
# HTTP Request node and the OpenAI Chat Model node. Needs Docker and pulls the n8n image (~1 GB) on first use.
set -euo pipefail
cd "$(dirname "$0")/.."

PROJECT=mcillm-n8n-e2e
export COMPOSE_PROJECT_NAME=$PROJECT
FAKE=$PROJECT-fake
export UNI_API_BASE=http://$FAKE:9000 UNI_API_KEY=e2e-secret UNI_CLIENT_ID=e2e-client PORT=${E2E_PORT:-4098} N8N_PORT=${E2E_N8N_PORT:-5698}
dc() { docker compose -f docker-compose.yml -f compose.n8n.yml "$@"; }
cleanup() { docker rm -f "$FAKE" >/dev/null 2>&1 || true; dc down -v >/dev/null 2>&1 || true; }
trap cleanup EXIT
fail() { echo "FAIL: $*"; dc logs --tail 20 2>&1 | cut -c1-200; exit 1; }

dc up -d --build >/dev/null 2>&1
docker run -d --name "$FAKE" --network "${PROJECT}_default" --network-alias "$FAKE" \
  -v "$PWD/tests/fake_uni.py:/fake_uni.py:ro" --entrypoint python "$(grep '^FROM ' Dockerfile | cut -d' ' -f2)" /fake_uni.py >/dev/null

# the same script a user runs (waits for n8n itself)
scripts/n8n-setup.sh >/dev/null 2>&1 || fail "scripts/n8n-setup.sh"
echo "ok   n8n-setup.sh imported credential and workflow"

run() { # run [extra docker -e flags]: execute the demo workflow, print "node status echo" per node
  dc exec -T -e N8N_RUNNERS_BROKER_PORT=5680 "$@" n8n n8n execute --id=mci-llm-demo 2>&1 | python3 -c '
import sys, json
raw = sys.stdin.read()
d = json.JSONDecoder().raw_decode(raw[raw.index("====\n") + 5:].lstrip())[0]["data"]["resultData"]
for name, runs in d["runData"].items():
    r = runs[0]
    print(name, r["executionStatus"], "ECHO" in json.dumps(r.get("data") or {}))'
}
out=$(run)
for node in "HTTP: prompt only" "MCI LLM Chat Model" "Chain: OpenAI Chat Model"; do
  case "$out" in *"$node success True"*) echo "ok   n8n node works: $node" ;; *) fail "n8n node '$node': $out" ;; esac
done

# documents the README claim: with n8n's default SSRF protection the proxy is unreachable
out=$(run -e N8N_SSRF_PROTECTION_ENABLED=true || true)   # n8n exits non-zero when a node fails
case "$out" in *"HTTP: prompt only error"*) echo "ok   n8n default SSRF protection blocks the proxy (as documented)" ;; *) fail "expected SSRF block: $out" ;; esac
echo "all n8n e2e checks passed"
