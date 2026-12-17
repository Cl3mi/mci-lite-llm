#!/usr/bin/env bash
# Tests scripts/check-env.sh with throwaway env files.
set -uo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
fails=0
t() { # t <name> <expect: ok|bad> <env file content>
  printf '%b' "$3" > "$tmp/env"
  scripts/check-env.sh "$tmp/env" >/dev/null 2>&1; rc=$?
  if { [ "$2" = ok ] && [ $rc -eq 0 ]; } || { [ "$2" = bad ] && [ $rc -ne 0 ]; }; then echo "ok   $1"; else echo "FAIL $1 (rc=$rc)"; fails=1; fi
}
G='UNI_API_KEY=k\nUNI_CLIENT_ID=c\n'
t "valid"                       ok  "UNI_API_BASE=https://h.example.com\n$G"
t "valid with port"             ok  "UNI_API_BASE=http://h:9000\n$G"
t "quoted value"                ok  "UNI_API_BASE=\"https://h.example.com\"\n$G"
t "trailing slash"              bad "UNI_API_BASE=https://h.example.com/\n$G"
t "path in base"                bad "UNI_API_BASE=https://h.example.com/api/v1\n$G"
t "missing base"                bad "UNI_API_BASE=\n$G"
t "missing key"                 bad "UNI_API_BASE=https://h\nUNI_CLIENT_ID=c\n"
t "unknown default model"       bad "UNI_API_BASE=https://h\n${G}DEFAULT_MODEL=nope\n"
t "known default model"         ok  "UNI_API_BASE=https://h\n${G}DEFAULT_MODEL=gemini-2.5-pro\n"
t "non-numeric port"            bad "UNI_API_BASE=https://h\n${G}PORT=abc\n"
exit $fails
