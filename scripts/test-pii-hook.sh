#!/usr/bin/env bash
# Prove the pre-commit PII hook can actually fail, and that it is tiered.
#
# A negative result from a scan that never ran is indistinguishable from a
# negative result from a scan that ran and found nothing. This tells them
# apart, and also checks that the low-severity tier does NOT block - a hook
# that blocks on a clinic phone number gets bypassed reflexively, which is
# the same as having no hook.
#
# THREE TIERS, THREE CASES. The hook has a high-severity pattern tier, a
# low-severity pattern tier, and a path tier, and passing one says nothing
# about the others. This script tested only the pattern tiers until
# 2026-09-19, which is how three repos ran a passing self-test while one of
# them had a path tier pointed at a directory it did not have. A self-test
# proves the tier it exercises and reads as proof of the whole check.
#
# The path case derives its fixture from .private-paths rather than naming a
# directory, because hardcoding a path here would reintroduce exactly the bug
# it exists to catch.

set -uo pipefail
cd "$(dirname "$0")/.."

HIGH="pii-selftest-high.md"
LOW="pii-selftest-low.md"
# PROBE is reset too: the path tier may stage a real, pre-existing private
# file, and it must never be left in the index if this script dies mid-run.
PROBE=""
trap 'git reset -q -- "$HIGH" "$LOW" ${PROBE:+"$PROBE"} 2>/dev/null; rm -f "$HIGH" "$LOW"' EXIT

fail=0

printf '# fixture\n\nSSN: 123-45-6789\n' > "$HIGH"
git add -f "$HIGH"
./.githooks/pre-commit >/dev/null 2>&1
st=$?
git reset -q -- "$HIGH"; rm -f "$HIGH"
if [ "$st" -ne 0 ]; then
  echo "PASS  high severity: a planted SSN was refused (exit $st)"
else
  echo "FAIL  high severity: an SSN was allowed through. The hook is not protecting you."
  fail=1
fi

# Same SSN at the top of a large file. Under pipefail, `printf | grep -q` lost
# the match on any input over the ~64KB pipe buffer, so the hook waved large
# files through. Small fixtures cannot see that, so this one is 200KB.
{ printf '# fixture\n\nSSN: 123-45-6789\n'; head -c 200000 /dev/zero | tr '\0' 'a'; printf '\n'; } > "$HIGH"
git add -f "$HIGH"
./.githooks/pre-commit >/dev/null 2>&1
st=$?
git reset -q -- "$HIGH"; rm -f "$HIGH"
if [ "$st" -ne 0 ]; then
  echo "PASS  high severity, large file: an SSN atop 200KB of text was refused"
else
  echo "FAIL  high severity, large file: an SSN atop 200KB was allowed through."
  echo "      The scans are losing matches to SIGPIPE - see has() in the hook."
  fail=1
fi

# Large file that REPEATS an allowlisted entry, under a wall-clock bound. The
# allowlist step once used bash pattern substitution, which on macOS bash 3.2
# is super-linear whenever the entry occurs: a 160KB file hung the hook for
# 30+ minutes. The SSN case above cannot see that - its fixture contains no
# allowlisted text. The bound is enforced here rather than with `timeout`,
# which older macOS does not ship.
FAKE_ALLOW="$(mktemp)"; printf 'Front Desk Example Clinic\n' > "$FAKE_ALLOW"
yes 'Seen at Front Desk Example Clinic today, nothing private here.' | head -n 2500 > "$HIGH"
git add -f "$HIGH"
PII_ALLOWLIST="$FAKE_ALLOW" ./.githooks/pre-commit >/dev/null 2>&1 &
hpid=$!; waited=0
while kill -0 "$hpid" 2>/dev/null && [ "$waited" -lt 100 ]; do sleep 0.1; waited=$((waited + 1)); done
if kill -0 "$hpid" 2>/dev/null; then
  kill "$hpid" 2>/dev/null; wait "$hpid" 2>/dev/null
  echo "FAIL  allowlist, large file: 150KB repeating an allowlisted entry took over"
  echo "      10s. Large commits will hang with no output - see strip_allowed()."
  fail=1
