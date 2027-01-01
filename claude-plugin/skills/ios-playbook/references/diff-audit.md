# Diff audit

The audit is a list of things to look at, with file and line, not a verdict. Explain each hit in the report or fix it.

## The diff to audit

Run everything here from the repo root. The commands only read. They cover new files as well as changed ones, and the functions stay defined for the shell session. If each command runs in a fresh shell, put this block in front of it.

```bash
BASE=HEAD   # the working tree against the last commit
# The Swift lines this change adds, new files included, as file:line:text.
added() {
  git -c core.quotePath=false -c diff.noprefix=false -c diff.mnemonicPrefix=false diff "$BASE" \
    --no-color --no-ext-diff --no-textconv --unified=0 -- '*.swift' | awk '
      /^diff --git /      { head = 1 }
      head && /^[+][+][+] / { file = substr($0, 7); sub(/\t$/, "", file) }
      /^@@ /              { head = 0; split($3, at, ","); line = substr(at[1], 2) + 0; next }
      head == 0 && /^[+]/ { print file ":" line ":" substr($0, 2); line++ }'
  git ls-files -z --others --exclude-standard -- '*.swift' | xargs -0 grep -n -e '' -- /dev/null
}
# look <regex> [all|secret]: the file and line of every added line that matches, never its text.
# Lines that are only a // comment are left out, unless the second argument is given.
# "secret" reads the line in lower case.
look() {
  added | RE="$1" MODE="${2:-}" awk '{
    match($0, /:[0-9]+:/); at = substr($0, 1, RSTART + RLENGTH - 2); text = substr($0, RSTART + RLENGTH)
    if (ENVIRON["MODE"] == "" && text ~ /^[[:space:]]*\/\//) next
    if (ENVIRON["MODE"] == "secret") text = tolower(text)
    if (text ~ ENVIRON["RE"]) print at }'
}
# Every changed, deleted or new file.
changed() {
  git -c core.quotePath=false diff "$BASE" --name-only --no-renames
  git -c core.quotePath=false ls-files --others --exclude-standard
}
```

To audit everything since the branch left `main` (use the real base branch), set this after the block:

```bash
BASE="$(git merge-base main HEAD)"
```

Read new files whole.

## Blockers

Each of these needs the user's OK and a comment saying why it is safe, or it goes back out.

- **Concurrency silencers:** `@unchecked Sendable`, `nonisolated(unsafe)`, `@preconcurrency`. These hide a data race report instead of fixing it.
- **Forced try or cast:** `try!` and `as!` outside tests and previews. A failure here is a crash. The command leaves out test files and `Preview Content`. Open each hit: one inside a `#Preview` or `PreviewProvider` block is not a blocker.
- **Lint suppressions:** `swiftlint:disable`, `swift-format-ignore`, `swiftformat:disable`.
- **Tests disabled or skipped:** a Swift Testing `.disabled(...)` trait or `XCTSkip`. Never disable a test to get to green.

```bash
look '@unchecked[[:space:]]+Sendable|nonisolated[(]unsafe[)]|@preconcurrency'
look '(^|[^A-Za-z0-9_])(try|as)!' | grep -vE 'Tests?/|Tests?[.]swift:|Preview Content/'
look 'swiftlint:disable|swift-format-ignore|swiftformat:disable' all
look '[.]disabled[(][[:space:]]*("|if:|[)])|XCTSkip'
```

- **Test functions removed:** a function that a test file had before and does not have now. An edited test keeps its name, so it is not listed. If a test was renamed or moved, say so.

```bash
func_names() { grep -oE 'func[[:space:]]+(`[^`]+`|[A-Za-z_][A-Za-z0-9_]*)' | sed -E 's/^func[[:space:]]+//; s/`//g' | sort -u; }
changed | grep -E 'Tests?/.*[.]swift$|Tests?[.]swift$' | while IFS= read -r file; do
  comm -23 <(git show "${BASE}:${file}" 2>/dev/null | func_names) <(cat "$file" 2>/dev/null | func_names) |
    while IFS= read -r name; do printf '%s: %s\n' "$file" "$name"; done
