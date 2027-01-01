#!/usr/bin/env bash
# The installer must not lose anything the user made or edited. Each case runs on its own in a new
# home folder and a new project (with spaces in their names), and every case runs even if one fails.

set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TEST_ROOT="$(mktemp -d)"
trap 'rm -rf "$TEST_ROOT"' EXIT

cases=0
failed=0

die() { printf '    %s\n' "$*" >&2; exit 1; }

# check <name> <function>: runs one case in a subshell with HOME, P (a project), PG (its .github),
# PC (its .claude), S (a skill of ours, relative to either), CS (~/.copilot/skills), CA
# (~/.copilot/agents), OUT (the last run's output) and MINE (a folder of the user's own, outside both).
check() {
  local name="$1" fn="$2"
  cases=$((cases + 1))
  if (
    HOME="$TEST_ROOT/case $cases/home"; export HOME
    P="$TEST_ROOT/case $cases/my project"; PG="$P/.github"; PC="$P/.claude"; S="skills/ios-playbook"
    CS="$HOME/.copilot/skills"; CA="$HOME/.copilot/agents"
    OUT="$TEST_ROOT/case $cases/out"; MINE="$TEST_ROOT/case $cases/mine"
    mkdir -p "$HOME" "$P" "$MINE"
    printf 'my words\n' > "$MINE/SKILL.md"
    "$fn"
  ); then
    printf '  [ok] %s\n' "$name"
  else
    printf '  [FAIL] %s\n' "$name"
    failed=$((failed + 1))
  fi
}

# works <args>..., refuses <args>...: runs install.sh and expects that exit status.
works() { "${PACKAGE:-$ROOT}/install.sh" "$@" >"$OUT" 2>&1 || { cat "$OUT" >&2; die "install.sh $* failed"; }; }
refuses() { ! "${PACKAGE:-$ROOT}/install.sh" "$@" >"$OUT" 2>&1 || die "install.sh $* should have stopped"; }

says() { grep -qF -- "$1" "$OUT" || { cat "$OUT" >&2; die "the output does not say: $1"; }; }
quiet_about() { ! grep -qF -- "$1" "$OUT" || { cat "$OUT" >&2; die "the output should not say: $1"; }; }
has() { grep -qxF -- "$2" "$1" 2>/dev/null || die "$1 lost the line: $2"; }
there() { [[ -e "$1" || -L "$1" ]] || die "missing: $1"; }
gone() { [[ ! -e "$1" && ! -L "$1" ]] || die "still there: $1"; }
links_to() { [[ -L "$1" && "$(readlink "$1")" == "$2" ]] || die "$1 no longer links to $2"; }
same() { cmp -s "$1" "$2" || die "$1 differs from $2"; }
# snapshot <folder>: every path in it with its checksum or link target, to compare before and after.
snapshot() {
  (cd "$1" && find . | LC_ALL=C sort | while IFS= read -r f; do
    if [[ -L "$f" ]]; then printf '%s -> %s\n' "$f" "$(readlink "$f")"
    elif [[ -f "$f" ]]; then printf '%s %s\n' "$f" "$(cksum < "$f")"
    else printf '%s\n' "$f"
    fi
  done)
}
unchanged() { [[ "$(snapshot "$1")" == "$2" ]] || die "$1 changed"; }
# backups <path>: how many backups of it there are.
backups() { local n=0 f; for f in "$1".backup-*; do [[ ! -e "$f" && ! -L "$f" ]] || n=$((n + 1)); done; printf '%s\n' "$n"; }

both() { works "$@" --claude --copilot; }
no_files_in() { [[ -z "$(find "$1" -type f -o -type l)" ]] || die "left behind: $(find "$1" -type f -o -type l)"; }
# copy_package <folder>: a second copy of this package, as a clone in another place would be.
copy_package() {
  mkdir -p "$1"
  cp -R "$ROOT/install.sh" "$ROOT/skills" "$ROOT/agents" "$ROOT/instructions" "$ROOT/scripts" "$1/"
}

# --- Your own symlinks

