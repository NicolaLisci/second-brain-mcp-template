#!/usr/bin/env bash
# The one command that says whether the agent tooling in this folder still works.
# Syntax-checks every script, then runs every *.test.sh. Uses synthetic data only.
# Run from anywhere: "90 System/Agents/bin/verify.sh"
set -uo pipefail
BIN="$(cd "$(dirname "$0")" && pwd)"
fail=0
for f in "$BIN"/*.sh "$BIN"/../Skills/*/scripts/*.sh; do
  [ -f "$f" ] || continue
  bash -n "$f" || { echo "FAIL syntax: ${f##*/}"; fail=1; }
done
for t in "$BIN"/*.test.sh "$BIN"/../Skills/*/scripts/*.test.sh; do
  [ -f "$t" ] || continue
  echo "== ${t##*/}"
  bash "$t" || { echo "FAIL: ${t##*/}"; fail=1; }
done
[ "$fail" -eq 0 ] && echo "verify: ok" || echo "verify: FAILED"
exit $fail
