# Security Policy

## Reporting a vulnerability

Please report vulnerabilities in the installer or the helper scripts privately through GitHub's **Security > Report a vulnerability** feature instead of opening a public issue.

Include the affected command, expected behavior, actual behavior, and a minimal reproduction. Do not include real credentials or proprietary project files.

## Scope

Security reports should concern this repository's installer, its helper scripts, or files they create. The helper scripts are read-only: `project-facts.sh` reads project files and `diff-audit.sh` reads the git diff. Neither writes into your project (git's index included), builds it, or uses the network. Neither starts a program that git config names: no hook, fsmonitor, clean or process filter (such as Git LFS or git-crypt), external diff or textconv, no git inside a submodule, and no download in a partial clone. A changed file that uses a git filter is named instead of audited, because without its filter git cannot tell whether it changed. The audit looks for possible secrets in changed Swift, `.env` and `.xcconfig` files only. It does not check other file types, such as plists or JSON, and it does not read a file that git ignores. Neither prints the text of a source line: the audit prints a file and line for each hit, and the facts script prints paths, counts, file and line references and values of a known shape, such as versions. The project does not collect telemetry, run a service, or require credentials.