personal_symlinks() {
  mkdir -p "$CS" "$CA" "$MINE/ios-playbook"
  ln -s "$MINE/ios-playbook" "$CS/ios-playbook"
  ln -s "$MINE/SKILL.md" "$CA/ios-playbook.agent.md"
  local before; before="$(snapshot "$HOME")"
  refuses personal --claude --copilot
  says "$CS/ios-playbook (a symlink to $MINE/ios-playbook)"
  says "$CA/ios-playbook.agent.md"
  unchanged "$HOME" "$before"
  works uninstall-personal
  unchanged "$HOME" "$before"
  says "Skipped $CS/ios-playbook"
}
check "personal: your own symlinks stop the install, and nothing is changed" personal_symlinks

personal_symlinks_force() {
  mkdir -p "$CS" "$MINE/ios-playbook"
  ln -s "$MINE/ios-playbook" "$CS/ios-playbook"
  works personal --copilot --force
  links_to "$CS/ios-playbook" "$ROOT/$S"
  [[ "$(backups "$CS/ios-playbook")" == 1 ]] || die "no backup of the symlink"
  links_to "$(echo "$CS"/ios-playbook.backup-*)" "$MINE/ios-playbook"
  there "$MINE/ios-playbook"
}
check "personal --force: a symlink of yours is backed up" personal_symlinks_force

project_symlinks() {
  mkdir -p "$PG/skills" "$PC/skills" "$MINE/ios-playbook"
  printf 'my words\n' > "$MINE/ios-playbook/SKILL.md"
  printf '1.1.7\n' > "$MINE/ios-playbook/.ios-playbook-managed"
  ln -s "$MINE/ios-playbook" "$PC/$S"
  ln -s "$MINE/ios-playbook" "$PG/$S"
  local before; before="$(snapshot "$P")"
  refuses project "$P"
  unchanged "$P" "$before"
  works uninstall-project "$P"
  unchanged "$P" "$before"
  has "$MINE/ios-playbook/SKILL.md" "my words"
}
check "project: your own symlinks stop the install and survive an uninstall" project_symlinks

# --- Links to this package that moved

moved_clone() {
  local old="$TEST_ROOT/case $cases/ios-agent-playbook-old"
  copy_package "$old"
  PACKAGE="$old" both personal
  both personal                       # switched to another copy that is still there
  links_to "$CS/ios-playbook" "$ROOT/$S"
  links_to "$CA/ios-playbook.agent.md" "$ROOT/agents/ios-playbook.agent.md"
  PACKAGE="$old" both personal
  rm -rf "$old"
  both personal                       # the old copy was deleted
  links_to "$HOME/.claude/$S" "$ROOT/$S"
  [[ "$(backups "$CS/ios-playbook")" == 0 ]] || die "made a needless backup"
}
check "personal: links to another copy of this package are updated" moved_clone

package_alias() {
  mkdir -p "$CS"
  ln -s "$ROOT" "$MINE/alias"
  ln -s "$MINE/alias/$S" "$CS/ios-playbook"
  works uninstall-personal
  gone "$CS/ios-playbook"
}
check "uninstall-personal: a link that reaches this package another way is removed" package_alias

package_folder() {
  local clone="$TEST_ROOT/case $cases/clone"
  copy_package "$clone"
  mkdir -p "$HOME/.copilot"
  ln -s "$clone/skills" "$CS"
  local before; before="$(snapshot "$clone/skills")"
  PACKAGE="$clone" works personal --copilot --force
  unchanged "$clone/skills" "$before"
  PACKAGE="$clone" works uninstall-personal
  unchanged "$clone/skills" "$before"
}
check "a skills folder that links to the package itself is left alone" package_folder

# --- Your own files that mention this package

