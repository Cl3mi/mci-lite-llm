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

# retries: a 403 must hit the uni API exactly once (it bans IPs after repeated auth failures); a 500 at most twice
# asks the fake directly (not through the proxy, whose /uni route the breaker may pause)
count() { docker exec "$FAKE" python -c "import urllib.request as u,json;print(json.load(u.urlopen(u.Request('http://127.0.0.1:9000/api/v1/count',b'')))['chat'])"; }
before=$(count)
code=$(curl -s -o /dev/null -w '%{http_code}' "$URL/v1/chat/completions" -H "$H" -d '{"prompt":"FORCE-403"}')
check "403 from uni is passed on (not 200)" "$code" "403"
check "403 is not retried" "$(( $(count) - before ))" "1"
before=$(count)
code=$(curl -s -o /dev/null -w '%{http_code}' "$URL/v1/chat/completions" -H "$H" -d '{"prompt":"FORCE-500"}')
check "500 from uni is an error" "$code" "500"
[ "$(( $(count) - before ))" -le 2 ] && echo "ok   500 is retried at most once" || fail "500 retried $(( $(count) - before )) times"

# allowlist: LiteLLM's admin/info routes are not reachable, the health endpoints are
for p in /model/info /settings /routes /ui /docs /openapi.json /key/generate /health; do
  check "blocked $p" "$(curl -s -o /dev/null -w '%{http_code}' "$URL$p")" "404"
done
check "liveliness reachable" "$(curl -s -o /dev/null -w '%{http_code}' "$URL/health/liveliness")" "200"

# healthcheck defined in compose turns healthy
for _ in $(seq 1 40); do
  st=$(docker inspect -f '{{.State.Health.Status}}' "$(dc ps -q mci-lite-llm)" 2>/dev/null || true)
  [ "$st" = healthy ] && break; sleep 3
done
check "container healthcheck" "$st" "healthy"

# runs unprivileged
check "runs as non-root" "$(docker exec "$(dc ps -q mci-lite-llm)" id -u)" "1000"

# circuit breaker: the 403 above was failure 1 of 3; two more open it, then no call reaches the uni API
curl -s -o /dev/null "$URL/v1/chat/completions" -H "$H" -d '{"prompt":"FORCE-403"}'
curl -s -o /dev/null -X POST "$URL/uni/api/v1/FORCE-403"
before=$(count)
resp=$(curl -s -w ' HTTP%{http_code}' "$URL/v1/chat/completions" -H "$H" -d '{"prompt":"hi"}')
check "breaker open: chat fails fast with 503" "$resp" "HTTP503"
check "breaker open: message explains the pause" "$resp" "paused"
check "breaker open: nothing reached the uni API" "$(( $(count) - before ))" "0"
check "breaker open: /uni is paused too" "$(curl -s -o /dev/null -w '%{http_code}' -X POST "$URL/uni/api/v1/ingest")" "503"
check "breaker open: local routes still work" "$(curl -s -o /dev/null -w '%{http_code}' "$URL/v1/models")" "200"
dc restart >/dev/null 2>&1
for _ in $(seq 1 40); do curl -sf "$URL/v1/models" >/dev/null && break; sleep 3; done
check "restart resets the breaker" "$(curl -s "$URL/v1/chat/completions" -H "$H" -d '{"prompt":"hi"}' | reply)" "ECHO"

stream=$(curl -sN "$URL/v1/chat/completions" -H "$H" -d '{"prompt":"hi","stream":true}')
check "stream: SSE data chunk" "$stream" 'data: {'
check "stream: ends with [DONE]" "$stream" 'data: [DONE]'

echo "all e2e checks passed"
