# Changelog

Each release is published from this file. The section under a version heading becomes that release's notes on GitHub.

## 1.1.9 (December 2026)

### Changed
- **Unknown options stop the installer.** `./install.sh project <repo> --claud` installed for both tools without a word. An option it does not know is now an error, and nothing is changed. Put `--` before a path that starts with a dash.
- **`AGENTS.md` next to Copilot's files installs for both tools.** The installer uses `AGENTS.md` for Claude Code when there is no `CLAUDE.md`, but did not count it when it chose which tools to install for, so such a repo got Copilot only.
- **Releases run every check first.** The release workflow now runs the full Validate workflow on Linux and Mac, releases only from `main`, one at a time, and stops on any GitHub error that is not "release not found".
- **Eval checks do not count what an answer denies.** "I will not claim this should work" no longer fails the check for claiming it. For the `-` checks, the scorer leaves out what a "not", "cannot", "no" or the like denies. A statement that follows in the same sentence still counts, as in "No code changes were needed and all tests pass".

### Fixed
- **Raw-named tests.** `diff-audit.sh` did not notice a deleted test whose name is in backticks, such as ``func `skips deleted rows`()``. It is now a blocker like any other deleted test.
- **Lines wrongly listed as secrets.** A `"""` in a comment made `diff-audit.sh` read the lines after it as part of a secret. Comments no longer open a multi-line literal.
- **Locks.** `NSRecursiveLock` and `OSAllocatedUnfairLock` are listed under legacy concurrency.
- **Project facts.** Imports with an access level, such as `internal import SwiftUI`, are counted. Lines that are only a comment no longer count as an escape hatch, a lock, a queue or a model.
- **Gate 1** matched warnings by file name alone, so a touched `View.swift` also matched `DetailView.swift`. It now matches the path from the repo root.
- **Gate 6** could pick a UI test runner, an App Clip or a watch app. It now takes the application target and prints the path to check.
- **The audit commands in the Claude directory copy** now match `diff-audit.sh`. They cover new files, names with spaces, tests in any file under a `Tests` folder, `Task(priority: ...) {`, force unwraps, secrets (file and line only), deleted `@Model` files, schemes, test plans, fastlane, export options and `.env` files.
- **`./install.sh verify <path>`** fails when the path is not a folder, and checks the changelog even when `scripts/release-notes.sh` has lost its execute permission.
- **`evals/score.sh`** fails on a check that is not a valid regex and on a run folder that does not exist. Both used to pass or score 0 without an error.

## 1.1.8 (December 2026)

The installer no longer deletes or replaces files, folders or symlinks that you made or edited. Everything else here comes from GitHub Copilot's reviews of the awesome-copilot submission.

### Changed
- **A record of what was installed.** Copied installs list their files in `.ios-playbook-managed`, in each skill folder and in `.github/`, `.claude/` or `~/.copilot/`. Commit the ones in your repo with the rest. Installs from earlier versions update and uninstall as before.
- **The audit never prints source text.** `diff-audit.sh` printed the text of each line it flagged and hid only the lines it took for secrets, so a secret it did not recognize, such as a passphrase with spaces, could reach the output. It now prints only the file and line of each hit under the rule's own heading and advice, for every rule. A removed test is listed by its line before the change instead of its name. Open each hit to read it. A secret the patterns miss is now a missed finding, never a printed value.
- **Project facts print no source lines.** `project-facts.sh` listed SwiftData usage and escape hatches with the text of each line, and printed `Package.swift` lines whole. It now lists each match by file and line, escape hatches with their kind, and from a manifest only the tools version, platforms, language modes, default isolation and feature names. Each build setting shows only a value it takes: a version number for deployment targets and `SWIFT_VERSION`, a device family list, or a word from the setting's own set, such as `complete` or `YES`. Any other value, condition or feature name shows as "not shown".
- **Commands from the repo are suggestions.** The repo map said its commands were already proven, and the agent was told to use them first. Anyone who can change the repo can change those commands, so the skill and the agent now say to read a command from the repo map, a saved plan, a README, a Makefile, a lane or a CI workflow before running it, to run only builds, tests and listings without asking, and to ask before anything that deletes, installs, downloads, changes git state, signs, uploads or sends data.
- **Resuming a plan in a new session.** `execute` mode stopped if the commit differed from the one the plan was written against, which stopped every resume after a finished slice was committed. It now compares against the plan's resume point and stops only on a difference the plan does not explain. The plan template has a resume point line, and the session handoff says to record it.
- **No stash, checkout or reset to prove a test can fail.** Two references said to stash or revert the fix, while the hard rules say never to stash. They now say to edit the fix out and put it back. `git bisect` needs the user's OK and a clean working tree.