own_files() {
  mkdir -p "$PG/instructions" "$PG/agents" "$CA"
  printf 'My agent, based on the iOS Playbook.\n' | tee "$PG/agents/ios-playbook.agent.md" > "$CA/ios-playbook.agent.md"
  printf 'Our rules, next to ios-playbook.\n' > "$PG/instructions/ios-playbook.instructions.md"
  local before; before="$(snapshot "$P")"
  refuses project "$P" --claude --copilot
  says "$PG/instructions/ios-playbook.instructions.md already exists"
  says "$PG/agents/ios-playbook.agent.md already exists"
  unchanged "$P" "$before"
  works uninstall-project "$P"
  unchanged "$P" "$before"
  refuses personal --copilot
  works uninstall-personal
  has "$CA/ios-playbook.agent.md" "My agent, based on the iOS Playbook."
  works project "$P" --copilot --force
  same "$PG/agents/ios-playbook.agent.md" "$ROOT/agents/ios-playbook.agent.md"
  has "$(echo "$PG"/agents/ios-playbook.agent.md.backup-*)" "My agent, based on the iOS Playbook."
  has "$(echo "$PG"/instructions/ios-playbook.instructions.md.backup-*)" "Our rules, next to ios-playbook."
}
check "your own agent and instructions files that mention the Playbook are kept" own_files

edited_files() {
  both project "$P"
  printf 'my edit\n' >> "$PG/agents/ios-playbook.agent.md"
  printf 'my edit\n' >> "$PG/instructions/ios-playbook.instructions.md"
  refuses project "$P"
  has "$PG/agents/ios-playbook.agent.md" "my edit"
  works uninstall-project "$P"
  has "$PG/agents/ios-playbook.agent.md" "my edit"
  has "$PG/instructions/ios-playbook.instructions.md" "my edit"
  says "Skipped $PG/agents/ios-playbook.agent.md"
}
check "an installed agent or instructions file you edited is kept" edited_files

half_install() {
  mkdir -p "$PG/$S"
  printf 'mine\n' > "$PG/$S/SKILL.md"
  printf '# Ours\n' > "$P/CLAUDE.md"
  local before; before="$(snapshot "$P")"
  refuses project "$P" --claude --copilot
  unchanged "$P" "$before"
}
check "a refusal for one tool leaves the other tool's files alone too" half_install

# --- Files in an installed skill folder

added_file() {
  both project "$P"
  printf 'my notes\n' > "$PG/$S/references/our-notes.md"
  printf 'my notes\n' > "$PC/$S/our notes.md"
  works project "$P"
  has "$PG/$S/references/our-notes.md" "my notes"
  has "$PC/$S/our notes.md" "my notes"
  says "Kept your file $PG/$S/references/our-notes.md"
  works project "$P" --force
  has "$PG/$S/references/our-notes.md" "my notes"
  works uninstall-project "$P"
  has "$PG/$S/references/our-notes.md" "my notes"
  has "$PC/$S/our notes.md" "my notes"
  gone "$PG/$S/SKILL.md"
  gone "$PG/$S/.ios-playbook-managed"
  gone "$PC/$S/references"
}
check "a file you added to an installed skill folder stays" added_file

edited_skill() {
  both project "$P"
  printf 'my edit\n' >> "$PG/$S/SKILL.md"
  local before; before="$(snapshot "$P")"
  refuses project "$P"
  says "$PG/$S/SKILL.md already exists"
  unchanged "$P" "$before"
  works project "$P" --force
  same "$PG/$S/SKILL.md" "$ROOT/$S/SKILL.md"
  has "$(echo "$PG/$S"/SKILL.md.backup-*)" "my edit"
  printf 'my second edit\n' >> "$PG/$S/SKILL.md"
  works uninstall-project "$P"
  has "$PG/$S/SKILL.md" "my second edit"
  gone "$PG/$S/references"
}
check "an installed skill you edited is kept, or backed up with --force" edited_skill

copy_to_link() {
  both personal --copy
  printf 'my notes\n' > "$CS/ios-playbook/our-notes.md"
  refuses personal
  has "$CS/ios-playbook/our-notes.md" "my notes"
  works personal --force
  links_to "$CS/ios-playbook" "$ROOT/$S"
  has "$(echo "$CS"/ios-playbook.backup-*/our-notes.md)" "my notes"
  links_to "$HOME/.claude/$S" "$ROOT/$S"
  [[ "$(backups "$HOME/.claude/$S")" == 0 ]] || die "backed up an unedited copy"
}
check "going from --copy to links keeps a file you added" copy_to_link

