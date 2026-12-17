#!/usr/bin/env bash
# End to end: builds the real container, starts it against a fake uni API, checks the HTTP behaviour.
# Needs Docker. Uses its own compose project, port and throwaway .env values; touches nothing else.
set -euo pipefail
cd "$(dirname "$0")/.."

PROJECT=mcillm-e2e
PORT=${E2E_PORT:-4099}
FAKE=$PROJECT-fake
export UNI_API_BASE=http://$FAKE:9000 UNI_API_KEY=e2e-secret UNI_CLIENT_ID=e2e-client PORT=$PORT
dc() { docker compose -p "$PROJECT" "$@"; }
cleanup() { docker rm -f "$FAKE" >/dev/null 2>&1 || true; dc down >/dev/null 2>&1 || true; }
trap cleanup EXIT

fail() { echo "FAIL: $*"; dc logs --tail 20 2>&1 | cut -c1-200; exit 1; }
check() { # check "<name>" "<actual>" "<expected substring>"
  case "$2" in *"$3"*) echo "ok   $1" ;; *) fail "$1: expected '$3' in: $2" ;; esac
}

dc up -d --build >/dev/null 2>&1
# the fake runs on the LiteLLM base image (already pulled by the build above)
docker run -d --name "$FAKE" --network "${PROJECT}_default" --network-alias "$FAKE" \
  -v "$PWD/tests/fake_uni.py:/fake_uni.py:ro" --entrypoint python "$(grep '^FROM ' Dockerfile | cut -d' ' -f2)" /fake_uni.py >/dev/null

for _ in $(seq 1 60); do curl -sf "localhost:$PORT/v1/models" >/dev/null && break; sleep 3; done
curl -sf "localhost:$PORT/v1/models" >/dev/null || fail "proxy did not start"

H='Content-Type: application/json'
URL=localhost:$PORT
reply() { python3 -c "import sys,json;d=json.load(sys.stdin);print(d['choices'][0]['message']['content'])"; }

models=$(curl -s "$URL/v1/models" | python3 -c "import sys,json;print(len(json.load(sys.stdin)['data']))")
check "lists 11 models" "$models" "11"

out=$(curl -s "$URL/v1/chat/completions" -H "$H" -d '{"prompt":"hi"}' | reply)
check "prompt only: default model + user role" "$out" '"model":"gpt-4o","messages":[{"role":"user","content":"hi"}]'

out=$(curl -s "$URL/v1/chat/completions" -H "$H" -d '{"model":"gpt-5","prompt":"hi","system":"s"}' | reply)
check "system + explicit model" "$out" '"model":"gpt-5","messages":[{"role":"system","content":"s"},{"role":"user","content":"hi"}]'

out=$(curl -s "$URL/v1/chat/completions" -H "$H" -d '{"model":"gpt-4o","messages":[{"role":"assistant","content":"a"},{"role":"user","content":"u"}]}' | reply)
check "full OpenAI request unchanged" "$out" '[{"role":"assistant","content":"a"},{"role":"user","content":"u"}]'

tmp=$(mktemp -d); echo HELLO-DOC > "$tmp/doc.txt"
out=$(curl -s -X POST "$URL/api/v1/knowledge-base/kb-1/files" -F "file=@$tmp/doc.txt")
check "upload: path forwarded" "$out" '"path": "/api/v1/knowledge-base/kb-1/files"'
check "upload: client id injected" "$out" '"client_id": "e2e-client"'
check "upload: secret injected" "$out" '"client_secret": "e2e-secret"'
check "upload: multipart + file body" "$out" '"content_type": "multipart/form-data", "filename_seen": true, "payload_seen": true'
rm -rf "$tmp"

out=$(curl -s -X POST "$URL/uni/api/v1/knowledge-base/kb-1/ingest")
check "/uni: path mapped to uni API" "$out" '"path": "/api/v1/knowledge-base/kb-1/ingest"'
check "/uni: credentials injected" "$out" '"client_secret": "e2e-secret"'
out=$(curl -s -X DELETE "$URL/uni/api/v1/anything/else")
check "/uni: any method and path" "$out" '"method": "DELETE", "path": "/api/v1/anything/else"'
out=$(curl -s -X POST "$URL/uni/api/v1/ingest?kb=kb-1")
check "/uni: query string kept" "$out" '/api/v1/ingest?kb=kb-1'

stream=$(curl -sN "$URL/v1/chat/completions" -H "$H" -d '{"prompt":"hi","stream":true}')
check "stream: SSE data chunk" "$stream" 'data: {'
check "stream: ends with [DONE]" "$stream" 'data: [DONE]'

echo "all e2e checks passed"
