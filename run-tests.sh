#!/usr/bin/env bash
# Unit tests run inside the pinned LiteLLM image (no .env needed); `./run-tests.sh e2e|n8n|all` adds the container tests.
set -euo pipefail
cd "$(dirname "$0")"

IMAGE=$(grep '^FROM ' Dockerfile | cut -d' ' -f2)
echo "== unit tests =="
docker run --rm -v "$PWD:/repo:ro" -w /repo --entrypoint python "$IMAGE" -W ignore -m unittest discover -s tests

echo "== check-env =="
tests/check_env_test.sh

echo "== shell syntax =="
for f in ./*.sh tests/*.sh scripts/*.sh; do bash -n "$f" && echo "ok $f"; done

case "${1:-}" in
  e2e) echo "== end to end =="; tests/e2e.sh ;;
  n8n) echo "== n8n end to end =="; tests/n8n-e2e.sh ;;
  all) echo "== end to end =="; tests/e2e.sh; echo "== n8n end to end =="; tests/n8n-e2e.sh ;;
esac