dropped_file() {
  # A file that the last version installed and this one no longer ships.
  local old="$TEST_ROOT/case $cases/old"
  copy_package "$old"
  printf 'retired\n' > "$old/$S/references/retired.md"
  PACKAGE="$old" both project "$P"
  printf 'my edit\n' >> "$PC/$S/references/retired.md"
  works project "$P"
  gone "$PG/$S/references/retired.md"
  has "$PC/$S/references/retired.md" "my edit"
}
check "a file that is no longer shipped goes, unless you edited it" dropped_file

# --- Backups

same_second() {
  local bin="$TEST_ROOT/case $cases/bin"
  mkdir -p "$bin" "$CS/ios-playbook" "$CA"
  printf '#!/bin/sh\necho 20270101-000000\n' > "$bin/date"
  chmod +x "$bin/date"
  PATH="$bin:$PATH"
  printf 'first\n' | tee "$CS/ios-playbook/mine.md" > "$CA/ios-playbook.agent.md"
  works personal --copilot --force
  rm "$CS/ios-playbook" "$CA/ios-playbook.agent.md"
  mkdir "$CS/ios-playbook"
  printf 'second\n' | tee "$CS/ios-playbook/mine.md" > "$CA/ios-playbook.agent.md"
  works personal --copilot --force
  has "$CS/ios-playbook.backup-20270101-000000/mine.md" "first"
  has "$CS/ios-playbook.backup-20270101-000000-2/mine.md" "second"
  has "$CA/ios-playbook.agent.md.backup-20270101-000000" "first"
  has "$CA/ios-playbook.agent.md.backup-20270101-000000-2" "second"
}
check "--force twice in the same second keeps both backups" same_second

# --- Something of yours where a record, a file or a folder has to go

M=".ios-playbook-managed"

foreign_records() {
  local where before
  printf 'my notes\n' > "$MINE/notes"
  for where in "$PG/$M" "$PC/$M"; do
    rm -rf "$P"; mkdir -p "$(dirname "$where")"
    ln -s "$MINE/notes" "$where"
    before="$(snapshot "$P")"
    refuses project "$P" --claude --copilot
    says "$where (a symlink to $MINE/notes)"
    unchanged "$P" "$before"
    works uninstall-project "$P"
    unchanged "$P" "$before"
    both project "$P" --force
    [[ -f "$where" && ! -L "$where" ]] || die "$where is not a new record"
    links_to "$(echo "$where".backup-*)" "$MINE/notes"
    [[ "$(cat "$MINE/notes")" == "my notes" ]] || die "the file behind the symlink changed"
    both project "$P"
    [[ "$(backups "$where")" == 1 ]] || die "a second install backed up our own record"
  done
  rm -rf "$P"; mkdir -p "$PG/$M"
  printf 'my words\n' > "$PG/$M/mine.txt"
  refuses project "$P" --copilot
  works project "$P" --copilot --force
  has "$(echo "$PG/$M".backup-*)/mine.txt" "my words"
}
check "a symlink or folder of yours where a project record goes is kept" foreign_records

personal_record() {
  mkdir -p "$HOME/.copilot"
  printf 'my notes\n' > "$HOME/.copilot/$M"
  local before; before="$(snapshot "$HOME")"
  refuses personal --copy --copilot
  says "$HOME/.copilot/$M already exists"
  unchanged "$HOME" "$before"
  works personal --copilot
  works uninstall-personal
  says "Skipped $HOME/.copilot/$M"
  has "$HOME/.copilot/$M" "my notes"
  works personal --copy --copilot --force
  has "$(echo "$HOME/.copilot/$M".backup-*)" "my notes"
}
check "a file of yours where the personal record goes is kept" personal_record

