# Changelog

Each release is published from this file. The section under a version heading becomes that release's notes on GitHub.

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
