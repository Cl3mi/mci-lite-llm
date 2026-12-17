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

run() { # run <workflow id> [extra docker -e flags]: execute a workflow, print "node status echo" per node
  local id=$1; shift
  dc exec -T -e N8N_RUNNERS_BROKER_PORT=5680 "$@" n8n n8n execute --id="$id" 2>&1 | python3 -c '
import sys, json
raw = sys.stdin.read()
d = json.JSONDecoder().raw_decode(raw[raw.index("====\n") + 5:].lstrip())[0]["data"]["resultData"]
for name, runs in d["runData"].items():
    r = runs[0]
    print(name, r["executionStatus"], "ECHO" in json.dumps(r.get("data") or {}), json.dumps(r.get("data") or {}))'
}
out=$(run mci-llm-demo)
for node in "HTTP: prompt only" "MCI LLM Chat Model" "Chain: OpenAI Chat Model"; do
  case "$out" in *"$node success True"*) echo "ok   n8n node works: $node" ;; *) fail "n8n node '$node': $out" ;; esac
done

# example workflows (README): each runs and its request reached the uni API as intended
out=$(run mci-example-summarize)
case "$out" in *"Summarize success True"*"Summarize one sentence"*|*"Summarize success True"*"Docker packages"*) echo "ok   example: summarize text" ;; *) fail "example summarize: $out" ;; esac
out=$(run mci-example-http)
case "$out" in *"Answer text success"*"Answer in one short sentence."*"gemini-2.5-pro"*) echo "ok   example: HTTP request (model, system, prompt)" ;; *) fail "example http: $out" ;; esac
out=$(run mci-example-upload)
[[ "$out" == *"Upload success"* && "$out" == *'"filename_seen": true'* && "$out" == *'"payload_seen": true'* ]] \
  && echo "ok   example: upload a document" || fail "example upload: $out"

# documents the README claim: with n8n's default SSRF protection the proxy is unreachable
out=$(run mci-llm-demo -e N8N_SSRF_PROTECTION_ENABLED=true || true)   # n8n exits non-zero when a node fails
case "$out" in *"HTTP: prompt only error"*) echo "ok   n8n default SSRF protection blocks the proxy (as documented)" ;; *) fail "expected SSRF block: $out" ;; esac
echo "all n8n e2e checks passed"