foreign_skill_record() {
  printf 'my notes\n' > "$MINE/notes"
  works project "$P" --claude
  rm "$PC/$S/$M"
  ln -s "$MINE/notes" "$PC/$S/$M"
  local before; before="$(snapshot "$P")"
  refuses project "$P" --claude
  says "its $M is not one this script wrote"
  unchanged "$P" "$before"
  works project "$P" --claude --force
  [[ "$(cat "$MINE/notes")" == "my notes" ]] || die "the file behind the symlink changed"
  links_to "$(echo "$PC/$S".backup-*)/$M" "$MINE/notes"
  same "$PC/$S/SKILL.md" "$ROOT/$S/SKILL.md"
}
check "a symlink of yours in place of a skill folder's record is not written through" foreign_skill_record

folder_for_file() {
  local file="$PC/$S/SKILL.md" before
  works project "$P" --claude
  rm "$file"
  mkdir "$file"
  before="$(snapshot "$P")"
  refuses project "$P" --claude
  says "$file already exists"
  unchanged "$P" "$before"
  printf 'my words\n' > "$file/mine.txt"
  works project "$P" --claude --force
  same "$file" "$ROOT/$S/SKILL.md"
  has "$(echo "$file".backup-*)/mine.txt" "my words"
}
check "a folder where a skill file goes stops the install, or is backed up with --force" folder_for_file

file_for_folder() {
  mkdir -p "$PG"
  printf 'my words\n' > "$PG/agents"
  local before; before="$(snapshot "$P")"
  refuses project "$P" --claude --copilot
  says "$PG/agents is not a folder"
  unchanged "$P" "$before"
  refuses project "$P" --claude --copilot --force
  unchanged "$P" "$before"
  rm "$PG/agents"
  mkdir "$P/CLAUDE.md"
  before="$(snapshot "$P")"
  refuses project "$P" --claude --copilot --force
  says "$P/CLAUDE.md is not a file"
  unchanged "$P" "$before"
}
check "a file where a folder goes, or the other way round, stops the install before it starts" file_for_folder

# --- A Playbook that iOS Swift Master installed in the same places

swift_master_links() {
  local sm="$MINE/ios-swift-master-copilot"
  mkdir -p "$sm/playbook" "$CS" "$CA"
  cp -R "$ROOT/skills" "$ROOT/agents" "$sm/playbook/"
  printf 'BLOCK_START="<!-- ios-swift-master:start -->"\n' > "$sm/install.sh"
  ln -s "$sm/playbook/$S" "$CS/ios-playbook"
  ln -s "$sm/playbook/agents/ios-playbook.agent.md" "$CA/ios-playbook.agent.md"
  works uninstall-personal
  links_to "$CS/ios-playbook" "$sm/playbook/$S"
  links_to "$CA/ios-playbook.agent.md" "$sm/playbook/agents/ios-playbook.agent.md"
  works personal --copilot            # asking for this package by name takes over the link
  links_to "$CS/ios-playbook" "$ROOT/$S"
  links_to "$CA/ios-playbook.agent.md" "$ROOT/agents/ios-playbook.agent.md"
  there "$sm/playbook/$S/SKILL.md"
}
check "Swift Master's links survive our uninstall, and an install replaces them" swift_master_links

swift_master_copies() {
  local how
  for how in "2.1.10 (Swift 6.4, iOS 27.1, Xcode 27.3)" "2.1.9 (Swift 6.4, iOS 27.1, Xcode 27.3)"; do
    rm -rf "$PG"
    mkdir -p "$PG/skills" "$PG/agents"
    cp -R "$ROOT/$S" "$PG/skills/"
    cp "$ROOT/agents/ios-playbook.agent.md" "$PG/agents/"
    printf '%s\n' "$how" > "$PG/$S/.ios-swift-master-managed"
    if [[ "$how" == "2.1.10 "* ]]; then
      printf '%s SKILL.md\n' "$(cksum < "$PG/$S/SKILL.md")" >> "$PG/$S/.ios-swift-master-managed"
      printf '%s\n%s agents/ios-playbook.agent.md\n' "$how" "$(cksum < "$PG/agents/ios-playbook.agent.md")" > "$PG/.ios-swift-master-managed"
    fi
    local before; before="$(snapshot "$P")"
    refuses project "$P" --copilot
    says "$PG/$S (a copy from iOS Swift Master)"
    unchanged "$P" "$before"
    works uninstall-project "$P"
    unchanged "$P" "$before"
  done
}
check "Swift Master's copies survive our install and uninstall" swift_master_copies