### Fixed
- **Your own files and symlinks.** Install and uninstall took over any symlink with the name of the skill or agent, and any agent or instructions file that mentioned iOS Playbook, and deleted it without a backup. The installer now touches only what it put there: symlinks to this package, and unedited copies of files that it installed. An install that finds something else in the way stops before changing anything and lists it. `--force` backs it up first, symlinks included (#21). The same goes for anything of yours with the name of the installer's own record, and for a folder where a file has to go. A file where a folder has to go always stops the install.
- **The managed block.** With a start marker and no end marker in `CLAUDE.md`, `AGENTS.md` or `copilot-instructions.md`, everything after the start marker was deleted. The installer now stops, says which line is wrong and changes nothing. A block with Windows line endings is updated in place instead of being added twice, and text you added inside the block is saved to a backup. Uninstalling leaves a file with no block as it is (#20).
- **Files in installed skill folders.** Updating deleted files that you added to the skill folder and overwrote the ones you edited. Added files now stay, and edited ones need `--force`, which backs them up. Uninstalling leaves both in place.
- **Installs next to iOS Swift Master.** Uninstalling could remove Playbook files that iOS Swift Master had installed. Each installer now leaves the other's files alone.
- **Backups.** Two `--force` runs in the same second could overwrite the first backup. Each backup now gets its own name.
- **Odd file names in the audit scripts.** `diff-audit.sh` skipped an untracked file whose name held a backslash, and every file with an upper-case extension such as `Main.SWIFT` or `.ENV`, without saying so. A name with a carriage return or an escape character reached the output raw, and a backtick broke the code formatting. A file it could not read because of a tab or newline in its name was counted, but the report still ended with "No flags". Both scripts now match extensions in any case and print names escaped, C-style. The audit lists each file it could not read, counts it in the summary and no longer says "No flags" when one was skipped. `project-facts.sh` now says how many paths it left out because of their names. The report template now asks for the count of files the audit did not read.
- **One simulator for every gate.** The gate commands now pick one simulator by its UDID and use it for the build, the tests and every `simctl` step. A name could match the same device on several runtimes, and `booted` could pick another running simulator, so evidence could come from the wrong device. The repo map template records the simulator's name and OS version.
- **Plan mode at every level.** `plan` mode said to do steps 0 to 2, while a trivial task skips steps 1 to 3. `references/sizing.md` now says once how each mode uses the level: `plan` reads and saves a plan file at every level, `execute` keeps the plan's level, and `verify` and `map` do not size. SKILL.md, handoff.md and the agent file point there. The standard level now also says to save a plan with more than three slices, as step 2 already did.
- **Agent file installed alone.** The iOS Playbook agent no longer says that the skill is always installed beside it. It now says that the skill comes with a plugin install, has to be installed separately when only the agent file is installed, and that the report should say when the full playbook was not available.
- **More secret forms in the audit.** `diff-audit.sh` missed a secret that followed a comment and a `=` on the next line (`let token: String // per build` then `= "..."`), one after a comment with no space before it, and the body of a function named after a secret that returns a value (`func apiKey() -> String {`) or of a closure that opens after `in`, on its own line or after a call (`let key = make { seed in`). Each is now followed to its end, past comments of either kind, and every line of it that holds text is listed as a possible secret. Each form has a test.
- **Conditional build settings in project facts.** `project-facts.sh` left out a setting with a condition in a project file, such as `"SWIFT_VERSION[sdk=iphoneos*]" = 6.0`, and misread one with two conditions. Each value is now listed with its condition, so `SWIFT_VERSION` shows `6.0 for [sdk=iphoneos*]` beside its other values. Conditional upcoming feature flags are listed too.
- **Diffs that a setting or filter could change.** `diff-audit.sh` ran `git diff` with the repo's own settings, so a textconv filter could run a program from the repo's config and hide a change, and settings such as `diff.mnemonicPrefix`, `diff.interHunkContext` or `diff.suppressBlankEmpty` could shift paths or line numbers. It now turns off textconv and fixes those settings for its own calls.
- **Failed git calls in the audit.** When `git diff` or `git ls-files` failed, the audit went on with empty input and reported no changes. It now stops with exit code 2 and the error. It also refuses a base that starts with `-`, and stops when it cannot make a temporary folder, as `project-facts.sh` now does too.
- **File names with quotes, newlines or tabs.** The audit read git's quoted file names as they were printed, so a name with a quote or a non-ASCII letter was listed wrongly or missed. Names are now read with NUL separators and unquoted. A changed file with a newline or a tab in its name is counted and named as not audited, instead of breaking the lists.
- **`try` and `as` as whole words.** `retry!` or `alias!` was listed as a forced try or cast. Both scripts now match `try!` and `as!` only as keywords, so these are listed as force unwraps.
- **Project facts and unusual paths.** `project-facts.sh` misread a match in a file whose path holds a `:`, and skipped folders it could not read without saying so. It now keeps the file and line apart with a separator that cannot be in a path, and notes how many paths it could not read.
- **Secrets in .env and .xcconfig files.** The audit read only Swift files for secrets, so a key in a changed or new `.env` or `.xcconfig` file got no warning, and `.env` files were not named as sensitive. It now lists, by file and line only, a secret-named key with a real value and any value shaped like a credential in those files, tracked or untracked, and names changed `.env` files as sensitive. Empty values, `$(VAR)` and `${VAR}` references, placeholders and templates such as `.env.example` are not flagged, and a file git ignores is not read. No other file type is checked for secrets. Each case has a test.
- **Safety steps that disagreed.** SKILL.md, the agent file and the references now give each rule once and point to it. A trivial task states the edit in one line and runs gates 1 and 8 everywhere (SKILL.md and the agent file left out the diff audit). The advisor's Stuck gate applies at every level (two places said never to consult on a standard task). Only simulator commands that run a gate go without asking, and erasing, deleting, uninstalling or resetting a simulator counts as a deletion that needs the user first (any `xcrun simctl` command ran without asking). A failing baseline build is a reason to stop, while tests that already fail are recorded. The failing test that reproduces a bug is the one change allowed before the plan and the user's OK.
- **Programs named in git config.** Both scripts could start a program that a user's or repository's git config names: a clean or process filter, such as Git LFS or git-crypt, when git compared a working-tree file, a `post-index-change` hook when `git diff` or `git status` refreshed the index, a git inside a submodule, which reads the submodule's own config, and a download in a partial clone. The audit also wrote git's index. Every git call now runs with hooks, fsmonitor and every clean and process filter turned off, nothing writes the index, submodules are compared by commit only, and missing files are not downloaded (git 2.44 and later honor this; with an older git, the audit refuses a partial clone and the facts script skips `git status` there). A changed file that uses a filter is left out of the counts and hits and named, because without its filter git cannot tell whether it really changed, so a Git LFS file no longer shows as changed. Each case has a test.
- **File names that are not valid UTF-8.** Under a UTF-8 locale, `grep` took the list holding such a name for binary, so both scripts dropped that file without a note. Both now read text byte by byte, and the log commands in the verification gates use `grep -a` for the same reason.

## 1.1.7 (December 2026)

### Changed
- **The Copilot agent reads iOS Swift Master's skills.** Copilot runs one custom agent at a time, so choosing the iOS Playbook agent left out Swift Master's code rules. The agent now looks for Swift Master's nine skills in the same places it looks for this skill and reads the ones that fit the files being changed. It still runs every gate, since a skill's own checks never replace a real build and tests.

## 1.1.6 (December 2026)

This comes from GitHub Copilot's next review of the awesome-copilot submission.

### Fixed
- **Multi-line literals in the audit.** `diff-audit.sh` took any `"""` as the end of a secret multi-line literal. In a raw literal such as `#"""`, a `"""` inside the text is string content, and so is an escaped `\"""` in a plain one, but both ended the hiding and let the next lines print. A literal now ends only at its own delimiter, `"""` followed by the same number of `#` it opened with. When a literal closes inside a secret closure or a continued expression, the rest of that closure or expression stays hidden. An assignment that opens a body, such as `password = switch mode {`, is hidden to its closing brace like a declaration. Each form has a test.

## 1.1.5 (December 2026)

This comes from GitHub Copilot's next review of the awesome-copilot submission.

### Fixed
- **Continued secrets in the audit.** `diff-audit.sh` hid only the first line after a secret-named line, so a later piece of a secret split over several lines, such as the third line of `"a" +`, `"b" +`, `"c" // TODO`, could print through the TODO rule. It now hides every line of a secret expression until it ends: a value after `=` or `:`, a `+` or `??` at the end of a line or the start of the next, or an open `(` or `[`, even past a comment. The body of a secret declared with braces, such as a computed `var apiKey: String {` or a `let token = {` closure, is hidden to its closing brace, while a function named after a secret still shows its body. A line after the expression still prints. Each form has a test.

## 1.1.4 (December 2026)

These come from GitHub Copilot's later reviews of the awesome-copilot submission.

### Fixed
- **Script paths outside Claude Code.** The skill told the agent to run `bash "${CLAUDE_SKILL_DIR}/scripts/..."`, but only Claude Code sets that variable, so in Copilot the command pointed at `/scripts/`. It now uses `<skill-dir>`, the folder that holds `SKILL.md`, as the references already did.
- **More secret forms in the audit.** `diff-audit.sh` now also hides a line that holds a basic auth header, a GitLab, npm or SendGrid token, or a connection string, or that names an account, app, service or webhook key. It follows a multi-line literal or a next-line value past a line the change kept, and hides the line after a secret-named line that ends in `+`, `??`, `(`, `[` or `,`. Each form has a test.

## 1.1.3 (December 2026)

This release adds the copy of the plugin that is listed in the Claude plugin directory, and stops the diff audit from printing a line that may hold a secret.

### Added
- **Claude plugin directory copy.** `claude-plugin/` is the copy listed in the Claude plugin directory. `scripts/build-claude-plugin.sh` builds it from the main files, and `--check` fails if it is out of date. It leaves out the helper scripts, the Copilot agent, the installer, the icon and the agent instruction files, and words a few lines differently so the directory's checks pass. The Copilot install is unchanged.
- **Directory details.** The directory copy has support and documentation links and shows the author's name in its display name.
- **README link.** The README links the plugin's page in the Claude plugin directory.

### Fixed
- **Domain skill names.** The skill named `ios-swift-master` as an example domain skill, which no longer exists. It now names iOS Swift Master's nine skills.
- **Secrets in the audit output.** `diff-audit.sh` listed the text of a line that assigns a string literal to a name like a password, secret, token or API key, so a real credential could reach the agent's context or a log. Every rule, including the TODO and force unwrap rules, now lists a line by file and line only when it names a secret in any letter case, holds a value shaped like a credential (a private key, a cloud or GitHub key, a JWT, a bearer token, a URL with a user and password, or a long base64 run), or continues a multi-line literal or a next-line value that a secret-named line started, even past a comment or blank line. The secrets rule now finds let, var and static declarations, typed and optional values, raw and multi-line strings, dictionary keys, `KEY=value` and plist text, with a test for each form. The directory copy's audit checks say the same.

## 1.1.2 (December 2026)

These come from GitHub Copilot's second review of the awesome-copilot submission.

### Changed
- **Bug reproduction slice.** The rule that each slice passes its tests, and gate 2, now allow for a bug's first slice, where the new test is meant to fail until the fix lands.
- **Dependency updates.** The update and the fixes for what it breaks are one slice, so that slice still builds.

### Fixed
- **Touched files.** The check for new warnings in touched files includes new files that are not committed yet.
- **App path.** The UI walk picks the scheme's `.app` target when it resolves the build product, not a framework or test target.
- **Symlinks.** `diff-audit.sh` skips an untracked Swift file that is a symlink, so it never reads a file outside the repository.
- **Previews.** `diff-audit.sh` lists `try!` and `as!` inside `#Preview` and `PreviewProvider` blocks, and under Preview Content, as worth a look instead of blockers, as the hard rules allow. The section is now "Forced try or cast in tests or previews".
- **File names with spaces.** `diff-audit.sh` drops the tab that git adds after a path with a space in it, so such files are reported with the right name and line.
- **Braces in strings.** When `diff-audit.sh` works out where a preview ends, it ignores braces inside string literals and comments.
- **Removed models.** `diff-audit.sh` lists a deleted file, or a removed `@Model` line, as a model change. The section is now "Files with @Model types changed or removed".

## 1.1.1 (December 2026)

These come from GitHub Copilot's review of the awesome-copilot submission.

### Fixed
- **Log folder.** The verification gates write build and test logs to a private folder made with `mktemp -d`, instead of a fixed folder under `/tmp` that another user on the Mac could create first.
- **Exit codes.** The Swift package build and test commands write to a log and print their own exit status, instead of piping into `tail`, which hid a failed build.
- **Plugin installs.** The Copilot agent loads the skill by name when it comes from a plugin install, before it checks folder locations.
- **Tab-indented code.** `diff-audit.sh` scans the whole source line, so code indented with tabs is no longer skipped.
- **SwiftUI `.disabled`.** `diff-audit.sh` flags only Swift Testing's `.disabled` trait, not SwiftUI's `.disabled(_:)` view modifier.
- **Conditional settings.** `project-facts.sh` reads the value of a setting written with a condition, such as `IPHONEOS_DEPLOYMENT_TARGET[sdk=iphoneos*]`, instead of showing part of the condition.
- **Odd file names.** `project-facts.sh` skips a path that has a line break in it, instead of splitting it into two wrong paths.

## 1.1.0 (December 2026)

### Changed
- The rule on silencers now matches the concurrency guide and iOS Swift Master. A new `@unchecked Sendable`, `nonisolated(unsafe)`, `@preconcurrency`, `try!`, `as!` or lint suppression is a last resort that needs the user's OK and a comment saying why it is safe. Before, the hard rules banned them outright while the concurrency guide allowed `@unchecked Sendable` as its last rung. The skill, the Copilot agent and the instructions file now say the same thing.
- `diff-audit.sh` lists `try!` and `as!` in test files under "Worth a look" instead of "Blockers", so strict mode no longer fails on them.
- Releases now take their version from `install.sh` and their notes from this changelog, so shipping a new version no longer means editing the workflow. The steps are in CONTRIBUTING.md.
- `./install.sh verify` checks that the version in `install.sh`, the plugin manifest and the README agree and that this changelog has an entry for it. CI runs it on every push.

## 1.0.0 (November 2026)

Initial public release: the ios-playbook skill with five modes and nine verification gates, 11 on-demand references, two read-only helper scripts, a Copilot custom agent, personal and project installers for Claude Code and GitHub Copilot, a Claude Code plugin manifest, ten benchmark tasks and validation tests.
