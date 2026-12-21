# Changelog

Each release is published from this file. The section under a version heading becomes that release's notes on GitHub.

## 1.1.0 (December 2026)

### Changed
- The rule on silencers now matches the concurrency guide and iOS Swift Master. A new `@unchecked Sendable`, `nonisolated(unsafe)`, `@preconcurrency`, `try!`, `as!` or lint suppression is a last resort that needs the user's OK and a comment saying why it is safe. Before, the hard rules banned them outright while the concurrency guide allowed `@unchecked Sendable` as its last rung. The skill, the Copilot agent and the instructions file now say the same thing.
- `diff-audit.sh` lists `try!` and `as!` in test files under "Worth a look" instead of "Blockers", so strict mode no longer fails on them.
- Releases now take their version from `install.sh` and their notes from this changelog, so shipping a new version no longer means editing the workflow. The steps are in CONTRIBUTING.md.
- `./install.sh verify` checks that the version in `install.sh`, the plugin manifest and the README agree and that this changelog has an entry for it. CI runs it on every push.

## 1.0.0 (November 2026)

Initial public release: the ios-playbook skill with five modes and nine verification gates, 11 on-demand references, two read-only helper scripts, a Copilot custom agent, personal and project installers for Claude Code and GitHub Copilot, a Claude Code plugin manifest, ten benchmark tasks and validation tests.