# --- The managed block in CLAUDE.md, AGENTS.md and .github/copilot-instructions.md

START='<!-- ios-playbook:start -->'
END='<!-- ios-playbook:end -->'

unpaired_markers() {
  local file text
  for file in CLAUDE.md AGENTS.md .github/copilot-instructions.md; do
    for text in "# Ours|$START|old block|# More of ours" "$END|# Ours" \
                "$START|block|# Ours|$START|block|$END" "$END|# Ours|$START"; do
      rm -rf "$P"; mkdir -p "$PG"
      printf '%s\n' "$text" | tr '|' '\n' > "$P/$file"
      local before; before="$(snapshot "$P")"
      refuses project "$P" --claude --copilot
      says "marker on line"
      unchanged "$P" "$before"
      refuses project "$P" --claude --copilot --force
      unchanged "$P" "$before"
      refuses uninstall-project "$P"
      quiet_about "Removed"
      unchanged "$P" "$before"
      works verify "$P"
      says "marker on line"
    done
  done
}
check "unpaired block markers stop install and uninstall" unpaired_markers

spaced_block() {
  local file eol
  for eol in '\r' '  '; do
    for file in "$P/CLAUDE.md" "$PG/copilot-instructions.md"; do
      rm -rf "$P"; mkdir -p "$P"
      both project "$P"
      printf '# Ours\n\n%s\n\n# After\n' "$(cat "$file")" | awk -v eol="$eol" '{ printf "%s%s\n", $0, eol }' > "$P/new"
      cat "$P/new" > "$file"; rm "$P/new"
      cp "$file" "$MINE/spaced.md"
      works project "$P"
      [[ "$(grep -c "$START" "$file")" == 1 ]] || die "the block is there twice"
      cat "$MINE/spaced.md" > "$file"
      [[ "$eol" == '\r' ]] || continue     # trailing spaces inside the text make it an edited block
      works uninstall-project "$P"
      ! grep -q "$START" "$file" || die "the block is still there"
      grep -q '# Ours' "$file" && grep -q '# After' "$file" || die "text around the block was lost"
    done
  done
}
check "a block with Windows line endings or trailing spaces is updated in place" spaced_block

spaced_markers() {
  local file="$P/CLAUDE.md"
  printf '# Ours\n' > "$file"
  works project "$P" --claude
  sed 's/^\(<!-- ios-playbook:[a-z]* -->\)$/\1  /' "$file" > "$P/new"; cat "$P/new" > "$file"; rm "$P/new"
  grep -q "$START  " "$file" || die "the test did not add spaces"
  works uninstall-project "$P"
  [[ "$(cat "$file")" == "# Ours" ]] || die "uninstall did not remove just the block"
}
check "a block whose markers have trailing spaces is removed" spaced_markers

mentioned_marker() {
  printf 'Do not touch the `%s` line.\n' "$START" > "$P/CLAUDE.md"
  works project "$P"
  works uninstall-project "$P"
  has "$P/CLAUDE.md" "Do not touch the \`$START\` line."
  works uninstall-project "$P"
  quiet_about "managed block"
}
check "a marker named in a sentence is only text" mentioned_marker

no_block() {
  printf '# Ours\n\n\n' > "$P/CLAUDE.md"
  : > "$P/AGENTS.md"
  local before; before="$(snapshot "$P")"
  works uninstall-project "$P"
  unchanged "$P" "$before"
}
check "uninstall leaves an instruction file with no block as it is" no_block

