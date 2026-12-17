#!/usr/bin/env bash
# Validates .env (or the file given as $1) before you start the container. Prints problems, exits 1 on any.
set -uo pipefail
cd "$(dirname "$0")/.."
file=${1:-.env}
[ -f "$file" ] || { echo "no $file (cp .env.example .env)"; exit 1; }
get() { grep -E "^$1=" "$file" | tail -1 | cut -d= -f2- | sed -E 's/^["'\'']|["'\'']$//g'; }
bad=0
problem() { echo "problem: $*"; bad=1; }

for k in UNI_API_BASE UNI_API_KEY UNI_CLIENT_ID; do
  [ -n "$(get $k)" ] || problem "$k is empty"
done

base=$(get UNI_API_BASE)
if [ -n "$base" ]; then
  [[ "$base" =~ ^https?://[^/]+$ ]] || problem "UNI_API_BASE must be a bare host like https://host.example.com (no path, no trailing slash); got a path or bad scheme"
fi

model=$(get DEFAULT_MODEL)
if [ -n "$model" ] && ! grep -qE "^  - model_name: ${model//./\\.}\$" config.yaml; then
  problem "DEFAULT_MODEL=$model is not a model_name in config.yaml"
fi

port=$(get PORT)
if [ -n "$port" ] && ! [[ "$port" =~ ^[0-9]+$ ]]; then problem "PORT must be a number"; fi

bind=$(get BIND)
[ "$bind" = "0.0.0.0" ] && echo "warning: BIND=0.0.0.0 exposes an unauthenticated proxy (and your uni key) to the network"

[ $bad -eq 0 ] && echo "env ok"
exit $bad