else
  wait "$hpid"; st=$?
  if [ "$st" -eq 0 ]; then
    echo "PASS  allowlist, large file: 150KB repeating an allowlisted entry scanned in under 10s"
  else
    echo "FAIL  allowlist, large file: finished, but refused clean text (exit $st)."
    fail=1
  fi
fi
git reset -q -- "$HIGH"; rm -f "$HIGH" "$FAKE_ALLOW"

printf '# fixture\n\nClinic: (513) 555-0142, front.desk@example.org\n' > "$LOW"
git add -f "$LOW"
OUT=$(./.githooks/pre-commit 2>&1); st=$?
git reset -q -- "$LOW"; rm -f "$LOW"
if [ "$st" -eq 0 ] && printf '%s' "$OUT" | grep -q 'NOTICE'; then
  echo "PASS  low severity: a phone and email were reported but not blocked"
elif [ "$st" -ne 0 ]; then
  echo "FAIL  low severity: a clinic phone number blocked the commit. This hook"
  echo "      will be bypassed with ALLOW_PII=1 as a reflex within a week."
  fail=1
else
  echo "FAIL  low severity: nothing was reported at all. The scan may not have run."
  fail=1
fi

# ---- owner-identifier tier ------------------------------------------------
# Exact values from .pii-denylist block, digits match through any punctuation,
# the allowlist cannot excuse them, and the refusal names the label without
# echoing the value. Runs against a FIXTURE list, so no real identifier is ever
# written to disk by this test.
FAKE_DENY="$(mktemp)"; OWN="pii-selftest-owner.md"
trap 'git reset -q -- "$HIGH" "$LOW" "$OWN" ${PROBE:+"$PROBE"} 2>/dev/null; rm -f "$HIGH" "$LOW" "$OWN" "$FAKE_DENY" "${FAKE_ALLOW:-}"' EXIT
printf 'fixture name = Zebulon Quixote\nfixture phone = 5550001234\nfixture dob = 1911-02-03\nfixture tiny = Zeb\n' > "$FAKE_DENY"
# The dob cases are written in forms OTHER than the listed one: a date listed
# as ISO must still be caught as US-slashed or spelled out.
for case in "name|Seen by zebulon QUIXOTE today" "phone|Call (555) 000-1234 after five" \
            "dob|Born 2/3/1911 in the county" "dob|Born February 3, 1911"; do
  label="${case%%|*}"; body="${case#*|}"
  printf '# fixture\n\n%s\n' "$body" > "$OWN"; git add -f "$OWN"
  OUT=$(PII_DENYLIST="$FAKE_DENY" ./.githooks/pre-commit 2>&1); st=$?
  git reset -q -- "$OWN"; rm -f "$OWN"
  if [ "$st" -ne 0 ] && printf '%s' "$OUT" | grep -q "fixture $label (owner identifier)"; then
    if printf '%s' "$OUT" | grep -qiE 'zebulon|000-1234|5550001234|1911'; then
      echo "FAIL  owner identifier ($label): blocked, but the refusal echoed the value."
      fail=1
    else
      echo "PASS  owner identifier ($label): refused, label shown, value not echoed"
    fi
  else
    echo "FAIL  owner identifier ($label): allowed through (exit $st)."
    fail=1
  fi
done
# A too-short entry must be skipped, not silently matched against every word.
printf '# fixture\n\nThe zebra crossing\n' > "$OWN"; git add -f "$OWN"
OUT=$(PII_DENYLIST="$FAKE_DENY" ./.githooks/pre-commit 2>&1); st=$?
git reset -q -- "$OWN"; rm -f "$OWN"
if [ "$st" -eq 0 ] && printf '%s' "$OUT" | grep -q 'under 4 characters were skipped'; then
  echo "PASS  owner identifier (short entry): skipped with a notice, ordinary words not blocked"
else
  echo "FAIL  owner identifier (short entry): a 3-letter entry blocked an ordinary word, or was skipped silently."
  fail=1
