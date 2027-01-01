#!/usr/bin/env bash
# ios-playbook installer for Claude Code and GitHub Copilot
# (VS Code, Copilot CLI, Copilot for Xcode).
# Safe to run repeatedly. Run ./install.sh help for usage.

set -euo pipefail

VERSION="1.1.8"
SKILL_NAME="ios-playbook"
AGENT_FILE="ios-playbook.agent.md"
INSTRUCTIONS_FILE="ios-playbook.instructions.md"
BLOCK_START="<!-- ios-playbook:start -->"
BLOCK_END="<!-- ios-playbook:end -->"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC_SKILL="$SCRIPT_DIR/skills/$SKILL_NAME"
SRC_AGENT="$SCRIPT_DIR/agents/$AGENT_FILE"
SRC_INSTRUCTIONS="$SCRIPT_DIR/instructions/$INSTRUCTIONS_FILE"
SRC_BLOCK="$SRC_SKILL/assets/agents-block.md"
# What this script installed is recorded in a file of this name, in each copied skill folder and in
# .github/, .claude/ or ~/.copilot/ for the single files and managed blocks. Line 1 is the version;
# each line after it is "<cksum> <bytes> <name>" for one file. Versions up to 1.1.7 wrote line 1
# only, and only in skill folders, so their files are recognized by the checksums in LEGACY_LIST.
MARKER=".ios-playbook-managed"
LEGACY_LIST="$SCRIPT_DIR/scripts/legacy-files.txt"
# iOS Swift Master can install the Playbook in the same places, and records it in files of this name.
SWIFT_MASTER_MARKER=".ios-swift-master-managed"

COPY_MODE=0
WANT_CLAUDE=0
WANT_COPILOT=0
FORCE=0

info()  { printf '  %s\n' "$*"; }
ok()    { printf '  [ok] %s\n' "$*"; }
warn()  { printf '  [warn] %s\n' "$*" >&2; }
fail()  { printf '  [error] %s\n' "$*" >&2; exit 1; }

usage() {
  cat <<EOF
ios-playbook installer $VERSION

Usage:
  ./install.sh personal [--claude] [--copilot] [--copy] [--force]
      Install for all projects on this Mac (symlinks by default).
        Claude Code:  ~/.claude/skills/$SKILL_NAME
        Copilot:      ~/.copilot/skills/$SKILL_NAME
                      ~/.copilot/agents/$AGENT_FILE
      With neither --claude nor --copilot, installs for each tool whose home
      folder exists (~/.claude, ~/.copilot), or for both if neither exists.
      --copy    copy files instead of symlinking
      --force   replace files, folders and symlinks that you made or edited (a timestamped backup is kept)

  ./install.sh project <path-to-repo> [--claude] [--copilot] [--force]
      Install into one repository. Files are copied so they can be committed.
        Claude Code:  .claude/skills/$SKILL_NAME/
                      CLAUDE.md (managed block; AGENTS.md is used if it exists and CLAUDE.md does not)
        Copilot:      .github/skills/$SKILL_NAME/
                      .github/agents/$AGENT_FILE
                      .github/instructions/$INSTRUCTIONS_FILE
                      .github/copilot-instructions.md (managed block)
      With neither flag, installs for each tool the repo already uses, or for both.
      AGENTS.md next to Copilot's files counts as using both.
      Required for Copilot for Xcode, which reads the agent from the repo.

  Without --force, an install stops before changing anything if something you made or edited is in
  the way. Files you added to an installed skill folder are always kept.

  ./install.sh uninstall-personal
  ./install.sh uninstall-project <path-to-repo>
  ./install.sh verify [<path-to-repo>]
  ./install.sh help
EOF
}

check_sources() {
  [[ -f "$SRC_SKILL/SKILL.md" ]] || fail "Missing $SRC_SKILL/SKILL.md. Run this script from the package folder."
  [[ -f "$SRC_AGENT" ]] || fail "Missing $SRC_AGENT"
  [[ -f "$SRC_INSTRUCTIONS" ]] || fail "Missing $SRC_INSTRUCTIONS"
  [[ -f "$SRC_BLOCK" ]] || fail "Missing $SRC_BLOCK"
  [[ -f "$LEGACY_LIST" ]] || fail "Missing $LEGACY_LIST"
  local name
  name="$(awk -F': *' '/^name:/{print $2; exit}' "$SRC_SKILL/SKILL.md" | tr -d "\"'")"
  [[ "$name" == "$SKILL_NAME" ]] || fail "SKILL.md name '$name' does not match folder '$SKILL_NAME'"
}

