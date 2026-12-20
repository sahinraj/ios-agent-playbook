#!/usr/bin/env bash
# Checks the release notes script and the version checks in ./install.sh verify.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TEST_ROOT="$(mktemp -d)"
trap 'rm -rf "$TEST_ROOT"' EXIT

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

version="$(sed -n 's/^VERSION="\([0-9][0-9.]*\).*/\1/p' "$ROOT/install.sh" | head -n 1)"
[[ -n "$version" ]] || fail "no VERSION in install.sh"

# --- the notes for the current version come out without their heading
notes="$("$ROOT/scripts/release-notes.sh")"
[[ -n "$notes" ]] || fail "empty notes for $version"
if grep -q '^## ' <<<"$notes"; then
  fail "notes include a version heading"
fi
[[ "$notes" == "$("$ROOT/scripts/release-notes.sh" "$version")" ]] \
  || fail "default version differs from install.sh VERSION"

# --- sections stop at the next heading, and a missing version fails
cat > "$TEST_ROOT/CHANGELOG.md" <<'MD'
# Changelog

## 2.1.0 (May 2027)

### Fixed
- Second release.

## 2.0.0 (April 2027)

- First release.
MD
out="$("$ROOT/scripts/release-notes.sh" 2.1.0 "$TEST_ROOT/CHANGELOG.md")"
[[ "$out" == $'### Fixed\n- Second release.' ]] || fail "unexpected notes for 2.1.0: $out"
out="$("$ROOT/scripts/release-notes.sh" 2.0.0 "$TEST_ROOT/CHANGELOG.md")"
[[ "$out" == "- First release." ]] || fail "unexpected notes for 2.0.0: $out"
if "$ROOT/scripts/release-notes.sh" 2.0 "$TEST_ROOT/CHANGELOG.md" >/dev/null 2>&1; then
  fail "a version prefix matched a longer version"
fi
if "$ROOT/scripts/release-notes.sh" 9.9.9 "$TEST_ROOT/CHANGELOG.md" >/dev/null 2>&1; then
  fail "a missing version did not fail"
fi
printf '# Changelog\n\n## 3.0.0 (June 2027)\n\n## 2.0.0\n\n- x\n' > "$TEST_ROOT/empty.md"
if "$ROOT/scripts/release-notes.sh" 3.0.0 "$TEST_ROOT/empty.md" >/dev/null 2>&1; then
  fail "an empty section did not fail"
fi

# --- verify passes on the package as it is
HOME="$TEST_ROOT/home"
export HOME
mkdir -p "$HOME"
"$ROOT/install.sh" verify >/dev/null || fail "verify failed on the package"

# --- verify fails when any version disagrees
copy_package() {
  local dest="$TEST_ROOT/$1"
  mkdir -p "$dest"
  (cd "$ROOT" && tar -cf - --exclude=.git .) | (cd "$dest" && tar -xf -)
  printf '%s\n' "$dest"
}

expect_verify_failure() {
  local pkg="$1" why="$2"
  if "$pkg/install.sh" verify >/dev/null 2>&1; then
    fail "verify passed with $why"
  fi
}

pkg="$(copy_package plugin-mismatch)"
sed "s/\"version\": \"$version\"/\"version\": \"0.0.1\"/" "$pkg/.claude-plugin/plugin.json" > "$pkg/plugin.tmp"
mv "$pkg/plugin.tmp" "$pkg/.claude-plugin/plugin.json"
expect_verify_failure "$pkg" "a different plugin.json version"

pkg="$(copy_package readme-mismatch)"
sed "s/^Version $version,/Version 0.0.1,/" "$pkg/README.md" > "$pkg/readme.tmp"
mv "$pkg/readme.tmp" "$pkg/README.md"
expect_verify_failure "$pkg" "a different README version"

pkg="$(copy_package changelog-missing)"
sed "s/^## $version /## 0.0.1 /" "$pkg/CHANGELOG.md" > "$pkg/changelog.tmp"
mv "$pkg/changelog.tmp" "$pkg/CHANGELOG.md"
expect_verify_failure "$pkg" "no changelog entry for the version"

echo "release tests passed"