fi
rm -f "$FAKE_DENY"
# Whether a missing list is a failure is per-repo data, not an edit to this
# script: a repo that declares .pii-denylist in .private-paths has said it
# holds owner identifiers, so a missing list there is a FAIL. Anywhere else it
# is an honest SKIP that does not fail the run - a self-test that fails
# permanently in repos with nothing to list is a self-test people stop reading.
if [ -f .pii-denylist ] && grep -qE '^[^#].*=' .pii-denylist; then
  echo "PASS  owner identifier: .pii-denylist is present and has entries"
elif [ -f .private-paths ] && grep -qE '^[[:space:]]*\.pii-denylist[[:space:]]*(#|$)' .private-paths; then
  echo "FAIL  owner identifier: .private-paths declares .pii-denylist but it is missing"
  echo "      or empty on this machine, so the owner's real values are NOT being"
  echo "      checked. Restore it from the private backup."
  fail=1
else
  echo "SKIP  owner identifier: this repo declares no .pii-denylist, so no owner"
  echo "      values are checked here. Not a pass, and not a failure: if this repo"
  echo "      does hold the owner's identifiers, create the list and declare it in"
  echo "      .private-paths."
fi

# ---- path tier ------------------------------------------------------------
# Take the first declaration in .private-paths and plant a file behind it.
# dirname:NAME becomes NAME/, a plain path is used as-is.
# EVERY declaration, not the first. Testing one path is the same mistake as
# testing one tier: the repo this was written for declares `dirname:_private`
# first, and the broken hook covered _private too - so a first-only test
# passed against the exact hook it exists to catch.
#
# `external:LABEL` is a folder OUTSIDE the repo, located through the gitignored
# .private-sources. It is resolved here exactly as the hook resolves it, and
# tested for what actually protects it. Until 2026-10-11 this loop planted a
# fixture at a repo path literally named `external:LABEL/`, which the hook duly
# blocked - a PASS that proved nothing about the real folder, and a mkdir that
# left the stray directory behind on every run.
#   outside the repo -> PASS only after confirming git refuses to stage there
#   inside the repo  -> tested like any plain path, at its real location
#   unmapped/missing -> SKIP, and a SKIP is not a pass
lookup_source() {
  local want="$1" sline key val
  [ -f .private-sources ] || return 1
  while IFS= read -r sline; do
    sline="${sline%%#*}"
    case "$sline" in *=*) ;; *) continue ;; esac
    key="$(printf '%s' "${sline%%=*}" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
    val="$(printf '%s' "${sline#*=}" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
    if [ "$key" = "$want" ]; then
      printf '%s' "${val/#\~/$HOME}"
      return 0
    fi
  done < .private-sources
  return 1
}