done
```

## Worth a second look

- **Forced try or cast in tests or previews:** allowed there, but a thrown error is often clearer than a crash.
- **Possible force unwraps:** a `!` after a name, a `)` or a `]`. Pattern match only, so expect false positives. `try!` and `as!` show up here too.
- **Legacy concurrency:** `DispatchQueue`, `DispatchGroup`, `DispatchSemaphore`, `OperationQueue`, `Task.detached`, `NSLock`, `NSRecursiveLock`, `os_unfair_lock`, `OSAllocatedUnfairLock`. New code should use structured concurrency unless it bridges an old API.
- **Unstructured tasks:** a new `Task {` or `Task(priority: ...) {`. Check error handling, cancellation and ordering.
- **Debug output:** `print(`, `debugPrint(`, `dump(`, `NSLog(`. Use the project logger, or remove.
- **TODO, FIXME, HACK:** finish it, or move it to the follow-ups in the report.
- **`fatalError` and `preconditionFailure`:** confirm the state is truly unreachable.
- **Sleeps:** `Task.sleep`, `Thread.sleep`, `sleep(`, `usleep(`. In tests this makes them slow and flaky.

```bash
look '(^|[^A-Za-z0-9_])(try|as)!' | grep -E 'Tests?/|Tests?[.]swift:|Preview Content/'
look '[]A-Za-z0-9_)]!([^="]|$)'
look 'DispatchQueue|DispatchGroup|DispatchSemaphore|OperationQueue|Task[.]detached|NSLock|NSRecursiveLock|os_unfair_lock|OSAllocatedUnfairLock'
look '(^|[^A-Za-z0-9_.])Task[[:space:]]*([(][^)]*[)])?[[:space:]]*[{]'
look '(^|[^A-Za-z0-9_.])(print|debugPrint|dump|NSLog)[(]'
look 'TODO|FIXME|HACK' all
look 'fatalError[(]|preconditionFailure[(]'
look 'Task[.]sleep|Thread[.]sleep|(^|[^A-Za-z0-9_.])u?sleep[(]'
```

- **Hard-coded secrets:** a literal value given to a name like a password, secret, token or API key in any letter case (declarations, dictionary keys, `KEY=value` and plist text), or a value shaped like a credential. These belong in secure storage or configuration, not in source. Name only the file and line of such a hit in the report, never its value. The commands print only the file and line too. A value can also start on the line after its name, so read the lines after each hit. Check a changed `.env` or `.xcconfig` file by opening it.

```bash
look '(password|passwd|passphrase|passcode|secret|token|credential|bearer|api[_-]?key|(access|private|signing|auth|client|encryption)[_-]?key)[a-z0-9_-]*("?[^=:]*[=:].*"|=[a-z0-9+/]|"?[^=:]*=[[:space:]]*$|</key>)' secret
look '-----begin [a-z ]*private key|(^|[^a-z0-9])(akia|asia)[0-9a-z]|gh[pousr]_[a-z0-9]|github_pat_|xox[abprs]-|(^|[^a-z0-9])(sk|rk)[-_][a-z0-9]|aiza[0-9a-z_-]|eyj[a-z0-9_-]+[.]' secret
```

## Files to name in the report

- **Files with `@Model` types changed or removed.** If a stored property, relationship or attribute changed and the store has shipped, this needs a new schema version and a migration test. The first command lists the changed and new files that hold one now, the second the files that gained or lost a line with one, deleted files included.
- **Sensitive files changed:** the project file, entitlements, `Info.plist`, privacy manifests, package manifests and lockfiles, schemes, test plans, fastlane and export options, `.env` files and CI files. Confirm each change was intended and is named in the plan.

```bash
{ git diff "$BASE" --name-only -z --diff-filter=d -- '*.swift'; git ls-files -z --others --exclude-standard -- '*.swift'; } |
  xargs -0 grep -lE -e '@Model([^A-Za-z]|$)' -- /dev/null
git -c core.quotePath=false diff "$BASE" --name-only --no-renames -G'@Model([^A-Za-z]|$)' -- '*.swift'
changed | grep -iE 'project\.pbxproj$|\.entitlements$|Info\.plist$|PrivacyInfo\.xcprivacy$|Package\.(swift|resolved)$|\.xcscheme$|\.xctestplan$|(^|/)fastlane/|ExportOptions\.plist$|Podfile|Cartfile|workflows/.*\.ya?ml$|\.xcconfig$'
changed | grep -iE '(^|/)\.env([.][^/]*)?$|[^/]\.env$' | grep -viE '(^|/|\.)(example|sample|template|dist|defaults)([.][^/]*)?$'
```
