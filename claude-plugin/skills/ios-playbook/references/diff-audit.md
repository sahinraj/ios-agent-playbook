# Diff audit

The audit is a list of things to look at, with file and line, not a verdict. Explain each hit in the report or fix it.

## The diff to audit

Working tree against `HEAD`, new files included:

```bash
git diff HEAD --unified=0 -- '*.swift'
git ls-files --others --exclude-standard -- '*.swift'
```

Everything since the branch left `main` (use the real base branch):

```bash
git diff "$(git merge-base main HEAD)" --unified=0 -- '*.swift'
```

Read new files whole. In the diff, look only at added lines (starting with `+`) unless a check below says removed.

## Blockers

Each of these needs the user's OK and a comment saying why it is safe, or it goes back out.

- **Concurrency silencers:** `@unchecked Sendable`, `nonisolated(unsafe)`, `@preconcurrency`. These hide a data race report instead of fixing it.
- **Forced try or cast:** `try!` and `as!` outside tests and previews. A failure here is a crash.
- **Lint suppressions:** `swiftlint:disable`, `swift-format-ignore`, `swiftformat:disable`.
- **Tests disabled or skipped:** a Swift Testing `.disabled(...)` trait or `XCTSkip`. Never disable a test to get to green.
- **Test functions removed:** removed lines in test files that declare a `func` or `@Test` that does not reappear. If a test was renamed or moved, say so.

```bash
git diff HEAD --unified=0 -- '*.swift' | grep -nE '^\+.*(@unchecked[[:space:]]+Sendable|nonisolated\(unsafe\)|@preconcurrency|try!|[[:space:]]as![[:space:]]|swiftlint:disable|swift-format-ignore|swiftformat:disable|\.disabled\([[:space:]]*("|if:|\))|XCTSkip)'
git diff HEAD --unified=0 -- '*Tests*.swift' | grep -nE '^-.*(func[[:space:]]+test|@Test)'
```

## Worth a second look

- **Forced try or cast in tests or previews:** allowed there, but a thrown error is often clearer than a crash.
- **Possible force unwraps:** a `!` after a name, a `)` or a `]`. Pattern match only, so expect false positives.
- **Legacy concurrency:** `DispatchQueue`, `DispatchGroup`, `DispatchSemaphore`, `OperationQueue`, `Task.detached`, `NSLock`, `os_unfair_lock`. New code should use structured concurrency unless it bridges an old API.
- **Unstructured tasks:** a new `Task {`. Check error handling, cancellation and ordering.
- **Debug output:** `print(`, `debugPrint(`, `dump(`, `NSLog(`. Use the project logger, or remove.
- **TODO, FIXME, HACK:** finish it, or move it to the follow-ups in the report.
- **`fatalError` and `preconditionFailure`:** confirm the state is truly unreachable.
- **Sleeps:** `Task.sleep`, `Thread.sleep`, `sleep(`, `usleep(`. In tests this makes them slow and flaky.
- **Hard-coded secrets:** a literal value given to a name like a password, secret, token or API key in any letter case (declarations, dictionary keys, `KEY=value` and plist text), or a value shaped like a credential. These belong in secure storage or configuration, not in source. Name only the file and line of such a hit in the report, never its value.

```bash
git diff HEAD --unified=0 -- '*.swift' | grep -nE '^\+.*(DispatchQueue|DispatchGroup|DispatchSemaphore|OperationQueue|Task\.detached|NSLock|os_unfair_lock|Task[[:space:]]*\{|print\(|debugPrint\(|dump\(|NSLog\(|TODO|FIXME|HACK|fatalError\(|preconditionFailure\(|sleep\()'
```

## Files to name in the report

- **Files with `@Model` types changed or removed.** If a stored property, relationship or attribute changed and the store has shipped, this needs a new schema version and a migration test.
- **Sensitive files changed:** the project file, entitlements, `Info.plist`, privacy manifests, package manifests and lockfiles, and CI files. Confirm each change was intended and is named in the plan.

```bash
git diff HEAD --name-only | xargs grep -l '@Model' 2>/dev/null
git diff HEAD --name-only | grep -E 'project\.pbxproj|\.entitlements$|Info\.plist$|PrivacyInfo\.xcprivacy$|Package\.(swift|resolved)$|Podfile|Cartfile|workflows/.*\.ya?ml$|\.xcconfig$'
```
