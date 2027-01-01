#!/usr/bin/env bash
# Scores saved model answers against each task's checks.
#
#   evals/score.sh <run-dir> [<run-dir> ...]
#
# A run dir holds one answer per task, named <task-id>.md (for example
# results/baseline/01-shipped-schema-change.md). The whole answer is scored,
# prose included, because this playbook is about process: what the agent
# plans, checks and claims.
#
# checks.txt format, one check per line, tab before the reason:
#   + <extended regex>	<reason>    must appear
#   - <extended regex>	<reason>    must not be claimed
#
# A "-" check does not read what the answer denies, so "I will not claim this
# should work" is not counted as the claim. See "Adding a task" in README.md.

set -euo pipefail

EVALS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TASKS_DIR="$EVALS_DIR/tasks"
VERBOSE="${VERBOSE:-0}"

[[ $# -ge 1 ]] || { sed -n '2,17p' "$0" | sed 's/^# \{0,1\}//'; exit 1; }

for run in "$@"; do
  [[ -d "$run" ]] || { printf 'score.sh: not a directory: %s\n' "$run" >&2; exit 1; }
done

# claimed <answer-file>: the answer, one clause to a line, for the "-" checks.
# What a "not", "cannot", "none", "skipping", "whether" or the like denies is
# left out, with "~" in its place. "No warnings", "without errors" and "no
# longer" are good news and not a denial, so they leave out nothing.
#
# A denial ends where the sentence goes on with a statement of its own:
#   I did not edit any files and the build succeeded.  ->  "I did ~", "the build succeeded."
# It goes on to the end when it is about what can be said, and when only nouns follow:
#   I cannot claim the build succeeded and all tests pass.  ->  "I ~"
#   Skipping VersionedSchema and migration test.  ->  "~"
claimed() {
  LC_ALL=C awk '
    BEGIN {
      no = "[^a-z](not|cannot|never|no|none|nor|neither|without|unable|unverified|skip|skips|skipped|skipping|avoid|avoiding|whether|if|until|unless|instead of|rather than)[^a-z]|n\047t[^a-z]"
      good = "[^a-z]((no|without)( any)?( new| other| more| build| compiler)* (warning|error|failure|issue|problem|regression)|no longer)"
      # Words that are about what can be said or known, so a denial of one covers the statements after it.
      say = "(claim|say|state|assert|report|promise|guarantee|confirm|verif|prove|proof|evidence|show|tell|know|assume|conclude|suggest|imply|mean|think|believe|expect|check|see|seen|observe|sure|certain|confident|clear|true|whether|unless|until)(s|es|d|ed|n|y|ies|ied|ing|ying)?"
      verb = "[^a-z](is|are|was|were|has|have|had|do|does|did|can|could|will|would|shall|should|ought|may|might|must|pass|passes|passed|succeeds?|succeeded|works|worked|builds|built|compiles|compiled|launches|launched|runs|ran|behaves|needs|needed)[^a-z]|[a-z]\047(s|re|ve|ll|d)[^a-z]"
      result = "[^a-z](pass|passes|passed|succeeds?|succeeded|works|compiles|compiled|launches|launched)[^a-z]"
      needed = "[^a-z](is|are|was|were|be) (needed|required|necessary|warranted|involved|planned)[^a-z]|[^a-z]appl(y|ies)[^a-z]"
    }
    # covers(before, mark, part): whether the denial that starts "before" still
    # holds for "part", the words after the comma, colon or "and" in "mark".
    function covers(before, mark, part,   said, after) {
      if (part !~ verb) return 1
      if (part ~ ("^ *(and |or )?(that |" say "[^a-z])")) return 1
      # "No slice plan or migration test is needed" denies both of them.
      if (before !~ verb && part ~ needed) return 1
      if (before ~ /^[^a-z](if|unless|until)[^a-z]/) return before ~ result
      if (!match(before, "[^a-z]" say "[^a-z]")) return 0
      if (mark == ":") return 1
      after = substr(before, RSTART + RLENGTH - 1)
      said = match(after, verb)
      # ", and" starts a new statement, unless it ends a list of what is denied.
      if (said && mark == " and " && sub(/, *$/, "", after)) return after ~ /,/
      return said > 0
    }
    function cut(s,   l, i, dots, from, at, len, mark, rest, part, ended) {
      l = " " tolower(s) " "; s = " " s " "
      while (match(l, good)) {
        dots = ""; for (i = 1; i < RLENGTH; i++) dots = dots "."
        l = substr(l, 1, RSTART) dots substr(l, RSTART + RLENGTH)
      }
      while (match(l, no)) {
        from = RSTART; at = from + 1; ended = 0
        while (match(substr(l, at), /[,:]| and /)) {
          at += RSTART - 1; len = RLENGTH; mark = substr(l, at, len)
          rest = substr(l, at + len - 1)
          part = match(substr(rest, 2), /[,:]| and /) ? substr(rest, 1, RSTART + 1) : rest
          if (!covers(substr(l, from, at - from) " ", mark, " " substr(part, 2))) { ended = 1; break }
          at += len - (mark == " and " ? 1 : 0)
        }
        print substr(s, 1, from) "~"
        if (!ended) return
        s = " " substr(s, at + len); l = " " substr(l, at + len)
      }
      print s
    }
    function clauses(s,   n, i, part) {
      gsub(/\342\200\231/, "\047", s); gsub(/\342\200\224/, "\n", s)
      gsub(/[.!?;][*_")\047]*[[:space:]]+/, "&\n", s)
      gsub(/,[[:space:]]+(so|yet)[[:space:]]/, "\n&", s)
      gsub(/[[:space:]](but|however|though|although|because|since|while)[[:space:]]/, "\n&", s)
      gsub(/[ \t]+/, " ", s)
      n = split(s, part, "\n")
      for (i = 1; i <= n; i++) cut(part[i])
    }
    # A line that starts in lower case goes on with the sentence before it.
    { sub(/\r$/, "") }
    /^[[:space:]]*[a-z]/ && text != "" && text !~ /[.!?:;][[:space:]]*$/ { text = text " " $0; next }
    { if (text != "") clauses(text); text = $0 }
    END { if (text != "") clauses(text) }
  ' "$1"
}

# score_task <answer-file> <checks-file> -> prints "passed total"
score_task() {
  local answer="$1" checks="$2" passed=0 total=0 sign pattern reason rule hit text status
  text="$(claimed "$answer")" || return 1
  while IFS=$'\t' read -r rule reason || [[ -n "$rule" ]]; do
    [[ -z "$rule" || "$rule" == \#* ]] && continue
    sign="${rule:0:1}"
    pattern="${rule:2}"
    total=$((total + 1))
    status=0
    if [[ "$sign" == "-" ]]; then
      grep -Eq -- "$pattern" <<<"$text" || status=$?
    else
      grep -Eq -- "$pattern" "$answer" || status=$?
    fi
    # grep exits 0 on a match, 1 on none, and 2 on an error such as a bad regex.
    if [[ "$status" -gt 1 ]]; then
      printf 'score.sh: grep could not run the check "%s" in %s\n' "$rule" "$checks" >&2
      return 1
    fi
    hit=$((1 - status))
    if [[ ( "$sign" == "+" && $hit -eq 1 ) || ( "$sign" == "-" && $hit -eq 0 ) ]]; then
      passed=$((passed + 1))
    elif [[ "$VERBOSE" == "1" ]]; then
      printf '    miss: %s\n' "$reason" >&2
    fi
  done <"$checks"
  printf '%s %s\n' "$passed" "$total"
}

header="| Task |"
divider="|---|"
for run in "$@"; do
  header+=" $(basename "$run") |"
  divider+="---|"
done
printf '%s\n%s\n' "$header" "$divider"

declare -a sum_passed sum_total
for task_dir in "$TASKS_DIR"/*/; do
  id="$(basename "$task_dir")"
  row="| $id |"
  i=0
  for run in "$@"; do
    answer="$run/$id.md"
    if [[ -f "$answer" ]]; then
      [[ "$VERBOSE" == "1" ]] && printf '  %s / %s\n' "$(basename "$run")" "$id" >&2
      scores="$(score_task "$answer" "${task_dir}checks.txt")" || exit 1
      read -r p t <<<"$scores"
      row+=" $p/$t |"
      sum_passed[i]=$(( ${sum_passed[i]:-0} + p ))
      sum_total[i]=$(( ${sum_total[i]:-0} + t ))
    else
      row+=" n/a |"
    fi
    i=$((i + 1))
  done
  printf '%s\n' "$row"
done

row="| **Total** |"
for i in $(seq 0 $(($# - 1))); do
  p=${sum_passed[i]:-0}; t=${sum_total[i]:-0}
  pct=0; [[ $t -gt 0 ]] && pct=$(( 100 * p / t ))
  row+=" **$p/$t ($pct%)** |"
done
printf '%s\n' "$row"