edited_block() {
  local file
  for file in CLAUDE.md .github/copilot-instructions.md; do
    both project "$P"
    awk -v s="$START" '{ print } $0 == s { print "my line in the block" }' "$P/$file" > "$P/new"
    mv "$P/new" "$P/$file"
    works project "$P"
    has "$(echo "$P/$file".backup-*)" "my line in the block"
    awk -v s="$START" '{ print } $0 == s { print "my second line" }' "$P/$file" > "$P/new"
    mv "$P/new" "$P/$file"
    works uninstall-project "$P"
    has "$P/$file" "my second line"
    says "Left the managed block"
  done
}
check "text you added inside the block is saved" edited_block

linked_instructions() {
  printf '# Shared\n' > "$P/AGENTS.md"
  ln -s AGENTS.md "$P/CLAUDE.md"
  works project "$P" --claude
  works project "$P" --claude
  links_to "$P/CLAUDE.md" AGENTS.md
  [[ "$(grep -c "$START" "$P/AGENTS.md")" == 1 ]] || die "the block should be there once"
  works uninstall-project "$P"
  links_to "$P/CLAUDE.md" AGENTS.md
  [[ "$(cat "$P/AGENTS.md")" == "# Shared" ]] || die "uninstall did not remove just the block"
  : > "$P/AGENTS.md"
  works project "$P" --claude
  works uninstall-project "$P"
  links_to "$P/CLAUDE.md" AGENTS.md
  there "$P/AGENTS.md"
}
check "a CLAUDE.md that links to AGENTS.md stays a symlink" linked_instructions

# --- Installs and uninstalls that should stay quiet

clean_round_trip() {
  both project "$P"
  works project "$P"
  quiet_about "[warn]"
  [[ "$(cd "$P" && echo .ios*)" == ".ios*" ]] || die "put a record in the top folder of the repo"
  works uninstall-project "$P"
  quiet_about "[warn]"
  no_files_in "$P"
  both project "$P"
  rm "$PG/agents/ios-playbook.agent.md" "$PG/copilot-instructions.md" "$P/CLAUDE.md"   # removed by hand first
  works uninstall-project "$P"
  no_files_in "$P"
  both personal
  works personal --copy
  works personal
  quiet_about "[warn]"
  works personal --copy
  works uninstall-personal
  quiet_about "[warn]"
  no_files_in "$HOME"
}
check "an untouched install updates and uninstalls with nothing left behind" clean_round_trip

old_install() {
  # What 1.1.7 and earlier left: a marker with only a version, and nothing for files and blocks.
  both project "$P"
  printf '1.1.7\n' | tee "$PG/$S/.ios-playbook-managed" > "$PC/$S/.ios-playbook-managed"
  rm "$PG/.ios-playbook-managed" "$PC/.ios-playbook-managed"
  works project "$P"
  quiet_about "[warn]"
  works uninstall-project "$P"
  quiet_about "[warn]"
  no_files_in "$P"
}
check "an install by an older version updates and uninstalls cleanly" old_install

windows_checkout() {
  both project "$P"
  find "$P" -type f | while IFS= read -r f; do
    awk '{ sub(/\r$/, ""); printf "%s\r\n", $0 }' "$f" > "$f.crlf"; cat "$f.crlf" > "$f"; rm "$f.crlf"
  done
  works project "$P"
  quiet_about "[warn]"
}
check "a project checked out with Windows line endings updates cleanly" windows_checkout

force_hint() {
  mkdir -p "$PG/$S"
  printf 'mine\n' > "$PG/$S/SKILL.md"
  export IOS_PLAYBOOK_BOOTSTRAP="https://example.com/install.sh"
  refuses project "$P" --copilot
  says "curl -fsSL https://example.com/install.sh | bash -s -- project $(printf %q "$P") --copilot --force"
}
check "the one-line install says how to add --force" force_hint

if [[ "$failed" -gt 0 ]]; then
  printf 'FAIL: %s of %s cases\n' "$failed" "$cases" >&2
  exit 1
fi
printf 'All %s cases passed.\n' "$cases"
