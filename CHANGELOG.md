# Changelog

Each release is published from this file. The section under a version heading becomes that release's notes on GitHub.

## Unreleased

### Changed
- Releases now take their version from `install.sh` and their notes from this changelog, so shipping a new version no longer means editing the workflow. The steps are in CONTRIBUTING.md.
- `./install.sh verify` checks that the version in `install.sh`, the plugin manifest and the README agree and that this changelog has an entry for it. CI runs it on every push.

## 1.0.0 (November 2026)

Initial public release: the ios-playbook skill with five modes and nine verification gates, 11 on-demand references, two read-only helper scripts, a Copilot custom agent, personal and project installers for Claude Code and GitHub Copilot, a Claude Code plugin manifest, ten benchmark tasks and validation tests.
