#!/usr/bin/env bash
# Are the files every Studio session loads still small enough to load?
#
# A knowledge file that only ever grows will one day pass what the Read tool
# accepts. When that happened here (278 KB against a 256 KB limit) session
# start got none of the file, and nothing said so. This makes it loud, early.
#
# Init files over their cap FAIL. Handoffs only warn: one is loaded at a time,
# and an oversized one should not block unrelated work. A missing or empty init
# file also fails, so a rename cannot turn this into a check of nothing.
#
# Caps are in KB (1024 bytes) and well below the hard limit on purpose, because
# these files share one context window. To fix a file that is over, move detail
# or history out of it: full lessons go in knowledge/lessons/, old handoff
# history in a handoffs/*-archive.md file, which this skips because it is never
# loaded at session start. Raising the cap is not the fix.
#
# Usage: ./scripts/check-init-size.sh [repo-root]

set -uo pipefail
ROOT="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
cd "$ROOT" || exit 1

INIT_FILES=(
  "48 CLAUDE.md"
  "64 docs/question-flow.md"
  "64 docs/organization-profile.md"
  "25 knowledge/lessons-learned.md"
  "64 knowledge/business-context.md"
  "64 solutions/index.md"
)
HANDOFF_CAP=64

failed=0; warned=0; checked=0; total=0
for entry in "${INIT_FILES[@]}"; do
  cap="${entry%% *}"; f="${entry#* }"
  if [ ! -s "$f" ]; then
    echo "FAIL  $f is missing or empty" >&2; failed=1; continue
  fi
  size=$(wc -c < "$f" | tr -d ' ')
  checked=$((checked + 1)); total=$((total + size))
  if [ "$size" -gt $((cap * 1024)) ]; then
    echo "FAIL  $f is $((size / 1024)) KB, cap $cap KB" >&2; failed=1
  fi
done

handoffs=0
for f in handoffs/*.md; do
  [ -f "$f" ] || continue
  case "$f" in *-archive.md) continue ;; esac   # never loaded at session start
  handoffs=$((handoffs + 1))
  size=$(wc -c < "$f" | tr -d ' ')
  if [ "$size" -gt $((HANDOFF_CAP * 1024)) ]; then
    echo "WARN  $f is $((size / 1024)) KB, over $HANDOFF_CAP KB - archive its older history"
    warned=$((warned + 1))
  fi
done

echo "init size: $checked of ${#INIT_FILES[@]} init files checked, $((total / 1024)) KB total; $handoffs handoffs checked, $warned over."
exit "$failed"