# lint_skill: the checks that make a skill load everywhere.
lint_skill() {
  local skill_md="$SRC_SKILL/SKILL.md" desc lines missing=0 ref
  desc="$(awk '/^description:/{sub(/^description:[[:space:]]*/, ""); print; exit}' "$skill_md")"
  desc="${desc#\'}"; desc="${desc%\'}"
  [[ -n "$desc" ]] || fail "SKILL.md has no description"
  [[ ${#desc} -le 1024 ]] || fail "SKILL.md description is ${#desc} characters (limit 1024)"
  ok "Description is ${#desc} characters (limit 1024)"
  lines="$(wc -l < "$skill_md" | tr -d ' ')"
  [[ "$lines" -le 500 ]] || fail "SKILL.md is $lines lines (limit 500)"
  ok "SKILL.md is $lines lines (limit 500)"
  while IFS= read -r ref; do
    [[ -z "$ref" ]] && continue
    if [[ ! -f "$SRC_SKILL/$ref" ]]; then
      warn "SKILL.md links to a missing file: $ref"
      missing=1
    fi
  done < <(grep -oE '\]\((references|assets|scripts)/[^)#]+' "$skill_md" | sed 's/^](//' | sort -u)
  [[ "$missing" == 0 ]] || fail "SKILL.md has broken links"
  ok "All files linked from SKILL.md exist"
  for ref in "$SRC_SKILL"/scripts/*.sh; do
    [[ -x "$ref" ]] || fail "Not executable: $ref"
  done
  ok "Helper scripts are executable"
}

# check_versions: the version in install.sh, the plugin manifest, the README
# and the changelog must agree, because a release is published from them.
# Files missing from a trimmed copy of the package are skipped.
check_versions() {
  local f v
  f="$SCRIPT_DIR/.claude-plugin/plugin.json"
  if [[ -f "$f" ]]; then
    v="$(sed -n 's/^[[:space:]]*"version":[[:space:]]*"\([^"]*\)".*/\1/p' "$f" | head -n 1)"
    [[ "$v" == "$VERSION" ]] || fail "plugin.json version '$v' does not match install.sh version '$VERSION'"
  fi
  f="$SCRIPT_DIR/README.md"
  if [[ -f "$f" ]]; then
    grep -q "^Version $VERSION," "$f" || fail "README.md does not say 'Version $VERSION,'"
  fi
  f="$SCRIPT_DIR/CHANGELOG.md"
  # Run with bash, so a copy that lost its execute permission is still checked.
  if [[ -f "$f" && -f "$SCRIPT_DIR/scripts/release-notes.sh" ]]; then
    bash "$SCRIPT_DIR/scripts/release-notes.sh" "$VERSION" "$f" >/dev/null 2>&1 \
      || fail "CHANGELOG.md has no entry for $VERSION"
  fi
  ok "Version $VERSION matches the plugin manifest, README and changelog"
}

# --- Telling this script's files from yours

# sum_of <file>: "<cksum> <bytes>", ignoring carriage returns so a Windows checkout matches.
sum_of() { LC_ALL=C tr -d '\r' < "$1" | cksum; }

# is_record <marker file>: true if an install wrote it: a plain file with a version on line 1 and
# only "<cksum> <bytes> <name>" lines after it. Anything else of that name is yours. iOS Swift
# Master's records look the same, with its tool versions in brackets on line 1.
is_record() {
  [[ -f "$1" && ! -L "$1" ]] && LC_ALL=C awk '
    { sub(/\r$/, "") }
    NR == 1 && !/^[0-9]+\.[0-9]+\.[0-9]+( \(.*\))?$/ { bad = 1 }
    NR > 1 && !/^[0-9]+ [0-9]+ ./ { bad = 1 }
    END { exit (bad || NR == 0) }
  ' "$1"
}

# recorded <marker file> <sum> <name>: true if an install wrote exactly this file.
recorded() {
  is_record "$1" && grep -qxF -- "$2 $3" <<<"$(LC_ALL=C tr -d '\r' < "$1")"
}

# shipped_before <sum> <package path>: true if a version up to 1.1.7 shipped exactly this file.
shipped_before() { grep -qxF -- "$1 $2" "$LEGACY_LIST"; }

# is_our_text <file> <package file> <marker file> <name in marker>: true if it is an unedited copy.
is_our_text() {
  local file="$1" src="$2" sum
  [[ -f "$file" && ! -L "$file" ]] || return 1
  [[ -f "$src" ]] && cmp -s "$file" "$src" && return 0
  sum="$(sum_of "$file")"
  recorded "$3" "$sum" "$4" || shipped_before "$sum" "${src#"$SCRIPT_DIR"/}"
}

# Single files are recorded one folder up: agents/x.agent.md in <root>/.ios-playbook-managed.
record_file() { printf '%s/%s\n' "$(dirname "$(dirname "$1")")" "$MARKER"; }
record_name() { printf '%s/%s\n' "$(basename "$(dirname "$1")")" "$(basename "$1")"; }

# set_record <marker file> <name> [<sum>]: replaces the line for <name>, or drops it without <sum>.
# A file or symlink of yours with that name is moved aside first. Only --force gets this far with one.
set_record() {
  local file="$1" name="$2" sum="${3:-}" lines="" nl=$'\n'
  if is_record "$file"; then
    lines="$(NAME="$name" awk '
      { sub(/\r$/, ""); n = $0; sub(/^[0-9]+ [0-9]+ /, "", n) }
      NR > 1 && n != ENVIRON["NAME"] { print }
    ' "$file")"
  elif [[ -z "$sum" ]]; then
    return 0
  elif [[ -e "$file" || -L "$file" ]]; then
    backup "$file"
  fi
  if [[ -n "$sum" ]]; then
    [[ -z "$lines" ]] || lines="$lines$nl"
    lines="$lines$sum $name"
  fi
  if [[ -n "$lines" ]]; then printf '%s\n%s\n' "$VERSION" "$lines" > "$file"; else rm -f "${file:?}"; fi
}

is_our_file() { is_our_text "$1" "$2" "$(record_file "$1")" "$(record_name "$1")"; }

# is_package_link <target> <path in package> <block name> <clone name>: true if the target is that
# path in a copy of the package with this block name. If the copy is gone, its folder name decides.
is_package_link() {
  local target="$1" rel="$2" root
  case "$target" in
    */"$rel") root="${target%/"$rel"}" ;;
    *) return 1 ;;
  esac
  if [[ -e "$root" ]]; then
    [[ -f "$root/install.sh" ]] && grep -qxF "BLOCK_START=\"<!-- $3:start -->\"" "$root/install.sh"
  else
    [[ "$(basename "$root")" == *"$4"* ]]
  fi
}

# link_target <symlink>: where it points, as a full path.
link_target() {
  local target
  target="$(readlink "$1")"
  [[ "$target" == /* ]] || target="$(dirname "$1")/$target"
  printf '%s\n' "${target%/}"
}

# is_our_link <symlink> <package path>: true if it points at this package, or at another copy of it
# (you moved the clone, or switched between a clone and the one-line install).
is_our_link() {
  local target
  target="$(link_target "$1")"
  [[ "$target" == "$2" ]] && return 0
  [[ -e "$2" && "$target" -ef "$2" ]] && return 0
  is_package_link "$target" "${2#"$SCRIPT_DIR"/}" ios-playbook ios-agent-playbook
}

# is_swift_master_link <symlink> <package path>: true if iOS Swift Master linked its copy of the
# Playbook here. An install may replace that link, but an uninstall leaves it to Swift Master.
is_swift_master_link() {
  is_package_link "$(link_target "$1")" "playbook/${2#"$SCRIPT_DIR"/}" ios-swift-master ios-swift-master
}

# is_swift_master_copy <path>: true if iOS Swift Master copied this skill folder or file here. The
# text can be the same as ours, so its record decides, unless this script recorded the file too.
is_swift_master_copy() {
  local p="$1" sum name skill
  if [[ -d "$p" ]]; then [[ -f "$p/$SWIFT_MASTER_MARKER" ]]; return; fi
  [[ -f "$p" ]] || return 1
  sum="$(sum_of "$p")"
  name="$(record_name "$p")"
  recorded "$(record_file "$p")" "$sum" "$name" && return 1
  recorded "$(dirname "$(dirname "$p")")/$SWIFT_MASTER_MARKER" "$sum" "$name" && return 0
  # Swift Master up to 2.1.9 recorded only the skill, with a marker that lists no files.
  skill="$(dirname "$(dirname "$p")")/skills/$SKILL_NAME/$SWIFT_MASTER_MARKER"
  [[ "$(basename "$p")" == "$AGENT_FILE" && -f "$skill" ]] && ! grep -qE '^[0-9]+ [0-9]+ ' "$skill"
}

# folder_files <folder>: every file and symlink in it, as relative paths, without the marker.
folder_files() {
  (cd "$1" && find . \( -type f -o -type l \) ! -path "./$MARKER" ! -name .DS_Store | sed 's#^\./##' | LC_ALL=C sort)
}

is_managed_folder() { [[ -d "$1" && ! -L "$1" ]] && is_record "$1/$MARKER"; }

# in_the_way <package path> <destination> <link|copy>: prints whatever of yours an install would
# have to replace, one path to a line. Nothing means it is safe to go ahead. With "record" as the
# package path, the destination is a marker file.
in_the_way() {
  local src="$1" dest="$2" mode="$3" rel
  [[ -e "$dest" || -L "$dest" ]] || return 0
  if [[ "$src" == "record" ]]; then
    is_record "$dest" || printf '%s\n' "$dest"
  elif [[ -L "$dest" ]]; then
    is_our_link "$dest" "$src" || is_swift_master_link "$dest" "$src" || printf '%s\n' "$dest"
  elif [[ "$dest" -ef "$src" ]]; then
    return 0
  elif [[ -d "$src" ]] && is_managed_folder "$dest"; then
    # A copy only needs its own names free. A link needs the whole folder gone.
    folder_files "$dest" | while IFS= read -r rel; do
      [[ "$mode" == "link" || -e "$src/$rel" ]] || continue
      is_our_text "$dest/$rel" "$src/$rel" "$dest/$MARKER" "$rel" || printf '%s\n' "$dest/$rel"
    done
    # A folder (or anything else that is not a file) where one of our files has to go.
    [[ "$mode" == "link" ]] || folder_files "$src" | while IFS= read -r rel; do
      [[ ! -e "$dest/$rel" || -L "$dest/$rel" || -f "$dest/$rel" ]] || printf '%s\n' "$dest/$rel"
    done
  else
    is_our_file "$dest" "$src" || printf '%s\n' "$dest"
  fi
}

# describe <path>: the path, and where it points if it is a symlink.
describe() {
  if [[ -L "$1" ]]; then printf '%s (a symlink to %s)\n' "$1" "$(readlink "$1")"
  elif is_swift_master_copy "$1"; then printf '%s (a copy from iOS Swift Master)\n' "$1"
  elif [[ -d "$1" ]] && { [[ -e "$1/$MARKER" || -L "$1/$MARKER" ]]; } && ! is_record "$1/$MARKER"; then
    printf '%s (its %s is not one this script wrote)\n' "$1" "$MARKER"
  else printf '%s\n' "$1"
  fi
}

# preflight_folders (<package path> <destination>)...: stops before anything is changed if a file, or
# a symlink to nothing, is where a folder has to go. --force does not replace those.
preflight_folders() {
  local dir found=0 last=""
  while [[ $# -gt 0 ]]; do
    dir="$(dirname "$2")"
    while [[ ! -e "$dir" && ! -L "$dir" ]]; do dir="$(dirname "$dir")"; done
    if [[ ! -d "$dir" && "$dir" != "$last" ]]; then
      warn "$dir is not a folder."
      found=1
      last="$dir"
    fi
    shift 2
  done
  [[ "$found" == 0 ]] || fail "Nothing was changed. Move what is listed above, then run this again."
}

# preflight <link|copy> (<package path> <destination>)...: stops before anything is changed if
# something of yours is in the way.
preflight() {
  local mode="$1" path found=0
  shift
  preflight_folders "$@"
  [[ "$FORCE" == 1 ]] && return 0
  while [[ $# -gt 0 ]]; do
    while IFS= read -r path; do
      [[ -n "$path" ]] || continue
      warn "$(describe "$path") already exists and was not installed by this script, or was edited since."
      found=1
    done <<<"$(in_the_way "$1" "$2" "$mode")"
    shift 2
  done
  [[ "$found" == 1 ]] || return 0
  if [[ -n "${IOS_PLAYBOOK_BOOTSTRAP:-}" ]]; then
    warn "With the one-line install, that is: curl -fsSL $IOS_PLAYBOOK_BOOTSTRAP | bash -s --$FORCE_ARGS"
  fi
  fail "Nothing was changed. Re-run with --force to back up what is listed above and replace it."
}

# --- Installing and removing

# backup <path> [copy]: moves it aside, or copies it, under a name nothing else has.
backup() {
  local target="$1" how="${2:-move}" base to n=2
  base="$target.backup-$(date +%Y%m%d-%H%M%S)"
  to="$base"
  while [[ -e "$to" || -L "$to" ]]; do to="$base-$n"; n=$((n + 1)); done
  if [[ "$how" == "copy" ]]; then
    cp "$target" "$to"
    warn "Saved a copy of $target as $to"
  else
    mv "$target" "$to"
    warn "Existing $target moved to $to"
  fi
}

# remove_our_files <folder> <package folder>: removes what this script put there and nothing else.
remove_our_files() {
  local dir="$1" src="$2" rel parent
  find "$dir" -type f -name .DS_Store -exec rm -f {} +
  while IFS= read -r rel; do
    [[ -n "$rel" ]] || continue
    is_our_text "$dir/$rel" "$src/$rel" "$dir/$MARKER" "$rel" || continue
    rm -f "${dir:?}/${rel:?}"
    parent="$(dirname "$dir/$rel")"
    while [[ "$parent" != "$dir" ]] && rmdir "$parent" 2>/dev/null; do parent="$(dirname "$parent")"; done
  done <<<"$(folder_files "$dir")"
}

# remove_folder <folder> <package folder>: the same, and the folder too unless files of yours are left.
remove_folder() {
  remove_our_files "$1" "$2"
  rm -f "${1:?}/${MARKER:?}"
  rmdir "$1" 2>/dev/null || true
}

# note_kept <folder>: says which files of yours are still in it.
note_kept() {
  local rel
  while IFS= read -r rel; do
    [[ -z "$rel" ]] || info "Kept your file $1/$rel"
  done <<<"$(folder_files "$1")"
}

# copy_folder <package folder> <destination>: copies it in and records each file it wrote.
copy_folder() {
  local src="$1" dest="$2" rel
  mkdir -p "$dest"
  cp -R "$src/." "$dest/"
  {
    printf '%s\n' "$VERSION"
    folder_files "$src" | while IFS= read -r rel; do printf '%s %s\n' "$(sum_of "$src/$rel")" "$rel"; done
  } > "$dest/$MARKER"
}

# place <package path> <destination> <link|copy>
place() {
  local src="$1" dest="$2" mode="$3" blocked path
  if [[ -L "$dest" && "$mode" == "link" && "$(readlink "$dest")" == "$src" ]]; then
    ok "Already linked: $dest"
    return 0
  fi
  if [[ ! -L "$dest" && "$dest" -ef "$src" ]]; then
    info "Left $dest as it is (it is this package's own copy)"
    return 0
  fi
  blocked="$(in_the_way "$src" "$dest" "$mode")"
  [[ -z "$blocked" || "$FORCE" == 1 ]] \
    || fail "$dest already exists and was not installed by this script, or was edited since. Re-run with --force to back it up and replace it."

  mkdir -p "$(dirname "$dest")"
  if [[ -d "$src" ]] && is_managed_folder "$dest"; then
    if [[ "$mode" == "link" ]]; then
      remove_folder "$dest" "$src"
      [[ ! -e "$dest" ]] || backup "$dest"
    else
      while IFS= read -r path; do [[ -z "$path" ]] || backup "$path"; done <<<"$blocked"
      remove_our_files "$dest" "$src"
      note_kept "$dest"
    fi
  elif [[ -n "$blocked" ]]; then
    backup "$dest"
  elif [[ -L "$dest" ]]; then
    [[ "$dest" -ef "$src" ]] || info "$dest was linked to $(readlink "$dest")"
    rm -f "${dest:?}"
  elif [[ -e "$dest" ]]; then
    rm -f "${dest:?}"
  fi

  if [[ "$mode" == "link" ]]; then
    ln -s "$src" "$dest"
    [[ -d "$src" ]] || set_record "$(record_file "$dest")" "$(record_name "$dest")"
    ok "Linked $dest"
  else
    if [[ -d "$src" ]]; then
      copy_folder "$src" "$dest"
    else
      cp "$src" "$dest"
      set_record "$(record_file "$dest")" "$(record_name "$dest")" "$(sum_of "$src")"
    fi
    ok "Copied $dest"
  fi
}

# remove_record <marker file>: removes it, unless it is something of yours with that name.
remove_record() {
  if is_record "$1"; then rm -f "${1:?}"
  elif [[ -e "$1" || -L "$1" ]]; then warn "Skipped $(describe "$1"): not installed by this script"
  fi
}

# remove_path <package path> <destination>: removes it only as far as this script put it there.
remove_path() {
  local src="$1" dest="$2"
  [[ -e "$dest" || -L "$dest" ]] || return 0
  if [[ -L "$dest" ]]; then
    if is_our_link "$dest" "$src"; then rm -f "${dest:?}"; ok "Removed $dest"
    elif is_swift_master_link "$dest" "$src"; then warn "Skipped $dest: it was installed by iOS Swift Master"
    else warn "Skipped $(describe "$dest"): not installed by this script"
    fi
  elif [[ "$dest" -ef "$src" ]]; then
    warn "Skipped $dest: it is this package's own copy"
  elif is_swift_master_copy "$dest"; then
    warn "Skipped $dest: it was installed by iOS Swift Master"
  elif is_managed_folder "$dest"; then
    remove_folder "$dest" "$src"
    if [[ -e "$dest" ]]; then
      ok "Removed this script's files from $dest"
      note_kept "$dest"
    else
      ok "Removed $dest"
    fi
  elif is_our_file "$dest" "$src"; then
    rm -f "${dest:?}"
    ok "Removed $dest"
  else
    warn "Skipped $dest: not installed by this script, or edited since"
  fi
}

# --- The managed block in CLAUDE.md, AGENTS.md and .github/copilot-instructions.md
# Marker lines are matched with surrounding spaces and a carriage return ignored. A marker named
# inside a sentence is text, not a marker.

BLOCK_HELP="Nothing was changed. Fix the $BLOCK_START and $BLOCK_END lines by hand, then run this again."

trim_trailing_blank() {
  LC_ALL=C awk '{ lines[NR] = $0 } END { n = NR; while (n > 0 && lines[n] ~ /^[[:space:]]*$/) n--; for (i = 1; i <= n; i++) print lines[i] }' "$1"
}

# block_state <file>: the number of blocks, or a description of what is wrong with the markers.
block_state() {
  LC_ALL=C awk -v s="$BLOCK_START" -v e="$BLOCK_END" '
    { t = $0; gsub(/^[[:space:]]+|[[:space:]]+$/, "", t) }
    bad != "" { next }
    t == s { if (open) bad = "a second start marker on line " NR " before the block from line " open " ends"; open = NR; n++ }
    t == e { if (!open) bad = "an end marker on line " NR " with no start marker"; open = 0 }
    END {
      if (bad == "" && open) bad = "a start marker on line " open " with no end marker"
      if (bad != "") print bad; else print n + 0
    }
  ' "$1"
}

# check_block <file>: warns and returns 1 if the markers do not pair up, because there is then no
# way to tell the managed block from your text.
check_block() {
  local state
  [[ -f "$1" ]] || return 0
  state="$(block_state "$1")"
  [[ "$state" == *[!0-9]* ]] || return 0
  warn "$1 has $state."
  return 1
}

# preflight_blocks <file>...: stops before anything is changed if any of them has unpaired markers.
preflight_blocks() {
  local file found=0
  for file in "$@"; do check_block "$file" || found=1; done
  [[ "$found" == 0 ]] || fail "$BLOCK_HELP"
}

# preflight_block_files <file>...: the same, if something other than a file is in the place of one.
preflight_block_files() {
  local file found=0
  for file in "$@"; do
    [[ -f "$file" || ( ! -e "$file" && ! -L "$file" ) ]] && continue
    warn "$(describe "$file") is not a file."
    found=1
  done
  [[ "$found" == 0 ]] || fail "Nothing was changed. Move what is listed above, then run this again."
}

# block_text <file> <n>: the nth block, markers included.
block_text() {
  LC_ALL=C awk -v s="$BLOCK_START" -v e="$BLOCK_END" -v want="$2" '
    { t = $0; gsub(/^[[:space:]]+|[[:space:]]+$/, "", t) }
    t == s { n++; inside = 1; if (n == want) print s; next }
    t == e { if (inside && n == want) print e; inside = 0; next }
    inside && n == want { print }
  ' "$1"
}

# block_record <file>: where its block is recorded. Nothing extra goes in the top folder of the repo.
block_record() {
  local dir
  dir="$(dirname "$1")"
  case "$(basename "$1")" in
    CLAUDE.md|AGENTS.md) printf '%s/.claude/%s\n' "$dir" "$MARKER" ;;
    *) printf '%s/%s\n' "$dir" "$MARKER" ;;
  esac
}

# block_edited <file>: true if a block holds text that no install wrote. Run check_block first.
block_edited() {
  local file="$1" count i sum
  [[ -f "$file" ]] || return 1
  count="$(block_state "$file")"
  for ((i = 1; i <= count; i++)); do
    sum="$(block_text "$file" "$i" | LC_ALL=C tr -d '\r' | cksum)"
    [[ "$sum" == "$(sum_of "$SRC_BLOCK")" ]] && continue
    recorded "$(block_record "$file")" "$sum" "$(basename "$file")" && continue
    shipped_before "$sum" "${SRC_BLOCK#"$SCRIPT_DIR"/}" && continue
    return 0
  done
  return 1
}

# strip_block <file>: the file without its blocks. Run check_block first.
strip_block() {
  LC_ALL=C awk -v s="$BLOCK_START" -v e="$BLOCK_END" '
    { t = $0; gsub(/^[[:space:]]+|[[:space:]]+$/, "", t) }
    t == s { skip = 1; next }
    t == e { skip = 0; next }
    !skip { print }
  ' "$1"
}

merge_block() {
  local file="$1" tmp
  mkdir -p "$(dirname "$file")"
  touch "$file"
  if block_edited "$file"; then backup "$file" copy; fi
  tmp="$(mktemp)"
  strip_block "$file" > "$tmp"
  trim_trailing_blank "$tmp" > "$tmp.trim"
  if [[ -s "$tmp.trim" ]]; then
    { cat "$tmp.trim"; printf '\n'; cat "$SRC_BLOCK"; } > "$file"
  else
    cat "$SRC_BLOCK" > "$file"
  fi
  rm -f "${tmp:?}" "${tmp:?}.trim"
  set_record "$(block_record "$file")" "$(basename "$file")" "$(sum_of "$SRC_BLOCK")"
  ok "Updated managed block in $file"
}

remove_block() {
  local file="$1" tmp
  [[ -f "$file" && "$(block_state "$file")" != 0 ]] || return 0
  if block_edited "$file"; then
    warn "Left the managed block in $file, because it was edited since it was installed"
    return 0
  fi
  tmp="$(mktemp)"
  strip_block "$file" > "$tmp"
  trim_trailing_blank "$tmp" > "$tmp.trim"
  if [[ ! -s "$tmp.trim" && ! -L "$file" ]]; then
    rm -f "${file:?}"
    ok "Removed $file (it only contained the managed block)"
  else
    cat "$tmp.trim" > "$file"
    ok "Removed managed block from $file"
  fi
  rm -f "${tmp:?}" "${tmp:?}.trim"
}

# claude_instruction_file <repo>: CLAUDE.md, or AGENTS.md when only that exists.
claude_instruction_file() {
  local repo="$1"
  if [[ ! -f "$repo/CLAUDE.md" && -f "$repo/AGENTS.md" ]]; then
    printf '%s\n' "$repo/AGENTS.md"
  else
    printf '%s\n' "$repo/CLAUDE.md"
  fi
}

# resolve_targets personal | resolve_targets project <repo>
resolve_targets() {
  [[ "$WANT_CLAUDE" == 1 || "$WANT_COPILOT" == 1 ]] && return 0
  if [[ "$1" == "personal" ]]; then
    [[ -d "$HOME/.claude" ]] && WANT_CLAUDE=1
    [[ -d "$HOME/.copilot" ]] && WANT_COPILOT=1
  else
    local repo="$2"
    if [[ -d "$repo/.claude" || -f "$repo/CLAUDE.md" ]]; then WANT_CLAUDE=1; fi
    if [[ -f "$repo/.github/copilot-instructions.md" || -d "$repo/.github/skills" \
          || -d "$repo/.github/agents" || -d "$repo/.github/instructions" ]]; then WANT_COPILOT=1; fi
    # AGENTS.md holds Claude Code's instructions when there is no CLAUDE.md, so beside Copilot's
    # files it means both tools. Alone it does not say which tool is used, so that installs for both.
    if [[ "$WANT_COPILOT" == 1 && -f "$repo/AGENTS.md" ]]; then WANT_CLAUDE=1; fi
  fi
  if [[ "$WANT_CLAUDE" == 0 && "$WANT_COPILOT" == 0 ]]; then
    WANT_CLAUDE=1
    WANT_COPILOT=1
  fi
  return 0
}

describe_targets() {
  if [[ "$WANT_CLAUDE" == 1 && "$WANT_COPILOT" == 1 ]]; then echo "Claude Code and Copilot"
  elif [[ "$WANT_CLAUDE" == 1 ]]; then echo "Claude Code"
  else echo "Copilot"
  fi
}

install_personal() {
  check_sources
  resolve_targets personal
  local mode="link"
  [[ "$COPY_MODE" == 1 ]] && mode="copy"
  echo "Installing the personal skill for $(describe_targets) ($mode mode)"
  local paths=()
  if [[ "$WANT_CLAUDE" == 1 ]]; then
    paths+=("$SRC_SKILL" "$HOME/.claude/skills/$SKILL_NAME")
  fi
  if [[ "$WANT_COPILOT" == 1 ]]; then
    paths+=("$SRC_SKILL" "$HOME/.copilot/skills/$SKILL_NAME" "$SRC_AGENT" "$HOME/.copilot/agents/$AGENT_FILE")
  fi
  if [[ "$WANT_COPILOT" == 1 && "$mode" == "copy" ]]; then paths+=(record "$HOME/.copilot/$MARKER"); fi
  preflight "$mode" "${paths[@]}"
  if [[ "$WANT_CLAUDE" == 1 ]]; then
    place "$SRC_SKILL" "$HOME/.claude/skills/$SKILL_NAME" "$mode"
  fi
  if [[ "$WANT_COPILOT" == 1 ]]; then
    place "$SRC_SKILL" "$HOME/.copilot/skills/$SKILL_NAME" "$mode"
    place "$SRC_AGENT" "$HOME/.copilot/agents/$AGENT_FILE" "$mode"
  fi
  echo
  if [[ "$WANT_CLAUDE" == 1 ]]; then
    info "Claude Code: type /$SKILL_NAME map in a repo to build its repo map, then /$SKILL_NAME <task>."
  fi
  if [[ "$WANT_COPILOT" == 1 ]]; then
    info "Copilot: restart VS Code (or run /skills reload in Copilot CLI), then pick the iOS Playbook agent or type /$SKILL_NAME."
    if [[ -n "${IOS_PLAYBOOK_BOOTSTRAP:-}" ]]; then
      info "Copilot for Xcode needs a project install:"
      info "  curl -fsSL $IOS_PLAYBOOK_BOOTSTRAP | bash -s -- project /path/to/repo"
    else
      info "Copilot for Xcode needs a project install: ./install.sh project /path/to/repo"
    fi
  fi
}

install_project() {
  local repo="${1:-}"
  [[ -n "$repo" ]] || fail "Provide a repository path: ./install.sh project /path/to/repo"
  [[ -d "$repo" ]] || fail "Not a directory: $repo"
  check_sources
  repo="$(cd "$repo" && pwd)"
  resolve_targets project "$repo"
  echo "Installing into $repo for $(describe_targets)"
  local claude_file paths=() block_files=()
  claude_file="$(claude_instruction_file "$repo")"
  if [[ "$WANT_CLAUDE" == 1 ]]; then
    block_files+=("$claude_file")
    paths+=("$SRC_SKILL" "$repo/.claude/skills/$SKILL_NAME" record "$repo/.claude/$MARKER")
  fi
  if [[ "$WANT_COPILOT" == 1 ]]; then
    block_files+=("$repo/.github/copilot-instructions.md")
    paths+=("$SRC_SKILL" "$repo/.github/skills/$SKILL_NAME" "$SRC_AGENT" "$repo/.github/agents/$AGENT_FILE")
    paths+=("$SRC_INSTRUCTIONS" "$repo/.github/instructions/$INSTRUCTIONS_FILE")
    paths+=(record "$repo/.github/$MARKER")
  fi
  preflight_block_files "${block_files[@]}"
  preflight_blocks "${block_files[@]}"
  preflight copy "${paths[@]}"
  if [[ "$WANT_CLAUDE" == 1 ]]; then
    place "$SRC_SKILL" "$repo/.claude/skills/$SKILL_NAME" copy
    merge_block "$claude_file"
  fi
  if [[ "$WANT_COPILOT" == 1 ]]; then
    place "$SRC_SKILL" "$repo/.github/skills/$SKILL_NAME" copy
    place "$SRC_AGENT" "$repo/.github/agents/$AGENT_FILE" copy
    place "$SRC_INSTRUCTIONS" "$repo/.github/instructions/$INSTRUCTIONS_FILE" copy
    merge_block "$repo/.github/copilot-instructions.md"
  fi
  echo
  info "Next: run the skill in map mode once (/$SKILL_NAME map) to create .playbook/repo-map.md and .playbook/risk-map.md."
  info "Commit the installed files if you want teammates and cloud agents to get them."
  if [[ "$WANT_COPILOT" == 1 ]]; then
    info "In Xcode: reopen the project in Copilot for Xcode and pick 'iOS Playbook' in the agent menu."
  fi
}

uninstall_personal() {
  echo "Removing personal install"
  remove_path "$SRC_SKILL" "$HOME/.claude/skills/$SKILL_NAME"
  remove_path "$SRC_AGENT" "$HOME/.copilot/agents/$AGENT_FILE"   # before the skill, whose marker it may need
  remove_path "$SRC_SKILL" "$HOME/.copilot/skills/$SKILL_NAME"
  remove_record "$HOME/.copilot/$MARKER"   # last, because the steps above read it
}

uninstall_project() {
  local repo="${1:-}"
  [[ -n "$repo" && -d "$repo" ]] || fail "Provide a repository path: ./install.sh uninstall-project /path/to/repo"
  repo="$(cd "$repo" && pwd)"
  echo "Removing project install from $repo"
  preflight_blocks "$repo/CLAUDE.md" "$repo/AGENTS.md" "$repo/.github/copilot-instructions.md"
  remove_path "$SRC_SKILL" "$repo/.claude/skills/$SKILL_NAME"
  remove_path "$SRC_AGENT" "$repo/.github/agents/$AGENT_FILE"
  remove_path "$SRC_SKILL" "$repo/.github/skills/$SKILL_NAME"
  remove_path "$SRC_INSTRUCTIONS" "$repo/.github/instructions/$INSTRUCTIONS_FILE"
  remove_block "$repo/CLAUDE.md"
  remove_block "$repo/AGENTS.md"
  remove_block "$repo/.github/copilot-instructions.md"
  remove_record "$repo/.claude/$MARKER"   # last, because the steps above read them
  remove_record "$repo/.github/$MARKER"
  info "The .playbook folder (repo map, risk map, plans) is yours and was left in place."
}

verify() {
  local repo="${1:-}" refs p
  [[ -z "$repo" || -d "$repo" ]] || fail "Not a directory: $repo"
  echo "ios-playbook $VERSION"
  check_sources
  ok "Package is valid (name matches folder, all files present)"
  lint_skill
  check_versions
  refs="$(find "$SRC_SKILL/references" -name '*.md' | wc -l | tr -d ' ')"
  ok "$refs reference files"
  for p in "$HOME/.claude/skills/$SKILL_NAME/SKILL.md" \
           "$HOME/.copilot/skills/$SKILL_NAME/SKILL.md" "$HOME/.copilot/agents/$AGENT_FILE"; do
    if [[ -e "$p" ]]; then ok "Found $p"; else info "Not installed: $p"; fi
  done
  if [[ -n "$repo" ]]; then
    for p in "$repo/.claude/skills/$SKILL_NAME/SKILL.md" "$repo/.github/skills/$SKILL_NAME/SKILL.md" \
             "$repo/.github/agents/$AGENT_FILE" "$repo/.github/instructions/$INSTRUCTIONS_FILE"; do
      if [[ -e "$p" ]]; then ok "Found $p"; else info "Not installed: $p"; fi
    done
    for p in "$repo/CLAUDE.md" "$repo/AGENTS.md" "$repo/.github/copilot-instructions.md"; do
      [[ -f "$p" ]] && check_block "$p" || continue
      [[ "$(block_state "$p")" == 0 ]] || ok "Managed block in $p"
    done
    for p in "$repo/.playbook/repo-map.md" "$repo/.playbook/risk-map.md"; do
      if [[ -e "$p" ]]; then ok "Found $p"; else info "Not created yet: $p (run the skill in map mode)"; fi
    done
  fi
}

cmd="${1:-help}"
shift || true
# The same command with --force, for the one-line install's advice. --force comes first, because
# after a "--" it would be read as a path.
FORCE_ARGS="$(printf ' %q' "$cmd" --force "$@")"
ARGS=()
OPTIONS_END=0
for arg in "$@"; do
  if [[ "$OPTIONS_END" == 1 ]]; then
    # "./" in front, so that cd and the other tools do not read the path as an option.
    case "$arg" in -*) arg="./$arg" ;; esac
    ARGS+=("$arg")
    continue
  fi
  case "$arg" in
    --) OPTIONS_END=1 ;;
    -h|--help) usage; exit 0 ;;
    --copy) COPY_MODE=1 ;;
    --claude) WANT_CLAUDE=1 ;;
    --copilot) WANT_COPILOT=1 ;;
    --force) FORCE=1 ;;
    -*) fail "Unknown option: $arg. Run ./install.sh help for usage, or put -- before a path that starts with a dash." ;;
    *) ARGS+=("$arg") ;;
  esac
done
set -- "${ARGS[@]+"${ARGS[@]}"}"

case "$cmd" in
  personal) install_personal ;;
  project) install_project "${1:-}" ;;
  uninstall-personal) uninstall_personal ;;
  uninstall-project) uninstall_project "${1:-}" ;;
  verify) verify "${1:-}" ;;
  help|-h|--help) usage ;;
  *) usage; exit 1 ;;
esac
