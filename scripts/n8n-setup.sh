#!/usr/bin/env bash
# Creates the "MCI LLM" credential, the "MCI LLM demo" workflow and the "MCI example: ..." workflows in the n8n started by compose.n8n.yml.
# Safe to re-run (same ids, so it updates instead of duplicating).
set -euo pipefail
cd "$(dirname "$0")/.."
dc() { docker compose -f docker-compose.yml -f compose.n8n.yml "$@"; }

for _ in $(seq 1 40); do
  dc exec -T n8n wget -q -O /dev/null http://127.0.0.1:5678/healthz/readiness 2>/dev/null && break; sleep 3
done
dc exec -T n8n n8n import:credentials --input=/mci/credential.json
dc exec -T n8n n8n import:workflow --input=/mci/demo-workflow.json
dc exec -T n8n n8n import:workflow --separate --input=/mci/examples
echo "done: open http://localhost:${N8N_PORT:-5678}, create the owner account once, then open \"MCI LLM demo\""
