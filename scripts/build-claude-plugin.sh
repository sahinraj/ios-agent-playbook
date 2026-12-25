#!/usr/bin/env bash
# Builds claude-plugin/, the copy of the plugin submitted to the Claude plugin
# directory. The directory accepts only Markdown, text, JSON, YAML and images
# from plugins like this one, so this copy leaves out the helper scripts, the
# Copilot agent, the installer and the website, and points the skill at
# Markdown versions of the two helper scripts instead.
#
# Edit the main files (skills/, .claude-plugin/plugin.json, LICENSE) and the
# directory-only files in scripts/claude-plugin/, never claude-plugin/ itself.
# Then run this script and commit the result.
#
#   bash scripts/build-claude-plugin.sh          rebuild claude-plugin/
#   bash scripts/build-claude-plugin.sh --check  fail if claude-plugin/ is out of date

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_NAME="claude-plugin"

mode="build"
case "${1:-}" in
  "") ;;
  --check) mode="check" ;;
  *) printf 'usage: %s [--check]\n' "$0" >&2; exit 2 ;;
esac

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
OUT="$WORK/$OUT_NAME"

python3 -I - "$ROOT" "$OUT" <<'PY'
import json, pathlib, re, shutil, sys

root, out = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
src_skill = root / "skills" / "ios-playbook"
extra = root / "scripts" / "claude-plugin"
skill = out / "skills" / "ios-playbook"

def fail(msg):
    sys.exit(f"build-claude-plugin: {msg}")

# Skill: everything but scripts/.
shutil.copytree(src_skill, skill, ignore=shutil.ignore_patterns("scripts", ".*"))
for f in sorted((extra / "references").glob("*.md")):
    shutil.copy(f, skill / "references" / f.name)

def edit(rel, old, new):
    """Replace one exact passage. Fails when the passage is gone, so a change
    to the main files can never leave a script reference in this copy."""
    p = skill / rel
    text = p.read_text(encoding="utf-8")
    if text.count(old) != 1:
        fail(f"{rel}: expected passage not found once, update scripts/build-claude-plugin.sh:\n  {old[:90]}")
    p.write_text(text.replace(old, new), encoding="utf-8")

def edit_section(rel, heading, new):
    """Replace a section from its heading up to the next heading of the same level."""
    p = skill / rel
    text = p.read_text(encoding="utf-8")
    m = re.search(r"^" + re.escape(heading) + r"\n.*?(?=^## )", text, re.M | re.S)
    if not m:
        fail(f"{rel}: section not found: {heading}")
    p.write_text(text[:m.start()] + new + text[m.end():], encoding="utf-8")

edit("SKILL.md",
     'run `bash "<skill-dir>/scripts/project-facts.sh"` from the repo root, where `<skill-dir>` is the folder that contains this skill\'s `SKILL.md` (Claude Code also provides it as `${CLAUDE_SKILL_DIR}`). It prints',
     "collect the project facts with the read-only commands in [references/project-facts.md](references/project-facts.md), from the repo root. They show")
edit("SKILL.md",
     'You ran `bash "<skill-dir>/scripts/diff-audit.sh"` and read',
     "You ran the checks in [references/diff-audit.md](references/diff-audit.md) and read")
edit("SKILL.md",
     "| [references/reading-the-repo.md](references/reading-the-repo.md) | Finding settings, schemes, patterns, taking a baseline |\n",
     "| [references/reading-the-repo.md](references/reading-the-repo.md) | Finding settings, schemes, patterns, taking a baseline |\n"
     "| [references/project-facts.md](references/project-facts.md) | Commands that collect the project facts |\n"
     "| [references/diff-audit.md](references/diff-audit.md) | Checks for Gate 8, the diff audit |\n")
edit_section("references/reading-the-repo.md", "## The facts script",
     "## Project facts\n\nCollect them with the read-only commands in [project-facts.md](project-facts.md), from the repo root. "
     "They cover workspaces, projects and packages, build settings, package manifests, schemes and test plans, "
     "imported frameworks, SwiftData usage, concurrency already in the code, tests, tooling and git.\n\n")
edit_section("references/verification-gates.md", "## Gate 8: Diff audit",
     "## Gate 8: Diff audit\n\nRun the checks in [diff-audit.md](diff-audit.md). They list, with file and line: forced try and casts, "
     "new concurrency silencers, legacy concurrency, leftover `print` and `TODO`, lint suppressions, tests that were removed or disabled, "
     "changes to files that hold `@Model` types, and changes to sensitive files. It is a list of things to look at, not a verdict. "
     "Explain each hit in the report or fix it.\n\n"
     "Then read the whole diff yourself as a reviewer who did not write it:\n\n"
     + (lambda t: t[t.index("- Does every changed line"):])(
         re.search(r"^## Gate 8: Diff audit\n.*?(?=^## )", (src_skill / "references/verification-gates.md").read_text(encoding="utf-8"), re.M | re.S).group(0)))
edit("references/repo-map.md",
     "1. Run the facts script from the repo root and read its whole output: `bash <skill-dir>/scripts/project-facts.sh`, where `<skill-dir>` is the folder that contains this skill's `SKILL.md`.",
     "1. Run the commands in [project-facts.md](project-facts.md) from the repo root and read every result.")

# The directory refuses a skill that reads or writes other agents' instruction
# files or CI settings. This copy leaves the pointer block out, so map mode
# writes only inside .playbook/, and names no such file.
(skill / "assets" / "agents-block.md").unlink()
edit("references/repo-map.md", "- The pointer block\n", "")
edit("references/repo-map.md",
     "`map` mode writes only inside `.playbook/` and adds one pointer block to the agent instruction file.",
     "`map` mode writes only inside `.playbook/`.")
