#!/usr/bin/env bash
# Unit tests run inside the pinned LiteLLM image (no .env needed); `./run-tests.sh e2e` adds the container test.
set -euo pipefail
cd "$(dirname "$0")"

IMAGE=$(grep '^FROM ' Dockerfile | cut -d' ' -f2)
echo "== unit tests =="
docker run --rm -v "$PWD:/repo:ro" -w /repo --entrypoint python "$IMAGE" -W ignore -m unittest discover -s tests

echo "== check-env =="
tests/check_env_test.sh

echo "== shell syntax =="
for f in ./*.sh tests/*.sh scripts/*.sh; do bash -n "$f" && echo "ok $f"; done

if [ "${1:-}" = e2e ]; then
  echo "== end to end =="
  tests/e2e.sh
fi
