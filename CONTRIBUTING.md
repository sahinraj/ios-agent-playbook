# Contributing

Contributions that make the process clearer, the checks more accurate, or the installer safer are welcome.

## What belongs where

- `skills/ios-playbook/SKILL.md` holds the loop, the modes, the gates and the hard rules. Keep it under 200 lines. Explain why a rule exists, because an agent that understands the reason applies it better than one following an order.
- Detail goes in the matching file under `skills/ios-playbook/references/`, with a row in the reference table of `SKILL.md`.
- This is a process skill. Swift, SwiftUI and SwiftData knowledge belongs in a domain skill such as [iOS Swift Master](https://github.com/sahinraj/ios-swift-master-copilot).
- `claude-plugin/` is the copy submitted to the Claude plugin directory, which takes only Markdown, text, JSON and images. It is built from the main files, so never edit it by hand. After any change to `skills/`, `.claude-plugin/plugin.json` or `LICENSE`, run `bash scripts/build-claude-plugin.sh` and commit the result. The directory-only files, the README and the Markdown versions of the two helper scripts, are in `scripts/claude-plugin/`. If you change what a helper script checks, update its Markdown version there too.
- Helper scripts must stay read-only and must run with the bash 3.2 and BSD tools that ship with macOS. No GNU-only flags.
- `install.sh` must never delete or replace something the user made or edited without a backup. It treats a file as its own only if it matches the package, is recorded in a `.ios-playbook-managed` file it wrote, or is listed in `scripts/legacy-files.txt`, the checksums of what versions up to 1.1.7 installed. That list is finished: new versions record what they install. Add a case to `tests/keep_files_test.sh` for any change to what the installer removes or replaces. It must run with the same bash 3.2 and BSD tools.

## Before opening a pull request

Run the checks:

```bash
./install.sh verify
bash scripts/build-claude-plugin.sh --check
bash tests/scripts_test.sh
bash tests/install_test.sh
bash tests/keep_files_test.sh
bash tests/bootstrap_test.sh
bash tests/evals_test.sh
bash tests/release_test.sh
shellcheck -S warning install.sh docs/install.sh evals/score.sh scripts/*.sh tests/*.sh skills/ios-playbook/scripts/*.sh
```

CI runs the same checks on macOS and Linux.

If you change a command in `references/verification-gates.md`, say which Xcode version you ran it on. If you change the behavior of the skill, add or update a task under `evals/tasks/` that would catch a regression.

Add a line under `## Unreleased` in [CHANGELOG.md](CHANGELOG.md) for any change a user would notice.

## Releasing

A release is published from `CHANGELOG.md`, so there is nothing to edit in the workflow.

1. Pick the new version and set it in three places: `VERSION` in `install.sh`, `"version"` in `.claude-plugin/plugin.json`, and the `Version x.y.z, Month Year.` line near the top of `README.md`.
2. Rename `## Unreleased` in `CHANGELOG.md` to `## x.y.z (Month Year)`, and start a new empty `## Unreleased` above it if you like.
3. Run `./install.sh verify`. It fails if the three versions disagree or the changelog has no entry for the version.
4. Merge to `main`. The release workflow runs when `CHANGELOG.md` changes, reads the version from `install.sh`, runs every check in the Validate workflow, and publishes `vx.y.z` with that changelog section as its notes. If the tag already exists it does nothing, so re-running it is safe.

Do not include proprietary source code, credentials, personal data, or copyrighted material copied from documentation.