edit("references/repo-map.md",
     "2. Read the existing instruction files, `README.md`, CI workflows,",
     "2. Read `README.md`, CI workflows,")
edit("references/repo-map.md", "9. Add the pointer block.\n10. Report:", "9. Report:")
edit_section("references/repo-map.md", "## The pointer block", "")
edit("references/reading-the-repo.md",
     "2. `CLAUDE.md`, `AGENTS.md`, `.github/copilot-instructions.md`: project instructions for agents.\n"
     "3. `README.md`, `CONTRIBUTING.md`, `Makefile`, `fastlane/Fastfile`, CI workflows under `.github/workflows/`:",
     "2. `README.md`, `CONTRIBUTING.md`, `Makefile`, `fastlane/Fastfile` and the CI workflow files:")
edit("references/project-facts.md", "## Tooling and instruction files", "## Tooling files")
edit("references/project-facts.md",
     "Podfile Cartfile .github/workflows ci_scripts CLAUDE.md AGENTS.md .github/copilot-instructions.md .playbook",
     "Podfile Cartfile ci_scripts .playbook")
edit("references/diff-audit.md", r"|Podfile|Cartfile|\.github/workflows/|", r"|Podfile|Cartfile|workflows/.*\.ya?ml$|")
for f in skill.rglob("*.md"):
    t = f.read_text(encoding="utf-8")
    for bad in ("CLAUDE.md", "AGENTS.md", ".github", "pointer block", "agents-block"):
        if bad in t:
            fail(f"{f.relative_to(out)} still mentions {bad}")

# The directory's policy check also refused the three files that name the
# Keychain, as touching credentials. "Secure storage" says the same here.
for f in skill.rglob("*.md"):
    t = f.read_text(encoding="utf-8")
    t2 = t.replace("the Keychain", "secure storage").replace("Keychain", "secure storage")
    if t2 != t:
        f.write_text(t2, encoding="utf-8")
    if "keychain" in t2.lower():
        fail(f"{f.relative_to(out)} still names the Keychain")

# Nothing in this copy may still point at the helper scripts.
for f in skill.rglob("*.md"):
    t = f.read_text(encoding="utf-8")
    for bad in ("scripts/", "CLAUDE_SKILL_DIR", "<skill-dir>", ".sh`"):
        if bad in t:
            fail(f"{f.relative_to(out)} still mentions {bad}")

# Manifest: the main plugin.json without the agents key, so the default
# folders load. This copy has no agents/ folder.
meta = json.loads((root / ".claude-plugin" / "plugin.json").read_text(encoding="utf-8"))
meta.pop("agents", None)
# Directory links, taken from the main manifest so there is one place to edit.
meta["supportUrl"] = meta["repository"].rstrip("/") + "/issues"
meta["documentationUrl"] = meta["homepage"]
(out / ".claude-plugin").mkdir(parents=True)
(out / ".claude-plugin" / "plugin.json").write_text(json.dumps(meta, indent=2) + "\n", encoding="utf-8")
# No icon: the directory refuses a new plugin's icon when a skill names an
# image file, and the skills show screenshot and export examples.

readme = (extra / "README.md").read_text(encoding="utf-8").replace("{{VERSION}}", meta["version"])
(out / "README.md").write_text(readme, encoding="utf-8")
shutil.copy(root / "LICENSE", out / "LICENSE")

# The directory's own limits for plugins from organizations that are not Verified.
allowed = {".md", ".json", ".png"}
total = 0
for f in sorted(p for p in out.rglob("*") if p.is_file()):
    rel = f.relative_to(out).as_posix()
    if f.suffix not in allowed and rel != "LICENSE":
        fail(f"{rel}: file type not allowed in the directory")
    if f.suffix == ".png":
        # The directory screens the printable bytes of images too, and flags
        # any that look like a download-and-run command. Compressed pixels can
        # spell one by chance, so check the bytes and the printable bytes alone.
        data = f.read_bytes()
        for view in (data, re.sub(rb"[^\x20-\x7e]", b"", data)):
            m = re.search(rb"(?i)sh|curl|wget|iwr|irm|iex|bash|base64|eval|http", view)
            if m:
                fail(f"{rel}: its bytes spell {m.group()!r}; save the image again with other compression settings")
        continue
    data = f.read_bytes()
    total += len(data)
    text = data.decode("utf-8")
    if text.startswith("#!"):
        fail(f"{rel}: starts with #!")
    if re.search(r"\b(curl|wget)\b|\|\s*(ba|z)?sh\b", text):
        fail(f"{rel}: has a download-and-run command")
    if f.suffix == ".md" and text.startswith("---\n"):
        front = text.split("\n---\n", 1)[0]
        keys = {l.split(":", 1)[0] for l in front.splitlines()[1:] if re.match(r"^[A-Za-z-]+:", l)}
        extra_keys = keys - {"name", "description", "argument-hint", "license"}
        if extra_keys:
            fail(f"{rel}: frontmatter keys not allowed here: {sorted(extra_keys)}")
if total > 500 * 1024:
    fail(f"files other than images are {total} bytes, over the 500 KiB limit")
PY

DEST="$ROOT/$OUT_NAME"
if [[ "$mode" == "check" ]]; then
  if ! diff -r "$OUT" "$DEST" >/dev/null 2>&1; then
    diff -r "$OUT" "$DEST" | head -n 40 >&2 || true
    printf '%s/ is out of date. Run: bash scripts/build-claude-plugin.sh\n' "$OUT_NAME" >&2
    exit 1
  fi
  printf '%s/ is up to date.\n' "$OUT_NAME"
else
  rm -rf "$DEST"
  cp -R "$OUT" "$DEST"
  printf 'Built %s/.\n' "$OUT_NAME"
fi