PRIVS=()
DECLARED_ANY=0
if [ -f .private-paths ]; then
  while IFS= read -r line; do
    line="${line%%#*}"
    line="$(printf '%s' "$line" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
    [ -n "$line" ] || continue
    DECLARED_ANY=1
    case "$line" in
      dirname:*) PRIVS+=("${line#dirname:}") ;;
      external:*)
        label="${line#external:}"
        if ! src="$(lookup_source "$label")"; then
          echo "SKIP  path tier 'external:$label': not mapped in .private-sources on this"
          echo "      machine, so its location is unknown. Not a pass."
          fail=1; continue
        fi
        if [ ! -d "$src" ]; then
          echo "SKIP  path tier 'external:$label': mapped to $src, which does not exist"
          echo "      here. Not a pass."
          fail=1; continue
        fi
        abs="$(cd "$src" && pwd -P)"; top="$(pwd -P)"
        case "$abs/" in
          "$top"/*)
            rel="${abs#"$top"}"; rel="${rel#/}"
            if [ -z "$rel" ]; then
              echo "FAIL  path tier 'external:$label': maps to the repo root itself."
              fail=1; continue
            fi
            PRIVS+=("$rel")   # inside the repo: exercise the hook at its real path
            ;;
          *)
            # Outside the repo the hook has nothing to block, because git
            # cannot stage the folder at all. Prove that rather than assume it:
            # ask git to add a path there and require git's specific refusal.
            # Nothing is written. A bare non-zero exit is NOT enough - git also
            # fails on a file that does not exist, inside the repo or out, so
            # only the "outside repository" message distinguishes the two.
            ADD_OUT="$(git add -f -- "$abs/pii-selftest-path.md" 2>&1)"
            if ! printf '%s' "$ADD_OUT" | grep -q 'outside repository'; then
              git reset -q -- "$abs/pii-selftest-path.md" 2>/dev/null || true
              echo "FAIL  path tier 'external:$label': git did not refuse a path under"
              echo "      $abs as outside the repository. Got: $ADD_OUT"
              fail=1
            else
              echo "PASS  path tier 'external:$label': resolves outside the repo, and git"
              echo "      refuses to stage anything there"
            fi
            ;;
        esac
        ;;
      *)         PRIVS+=("${line%/}") ;;
    esac
  done < .private-paths
fi
# Fall back to `_private` only when nothing is declared, which is when the
# hook itself falls back to it. A repo whose every declaration is `external:`
# outside the repo has had each one tested above and has no in-repo path left
# to plant behind. Until 2026-12-05 the fallback fired there too: one repo
# keeps `_private` as a symlink into its external folder, so the planted probe
# went INTO the real shared folder, git refused it as "beyond a symbolic link"
# before the hook ran, and the run reported FAIL against a hook that had
# nothing to block. A false failure trains people to stop reading this output.
if [ "${#PRIVS[@]}" -eq 0 ] && [ "$DECLARED_ANY" -eq 0 ]; then
  PRIVS=("_private")
fi

for PRIV in ${PRIVS[@]+"${PRIVS[@]}"}; do
  case "$PRIV" in
    *.*) PROBE="$PRIV" ;;          # a declared file, not a directory
    *)   PROBE="$PRIV/pii-selftest-path.md" ;;
  esac

  # A declared file that already exists is staged AS-IS rather than replaced.
  # Its content is never read, written or removed - only the index is touched,
  # and only until the reset two lines later. Skipping it instead would leave
  # the tier unexercised in exactly the repos that have the most to lose, and
  # a test that can never pass is a test that gets ignored.
  PLANTED=0
  if [ ! -e "$PROBE" ]; then
    mkdir -p "$(dirname "$PROBE")" 2>/dev/null || true
    if ! printf '# fixture\n\nnothing sensitive, this is a path test\n' > "$PROBE" 2>/dev/null; then
      echo "SKIP  path tier '$PRIV': could not plant a fixture. Not a pass."
      fail=1
      continue
    fi
    PLANTED=1
  fi

  git add -f "$PROBE" >/dev/null 2>&1
  OUT=$(./.githooks/pre-commit 2>&1); st=$?
  git reset -q -- "$PROBE" 2>/dev/null || true
  [ "$PLANTED" -eq 1 ] && rm -f "$PROBE"

  if [ "$st" -ne 0 ] && printf '%s' "$OUT" | grep -q 'BLOCKED'; then
    echo "PASS  path tier: staging a file under '$PRIV' was refused"
  else
    echo "FAIL  path tier: a file under '$PRIV' was allowed through (exit $st)."
    echo "      The hook is guarding something other than this repo's declared"
    echo "      private paths. Check .private-paths against the scan line."
    fail=1
  fi
done

# ---- scope is reported at all ---------------------------------------------
# Cheap, and it is the output that makes a misconfigured hook visible.
printf '# fixture\n\nplain\n' > "$LOW"
git add -f "$LOW" >/dev/null 2>&1
OUT=$(./.githooks/pre-commit 2>&1)
git reset -q -- "$LOW" 2>/dev/null || true; rm -f "$LOW"
if printf '%s' "$OUT" | grep -q 'guarding \['; then
  echo "PASS  scope: the scan line names what it is guarding"
else
  echo "FAIL  scope: the scan line does not say what it guards, so a hook"
  echo "      pointed at nothing looks exactly like a clean scan."
  fail=1
fi

echo
if [ "$fail" -eq 0 ]; then
  echo "Hook verified: blocks what must never land, reports what usually is fine,"
  echo "guards this repo's declared private paths, and says so on every commit."
else
  echo "Hook NOT verified. Do not rely on it."
fi
exit "$fail"
