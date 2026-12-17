#!/usr/bin/env bash
# Checks a RUNNING proxy against the REAL uni API (needs a filled-in .env and `docker compose up -d`).
#   scripts/smoke.sh                      models + one chat call per model (costs a few tokens)
#   scripts/smoke.sh <kb_id> <file>       additionally uploads <file> to that knowledge base (a real write!)
set -uo pipefail
cd "$(dirname "$0")/.."
scripts/check-env.sh || exit 1
set -a; [ -f .env ] && . ./.env; set +a
URL=http://localhost:${PORT:-4000}
H='Content-Type: application/json'
bad=0

curl -sf "$URL/v1/models" >/dev/null || { echo "proxy not reachable at $URL (docker compose up -d)"; exit 1; }

for m in $(grep -E '^  - model_name:' config.yaml | awk '{print $3}'); do
  body=$(jq -n --arg m "$m" '{model:$m,prompt:"Reply with the single word: ok",max_tokens:20}')
  start=$(date +%s)
  out=$(curl -s --max-time 180 "$URL/v1/chat/completions" -H "$H" -d "$body")
  text=$(printf '%s' "$out" | jq -r '.choices[0].message.content // empty' 2>/dev/null)
  if [ -n "$text" ]; then printf 'ok    %-24s %3ss  %s\n' "$m" "$(( $(date +%s) - start ))" "$(printf '%s' "$text" | head -c 40 | tr '\n' ' ')"
  else printf 'FAIL  %-24s %s\n' "$m" "$(printf '%s' "$out" | head -c 160)"; bad=1; fi
done

if [ $# -ge 2 ]; then
  echo "-- upload $2 -> knowledge base $1"
  code=$(curl -s -o /tmp/smoke-upload.out -w '%{http_code}' -X POST "$URL/api/v1/knowledge-base/$1/files" -F "file=@$2")
  echo "HTTP $code: $(head -c 300 /tmp/smoke-upload.out)"; rm -f /tmp/smoke-upload.out
  case "$code" in 2*) ;; *) bad=1 ;; esac
fi
exit $bad
