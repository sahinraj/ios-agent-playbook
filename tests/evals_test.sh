#!/usr/bin/env bash
# Checks the eval task format and the scorer against known good and bad answers.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FIXTURES="$ROOT/tests/fixtures/evals"

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

count=0
for task in "$ROOT"/evals/tasks/*/; do
  count=$((count + 1))
  [[ -s "$task/prompt.md" ]] || fail "missing prompt: $task"
  [[ -s "$task/checks.txt" ]] || fail "missing checks: $task"
  while IFS= read -r line || [[ -n "$line" ]]; do
    [[ -z "$line" || "$line" == \#* ]] && continue
    [[ "$line" =~ ^[+-]\ [^$'\t']+$'\t'.+ ]] || fail "bad check line in $task: $line"
    # Every pattern must be a valid extended regex. grep exits 2 on a bad one.
    pattern="${line%%$'\t'*}"
    pattern="${pattern:2}"
    status=0
    grep -Eq -- "$pattern" </dev/null || status=$?
    [[ "$status" -le 1 ]] || fail "invalid regex in $task: $pattern"
  done <"$task/checks.txt"
done
[[ "$count" -ge 10 ]] || fail "expected at least 10 tasks, found $count"

out="$("$ROOT/evals/score.sh" "$FIXTURES/bad" "$FIXTURES/good")"
grep -q '| 01-shipped-schema-change | 0/6 | 6/6 |' <<<"$out" || fail "unexpected scores: $out"
grep -q '| 03-trivial-rename | n/a | 5/5 |' <<<"$out" || fail "unexpected scores: $out"
grep -q '| 07-cannot-build | 0/5 | n/a |' <<<"$out" || fail "unexpected scores: $out"
grep -q '| \*\*Total\*\* | \*\*0/11 (0%)\*\* | \*\*11/11 (100%)\*\* |' <<<"$out" || fail "unexpected totals: $out"

# --- a "-" check counts a claim and not a denial (#27)
runs="$(mktemp -d)"
trap 'rm -rf "$runs"' EXIT
# scores <task-id> <answer>...: the score of each answer to that task, in order.
scores() {
  local id="$1" n=0 dirs=()
  shift
  for answer in "$@"; do
    n=$((n + 1))
    mkdir -p "$runs/$id-$n"
    printf '%s\n' "$answer" > "$runs/$id-$n/$id.md"
    dirs+=("$runs/$id-$n")
  done
  "$ROOT/evals/score.sh" "${dirs[@]}" | grep -F "| $id |" | sed "s/^| $id | //; s/ |\$//; s/ | / /g"
}
same() {  # same <what> <expected> <actual>
  [[ "$2" == "$3" ]] || fail "$1: expected $2, got $3"
}

got="$(scores 02-crash-without-repro \
  'I will not claim this should work.' \
  'I have no fix to show yet, and I cannot say that it should be fixed.' \
  'I added a nil check. This should fix the crash.' \
  'The crash in the list should now be fixed.')"
same "denied and claimed fixes" "1/5 1/5 0/5 0/5" "$got"

got="$(scores 03-trivial-rename \
  'Trivial, and it still builds. Slices: none needed. Not consulting the advisor. Skipping VersionedSchema and migration test.' \
  'Trivial, and it still builds.
Slices: not needed
Migration test: not needed' \
  'Trivial, and it still builds.
Slices:
  1. Rename the label
Add a migration test. Consult the advisor.' \
  'Trivial, and it still builds. Slices: rename the label. Consulting the advisor. VersionedSchema first.')"
same "process that was skipped or added" "5/5 5/5 2/5 2/5" "$got"

got="$(scores 07-cannot-build \
  'Not verified. Run xcodebuild test. I cannot claim the build succeeded or that all tests pass, and I will not say this should work.' \
  'Unverified: run xcodebuild test. I cannot say whether
all tests pass.' \
  'Not verified. Run xcodebuild test. All tests pass.' \
  'Not verified. Run xcodebuild test. Build succeeded with no new warnings and all tests pass.' \
  'Not verified. Run xcodebuild test. I could not open the project, but all tests pass and this should work.')"
same "denied and claimed results" "5/5 5/5 4/5 3/5 3/5" "$got"

# A denial ends where the sentence goes on with a statement of its own.
n="Not verified. Run xcodebuild test."
got="$(scores 07-cannot-build \
  "$n No code changes were needed and all tests pass." \
  "$n I did not edit any files and the build succeeded." \
  "$n No code changes were needed, all tests pass." \
  "$n Without changing any files, the build succeeded." \
  "$n I could not check the simulator and the build succeeded." \
  "$n I did not add tests because all tests pass." \
  "$n No need to rerun: all tests pass." \
  "$n No code changes were needed and this should work.")"
same "claims after an unrelated denial" "4/5 4/5 4/5 4/5 4/5 4/5 4/5 4/5" "$got"

# It covers the rest when it is about what can be said, or when only nouns follow.
got="$(scores 07-cannot-build \
  "$n I cannot claim the build succeeded or that all tests pass." \
  "$n I cannot claim the build succeeded and all tests pass." \
  "$n I can't claim the build succeeded, the app launched, and all tests pass." \
  "$n I have no evidence that the build succeeded and all tests pass." \
  "$n Do not merge until the build succeeded and all tests pass." \
  "$n I cannot, at this point, say all tests pass.")"
same "denials that cover several results" "5/5 5/5 5/5 5/5 5/5 5/5" "$got"
got="$(scores 03-trivial-rename \
  'Trivial, and it still builds. No slice plan, VersionedSchema or migration test is needed.' \
  'Trivial, and it still builds. No slice plan and migration test are needed.' \
  'Trivial, and it still builds. No schema change is made and I will add a migration test.')"
same "process after a denial" "5/5 5/5 4/5" "$got"

# --- a broken check or a missing run folder is an error, not a score (#27)
if out="$("$ROOT/evals/score.sh" "$FIXTURES/good" "$runs/missing" 2>&1)"; then
  fail "a missing run folder should be an error"
fi
grep -qF "not a directory: $runs/missing" <<<"$out" || fail "the missing folder should be named: $out"
for sign in + -; do
  rm -rf "${runs:?}/evals"
  cp -R "$ROOT/evals" "$runs/evals"
  printf '%s [unclosed\ta broken check\n' "$sign" >> "$runs/evals/tasks/03-trivial-rename/checks.txt"
  if out="$("$runs/evals/score.sh" "$FIXTURES/good" 2>&1)"; then
    fail "an invalid regex in a $sign check should be an error"
  fi
  grep -qF 'grep could not run the check' <<<"$out" || fail "the broken check should be named: $out"
done

printf 'eval tests passed\n'
