#!/usr/bin/env bash
# Prints the CHANGELOG.md section for a version, without its heading.
# Usage: scripts/release-notes.sh [version] [changelog]
# With no version, it reads VERSION from install.sh. Exits 1 if the
# changelog has no "## <version> " heading or the section is empty.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
version="${1:-}"
changelog="${2:-$ROOT/CHANGELOG.md}"

if [[ -z "$version" ]]; then
  version="$(sed -n 's/^VERSION="\([0-9][0-9.]*\).*/\1/p' "$ROOT/install.sh" | head -n 1)"
  [[ -n "$version" ]] || { echo "VERSION not found in install.sh" >&2; exit 1; }
fi
[[ -f "$changelog" ]] || { echo "Missing $changelog" >&2; exit 1; }

notes="$(awk -v v="## $version " '
  index($0, v) == 1 { p = 1; next }
  /^## / && p { exit }
  p { print }
' "$changelog" | sed '/./,$!d')"

[[ -n "$notes" ]] || { echo "No CHANGELOG.md entry for $version" >&2; exit 1; }
printf '%s\n' "$notes"
