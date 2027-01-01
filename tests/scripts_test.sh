#!/usr/bin/env bash
# Runs the skill's helper scripts against a fixture project and a throwaway git repo.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPTS="$ROOT/skills/ios-playbook/scripts"
FIXTURE="$ROOT/tests/fixtures/sample-app"
TEST_ROOT="$(mktemp -d)"
trap 'rm -rf "$TEST_ROOT"' EXIT

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

expect() {  # expect <text> <fixed string> <what>
  grep -qF -- "$2" <<<"$1" || fail "$3: expected to find: $2"
}

refute() {  # refute <text> <fixed string> <what>
  if grep -qF -- "$2" <<<"$1"; then fail "$3: did not expect: $2"; fi
}

section_of() {  # section_of <text> <heading>: the items of one "### heading (n)" section
  awk -v h="### $2 (" 'index($0, h) == 1 { on = 1; next } on && /^#/ { on = 0 } on && /^- / { print }' <<<"$1"
}

no_source() {  # no_source <text> <file> <what>: no line of the file (8+ characters, trimmed) is printed
  local line
  while IFS= read -r line || [ -n "$line" ]; do
    line="${line#"${line%%[![:space:]]*}"}"
    line="${line%"${line##*[![:space:]]}"}"
    [ "${#line}" -ge 8 ] || continue
    refute "$1" "$line" "$3"
  done < "$2"
}

# ------------------------------------------------------------ project-facts.sh
facts="$(bash "$SCRIPTS/project-facts.sh" "$FIXTURE")"

expect "$facts" '- FieldLog.xcodeproj' "projects"
expect "$facts" '- Packages/Core/Package.swift' "packages"
expect "$facts" '| `IPHONEOS_DEPLOYMENT_TARGET` | 18.0 (2); 17.0 (1) |' "deployment targets"
expect "$facts" '| `SWIFT_VERSION` | 6.0 (2); 5.0 (1) |' "swift versions"
expect "$facts" '| `SWIFT_DEFAULT_ACTOR_ISOLATION` | MainActor (2) |' "default isolation"
expect "$facts" '| `SWIFT_STRICT_CONCURRENCY` | complete (1) |' "strict concurrency"
expect "$facts" '| `SWIFT_TREAT_WARNINGS_AS_ERRORS` | YES (1) |' "xcconfig value with trailing comment"
expect "$facts" '`SWIFT_UPCOMING_FEATURE_MEMBER_IMPORT_VISIBILITY = YES` (2)' "upcoming features"
expect "$facts" '- line 1: tools version 6.2' "package tools version"
expect "$facts" '- line 6: platforms .iOS(.v18)' "package platforms"
expect "$facts" '- line 11: default isolation MainActor.self; upcoming features ExistentialAny' "package settings"
expect "$facts" '- line 14: language modes .v6' "package language mode"
expect "$facts" '- FieldLog' "shared scheme"
expect "$facts" '- FieldLog.xctestplan' "test plan"
expect "$facts" 'SwiftData models (`@Model`): 2' "model count"
expect "$facts" '- `FieldLog/Persistence/InspectionStore.swift:4`' "model actor"
expect "$facts" 'no `VersionedSchema`' "unversioned schema note"
expect "$facts" '| `@unchecked Sendable` | 1 | 1 |' "escape hatch count"
expect "$facts" '- `FieldLog/Sync/SyncEngine.swift:2` `@preconcurrency`' "escape hatch list"
expect "$facts" '- `FieldLog/Sync/SyncEngine.swift:4` `@unchecked Sendable`' "escape hatch kind"
refute "$facts" 'import Combine' "a source line is never printed"
refute "$facts" 'final class' "a model declaration is never printed"
expect "$facts" '| `Testing` | 1 |' "Swift Testing import"
expect "$facts" '| `XCTest` | 1 |' "XCTest import"
expect "$facts" '- FieldLogTests' "test folder"
expect "$facts" '`.swiftlint.yml`: SwiftLint' "tooling"
refute "$facts" 'ShouldBeIgnored' "DerivedData must be skipped"
refute "$facts" 'project.xcworkspace' "the workspace inside the project is not a workspace"

# Conditional settings: a quoted key with a condition in a project file, and
# one or more conditions in an .xcconfig, are listed with their condition.
cond="$TEST_ROOT/conditional"
mkdir -p "$cond/Cond.xcodeproj"
cat > "$cond/Cond.xcodeproj/project.pbxproj" <<'EOF'
		buildSettings = {
				"SWIFT_VERSION[sdk=iphoneos*]" = 6.0;
				SWIFT_VERSION = 5.0;
				"SWIFT_STRICT_CONCURRENCY[sdk=macosx*][arch=arm64]" = complete;
				"SWIFT_UPCOMING_FEATURE_EXISTENTIAL_ANY[sdk=iphoneos*]" = YES;
			};
EOF
printf 'SWIFT_TREAT_WARNINGS_AS_ERRORS[config=Release] = YES // release only\nSWIFT_DEFAULT_ACTOR_ISOLATION[sdk=iphoneos*][arch=*] = MainActor\n' > "$cond/Cond.xcconfig"
cfacts="$(bash "$SCRIPTS/project-facts.sh" "$cond")"
expect "$cfacts" '| `SWIFT_VERSION` | 6.0 for `[sdk=iphoneos*]` (1); 5.0 (1) |' "a quoted conditional setting in a project file"
expect "$cfacts" '| `SWIFT_STRICT_CONCURRENCY` | complete for `[sdk=macosx*][arch=arm64]` (1) |' "a setting with two conditions"
expect "$cfacts" '| `SWIFT_TREAT_WARNINGS_AS_ERRORS` | YES for `[config=Release]` (1) |' "a conditional xcconfig setting"
expect "$cfacts" '| `SWIFT_DEFAULT_ACTOR_ISOLATION` | MainActor for `[sdk=iphoneos*][arch=*]` (1) |' "an xcconfig setting with two conditions"
expect "$cfacts" '`SWIFT_UPCOMING_FEATURE_EXISTENTIAL_ANY[sdk=iphoneos*] = YES` (1)' "a conditional upcoming feature flag"

# Quoted conditions, access levels on imports, and comment lines (#25).
acc="$TEST_ROOT/access"
mkdir -p "$acc/A.xcodeproj"
printf '\t"IPHONEOS_DEPLOYMENT_TARGET[sdk=iphoneos*]" = 18.0;\n\t"SWIFT_VERSION[config=Debug]" = 6.0;\n' > "$acc/A.xcodeproj/project.pbxproj"
cat > "$acc/A.swift" <<'EOF'
internal import SwiftUI
private import SwiftData
public import Observation
@preconcurrency package import Combine
fileprivate import CloudKit
@_spi(Private) import UIKit
// import AppKit
import SwiftUIExtras
// Do not use @unchecked Sendable here
    // TODO: remove the DispatchQueue reference
/// Replaces the old @Model and ModelContainer(for:) code.
let queue = DispatchQueue(label: "a") // not @unchecked Sendable
let url = "https://example.com"; let lock = NSRecursiveLock()
EOF
printf '// DispatchQueue and NSLock are gone\n' > "$acc/B.swift"
afacts="$(bash "$SCRIPTS/project-facts.sh" "$acc")"
expect "$afacts" '| `IPHONEOS_DEPLOYMENT_TARGET` | 18.0 for `[sdk=iphoneos*]` (1) |' "a quoted deployment target with a condition"
expect "$afacts" '| `SWIFT_VERSION` | 6.0 for `[config=Debug]` (1) |' "a quoted Swift version with a condition"
for fw in SwiftUI SwiftData Observation Combine CloudKit UIKit; do
  expect "$afacts" "| \`$fw\` | 1 |" "$fw is counted with an access level or attribute"
done
refute "$afacts" '| `AppKit` |' "an import in a comment is not counted"
expect "$afacts" '| `DispatchQueue`, `OperationQueue` | 1 | 1 |' "a queue in a comment is not counted"
expect "$afacts" '| Semaphores and locks | 1 | 1 |' "a // inside a string does not make the line a comment"
expect "$afacts" '| `@unchecked Sendable` | 1 | 1 |' "only whole comment lines are left out"
expect "$afacts" '- `A.swift:12` `@unchecked Sendable`' "the code line is the one listed"
expect "$afacts" 'SwiftData models (`@Model`): 0' "a model in a comment is not counted"

# No source text: every line below carries a NOSRC marker, and none may be printed.
# Values are printed only in the shape their setting takes, so a URL, flags, a
# spaced name or an odd condition shows as "not shown".
pmark="$TEST_ROOT/facts-markers"
mkdir -p "$pmark/App" "$pmark/Pkg"
cat > "$pmark/Pkg/Package.swift" <<'EOF'
// swift-tools-version: 6.0 NOSRCP01 token=abc
let package = Package(name: "P", platforms: [.iOS(.v17), .macOS("14.0")], // NOSRCP02 https://user:NOSRCP03@example.com
    swiftLanguageModes: [.v6], // NOSRCP04 password = "correct horse battery"
    targets: [.target(name: "T", swiftSettings: [.unsafeFlags(["-DNOSRCP05"]), .enableUpcomingFeature("NOSRCP06 spaced")])]
)
EOF
cat > "$pmark/App/Store.swift" <<'EOF'
@preconcurrency import Foo // NOSRCP07 password = "open sesame now"
nonisolated(unsafe) var key = "NOSRCP08 spaced secret value"
final class Box: @unchecked Sendable {} // NOSRCP09
@Model final class Thing { var apiKey = "NOSRCP10" }
@ModelActor actor Worker {} // NOSRCP11
let container = try ModelContainer(for: Thing.self) // NOSRCP12 token
enum V1: VersionedSchema {} // NOSRCP13
let ck = ModelConfiguration(cloudKitDatabase: .private("NOSRCP14 container"))
EOF
cat > "$pmark/App/Config.xcconfig" <<'EOF'
SWIFT_VERSION = 6.0 // NOSRCP15
SWIFT_STRICT_CONCURRENCY = https://NOSRCP16@example.com
SWIFT_VERSION[sdk=NOSRC P17] = 5.0
SWIFT_UPCOMING_FEATURE_EXISTENTIAL_ANY[sdk=NOSRC P18] = YES
EOF
pfacts="$(bash "$SCRIPTS/project-facts.sh" "$pmark")"
refute "$pfacts" 'NOSRC' "project facts print no source text"
for f in Pkg/Package.swift App/Store.swift App/Config.xcconfig; do
  no_source "$pfacts" "$pmark/$f" "no line of $f is printed"
done
expect "$pfacts" '- line 1: tools version 6.0' "a tools version with a comment after it"
expect "$pfacts" '- line 2: platforms .iOS(.v17), .macOS("14.0")' "platforms on a line with a URL"
expect "$pfacts" '- line 3: language modes .v6' "a language mode on a line with a comment"
expect "$pfacts" '- line 4: upcoming features (value not shown); unsafe flags (value not shown)' "flags and a spaced feature name are not shown"
expect "$pfacts" '| `SWIFT_STRICT_CONCURRENCY` | (value not shown) (1) |' "a value of an odd shape is not shown"
expect "$pfacts" '5.0 for `[condition not shown]` (1)' "a condition of an odd shape is not shown"
expect "$pfacts" '- `App/Store.swift:1` `@preconcurrency`' "an escape hatch is listed by kind"
expect "$pfacts" '- `App/Store.swift:5`' "a model actor is listed by file and line"

# Every listed setting shows only a value it takes. A plain word in any of
# them, with or without a condition, shows as "not shown".
smark="$TEST_ROOT/settings-markers"
mkdir -p "$smark"
skeys="IPHONEOS_DEPLOYMENT_TARGET MACOSX_DEPLOYMENT_TARGET XROS_DEPLOYMENT_TARGET WATCHOS_DEPLOYMENT_TARGET TVOS_DEPLOYMENT_TARGET SWIFT_VERSION SWIFT_STRICT_CONCURRENCY SWIFT_DEFAULT_ACTOR_ISOLATION SWIFT_APPROACHABLE_CONCURRENCY SWIFT_TREAT_WARNINGS_AS_ERRORS TARGETED_DEVICE_FAMILY"
n=0
: > "$smark/Markers.xcconfig"
for k in $skeys; do
  n=$((n + 1))
  printf '%s = NOSRCS%02da\n%s[sdk=iphoneos*] = NOSRCS%02db\n' "$k" "$n" "$k" "$n" >> "$smark/Markers.xcconfig"
done
printf 'SWIFT_UPCOMING_FEATURE_EXISTENTIAL_ANY = NOSRCSUa\nSWIFT_UPCOMING_FEATURE_MEMBER_IMPORT_VISIBILITY[config=Release] = NOSRCSUb\n' >> "$smark/Markers.xcconfig"
sfacts="$(bash "$SCRIPTS/project-facts.sh" "$smark")"
refute "$sfacts" 'NOSRCS' "no setting prints a plain word"
for k in $skeys; do
  expect "$sfacts" "| \`$k\` | " "$k is listed"
  row="$(printf '%s\n' "$sfacts" | grep -F "| \`$k\` | ")"
  expect "$row" '(value not shown) (1)' "$k hides a plain word"
  expect "$row" '(value not shown) for `[sdk=iphoneos*]` (1)' "$k hides a plain word with a condition"
done
expect "$sfacts" '`SWIFT_UPCOMING_FEATURE_EXISTENTIAL_ANY = (value not shown)` (1)' "an upcoming flag hides a plain word"
expect "$sfacts" '`SWIFT_UPCOMING_FEATURE_MEMBER_IMPORT_VISIBILITY[config=Release] = (value not shown)` (1)' "an upcoming flag hides a plain word with a condition"

# The values each setting takes are still shown.
sgood="$TEST_ROOT/settings-good"
mkdir -p "$sgood"
cat > "$sgood/Good.xcconfig" <<'EOF'
IPHONEOS_DEPLOYMENT_TARGET = 18.0
IPHONEOS_DEPLOYMENT_TARGET[sdk=iphoneos*] = 18.4
SWIFT_VERSION = 6
SWIFT_STRICT_CONCURRENCY = complete
SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor
SWIFT_APPROACHABLE_CONCURRENCY = YES
SWIFT_TREAT_WARNINGS_AS_ERRORS[config=Release] = NO
TARGETED_DEVICE_FAMILY = 1,2
SWIFT_UPCOMING_FEATURE_EXISTENTIAL_ANY = YES
EOF
gfacts="$(bash "$SCRIPTS/project-facts.sh" "$sgood")"
expect "$gfacts" '18.4 for `[sdk=iphoneos*]` (1)' "a version with a condition"
expect "$gfacts" '| `SWIFT_VERSION` | 6 (1) |' "a one-number Swift version"
expect "$gfacts" '| `SWIFT_STRICT_CONCURRENCY` | complete (1) |' "a strict concurrency level"
expect "$gfacts" '| `SWIFT_DEFAULT_ACTOR_ISOLATION` | MainActor (1) |' "a default isolation"
expect "$gfacts" '| `SWIFT_APPROACHABLE_CONCURRENCY` | YES (1) |' "a YES setting"
expect "$gfacts" '| `SWIFT_TREAT_WARNINGS_AS_ERRORS` | NO for `[config=Release]` (1) |' "a NO setting with a condition"
expect "$gfacts" '| `TARGETED_DEVICE_FAMILY` | 1,2 (1) |' "a device family list"
expect "$gfacts" '`SWIFT_UPCOMING_FEATURE_EXISTENTIAL_ANY = YES` (1)' "an upcoming flag set to YES"

# An empty folder must not crash the script.
mkdir -p "$TEST_ROOT/empty"
empty="$(bash "$SCRIPTS/project-facts.sh" "$TEST_ROOT/empty")"
expect "$empty" '0 Swift files' "empty folder"

if bash "$SCRIPTS/project-facts.sh" "$TEST_ROOT/does-not-exist" >/dev/null 2>&1; then
  fail "a missing path should be an error"
fi

# --------------------------------------------------------------- diff-audit.sh
repo="$TEST_ROOT/repo"
mkdir -p "$repo/App" "$repo/AppTests" "$repo/App.xcodeproj"
git -C "$repo" init --quiet
git -C "$repo" config user.email "test@example.com"
git -C "$repo" config user.name "Test"
git -C "$repo" config commit.gpgsign false

cat > "$repo/App/Trip.swift" <<'EOF'
import SwiftData

@Model final class Trip {
    var number: String
    init(number: String) { self.number = number }
}
EOF
cat > "$repo/App/Sync.swift" <<'EOF'
import Foundation

final class Sync {
    func run() async {}
}
EOF
cat > "$repo/AppTests/SyncTests.swift" <<'EOF'
import Testing

@Suite struct SyncTests {
    @Test func runsOnce() async {
        #expect(true)
    }

    @Test func retriesAfterTimeout() async {
        #expect(true)
    }
}
EOF
printf '// project\n' > "$repo/App.xcodeproj/project.pbxproj"
git -C "$repo" add -A
git -C "$repo" commit --quiet -m "baseline"

clean="$(cd "$repo" && bash "$SCRIPTS/diff-audit.sh")"
expect "$clean" 'No changes to audit.' "clean tree"

cat > "$repo/App/Sync.swift" <<'EOF'
import Foundation

final class Sync: @unchecked Sendable {
    nonisolated(unsafe) static var shared = Sync()
    private let queue = DispatchQueue(label: "sync")

    func run() async {
        let url = URL(string: "https://example.com")!
        let token: String = "tok-in-unwrap-line"; _ = url.host!
        let data = try! Data(contentsOf: url)
        print(data.count)
        Task {
            try await Task.sleep(for: .seconds(1))
        }
        // TODO: handle errors
        // TODO: remove password = "hunter2-plaintext"
        // swiftlint:disable:next force_cast
        let apiKey = "abc123"
        let nonEmpty = data.count != 0
        if nonEmpty { fatalError("unexpected") }
        _ = apiKey
    }
}
EOF
cat > "$repo/App/Trip.swift" <<'EOF'
import SwiftData

@Model final class Trip {
    @Attribute(.unique) var number: String
    init(number: String) { self.number = number }
}
EOF
cat > "$repo/AppTests/SyncTests.swift" <<'EOF'
import Testing

@Suite struct SyncTests {
    @Test(.disabled("flaky")) func runsOnce() async {
        let fixture = try! JSONSerialization.data(withJSONObject: [:])
        #expect(!fixture.isEmpty)
    }
}
EOF
printf '// project changed\n' > "$repo/App.xcodeproj/project.pbxproj"
cat > "$repo/App/New.swift" <<'EOF'
import Foundation

struct New {
    let value = Optional(1)!
}
EOF

audit="$(cd "$repo" && bash "$SCRIPTS/diff-audit.sh")"

expect "$audit" '## Blockers' "blockers section"
expect "$audit" '### Concurrency silencers (2)' "silencers"
expect "$(section_of "$audit" "Concurrency silencers")" '- `App/Sync.swift:3`' "silencer line number"
expect "$audit" '### Forced try or cast (1)' "forced try"
expect "$audit" '### Forced try or cast in tests or previews (1)' "forced try in a test file is not a blocker"
expect "$audit" '`AppTests/SyncTests.swift:5`' "forced try in a test file is listed"
expect "$audit" '### Lint suppressions (1)' "lint suppression in a comment"
expect "$audit" '### Tests disabled or skipped (1)' "disabled test"
expect "$audit" '### Test functions removed (1)' "removed test"
expect "$audit" '- `AppTests/SyncTests.swift`, line 8 before this change' "removed test line"
refute "$audit" 'retriesAfterTimeout' "a removed test name is never printed"
refute "$audit" '`AppTests/SyncTests.swift`, line 4 before this change' "an edited test is not a removed test"
expect "$audit" '### Possible force unwraps' "force unwraps"
expect "$audit" '`App/New.swift:4`' "untracked file is audited"
expect "$audit" '### Legacy concurrency (1)' "legacy concurrency"
expect "$audit" '### Unstructured tasks (1)' "unstructured task"
expect "$audit" '### Debug output (1)' "print"
expect "$audit" '### TODO, FIXME, HACK (2)' "todo"
expect "$audit" '### fatalError and preconditionFailure (1)' "fatalError"
expect "$audit" '### Sleeps (1)' "sleep"
expect "$audit" '### Possible secrets in source (3)' "secret"
expect "$(section_of "$audit" "Possible secrets in source")" '- `App/Sync.swift:18`' "a secret is listed by file and line"
refute "$audit" 'abc123' "a secret value is never printed"
refute "$audit" 'hunter2-plaintext' "a secret in a TODO comment is never printed"
refute "$audit" 'tok-in-unwrap-line' "a secret on a force unwrap line is never printed"
expect "$audit" '### Files with @Model types changed or removed (1)' "model file"
expect "$audit" '`App/Trip.swift`' "model file name"
expect "$audit" '### Sensitive files changed (1)' "sensitive file"
expect "$audit" '`App.xcodeproj/project.pbxproj`' "project file"
refute "$(section_of "$audit" "Possible force unwraps")" '`App/Sync.swift:19`' "inequality is not a force unwrap"
for f in App/Sync.swift App/Trip.swift AppTests/SyncTests.swift App/New.swift; do
  no_source "$audit" "$repo/$f" "no text from $f is printed"
done
refute "$audit" 'Optional(1)' "no text from an untracked file is printed"

# Secrets: every common declaration form is listed, by file and line only. Each line
# also carries TODO, so every rule that matches it is checked too. Values are SV01..SV50.
srepo="$TEST_ROOT/secrets"
mkdir -p "$srepo/App"
git -C "$srepo" init --quiet
git -C "$srepo" config user.email "test@example.com"
git -C "$srepo" config user.name "Test"
git -C "$srepo" config commit.gpgsign false
printf 'import Foundation\n' > "$srepo/App/Keys.swift"
git -C "$srepo" add -A
git -C "$srepo" commit --quiet -m "baseline"
cat > "$srepo/App/Keys.swift" <<'EOF'
import Foundation

enum Keys {
    static let API_KEY = "SV01-upper" // TODO
    static let token: String? = "SV02-optional" // TODO
    static var password: String! = "SV03-iuo" // TODO
    static let apiKey = #"SV04-raw"# // TODO
    private static let clientSecret = "SV05-private" // TODO
	static let ACCESS_TOKEN = "SV06-tab-indented" // TODO
    static let headers = ["Authorization": "Bearer SV07abcdefghijkl"] // TODO
    static let config = ["api_key": "SV08-dictionary"] // TODO
    static let env = "API_KEY=SV09-env-style" // TODO
    static let signingKey = // TODO
        "SV10-next-line" // TODO
    static let privateKeyPEM = """ // TODO
        -----BEGIN PRIVATE KEY----- TODO
        SV11-multiline-body TODO
        """
    static let header = "ghp_SV12abcdefghijklmn" // TODO
    static let aws = "AKIASV13ABCDEFGH" // TODO
    static let blob = "SV14aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" // TODO
    static let jwt = "eyJSV15abc.def456ghi.jkl" // TODO
    static let plist = "<key>Password</key><string>SV16-plist</string>" // TODO
    static let settings: [String: String] = [
        "passphrase":
            "SV17-dictionary-next-line", // TODO
    ]
    // TODO: PASSWORD = "SV18-in-comment"
    static func check(_ token: String) -> Bool { token == "SV19-compare" } // TODO
    static func log() { print("Bearer SV20abcdefghijkl") }
    static let sk = "sk-SV21abcdefghijkl" // TODO
    static var Secret_Value: String = "SV22-mixed-case" // TODO
    static let credentials = (user: "me", passcode: "SV23-tuple") // TODO
    static let multi = """
        SV24-plain-text TODO
        """
    static let stripe = "sk_live_SV26abc" // TODO
    static let hook = "https://hooks.slack.com/services/SV27" // TODO
    static let authKey = "SV28-auth-key" // TODO
    static let cert = """
        BASE
        """
    static let refreshToken = // TODO
        // TODO: rotate before release

        "SV29-after-comment" // TODO
    static let mirror = URL(string: "https://alice:SV30-userinfo@example.com")! // TODO
    static let gitlab = "glpat-SV31abcdefgh" // TODO
    static let npm = "npm_SV32abcdefgh" // TODO
    static let sendgrid = "SG.SV33abcdefgh.ijklmnop" // TODO
    static let basic = ["X-Auth": "Basic U1YzNGFiY2RlZg=="] // TODO
    static let storage = "DefaultEndpointsProtocol=https;AccountKey=SV35-azure" // TODO
    static let dbURL = "postgres://app:SV36-db@db.example.com/app" // TODO
    static let appKey = "SV37-app-key" // TODO
    // TODO: SV38 is not a secret, the word token in a comment hides it
    static let note = "release notes" // TODO
    static let joined = "SV40a" + // password, TODO
        "SV40b" // TODO
    static let fallbackToken = ProcessInfo.processInfo.environment["T"] ?? // TODO
        "SV41-fallback" // TODO
    static let password =
        "SV42a-" + // TODO
        // the rest follows
        "SV42b" // TODO: rotate
    static let apiToken = "SV43a"
        + "SV43b" // TODO
        ?? "SV43c" // TODO
    static let sessionKey = String(
        "SV44" // TODO
    )
    static let label = "shown after chain" // TODO
    static var apiKey: String {
        "SV45-computed" // TODO
    }
    static let clientSecret: String = {
        return "SV46-closure" // TODO
    }()
    func refreshToken() {
        let note = "shown in func" // TODO
    }
    static let password = switch mode {
    case .production: "SV47a-switch" // TODO rotate
    default: "SV47b" // TODO
    }
    static let apiKey2 = #"""
        SV48a """ // TODO
        print("SV48b") // TODO
        """#
    static let label2 = "shown after raw" // TODO
    static let refreshToken2 = """
        SV49a \""" // TODO
        SV49b // TODO
        """
    static let clientSecret2: String = {
        let s = """
            SV50a // TODO
            """
        return s + "SV50b" // TODO
    }()
    static let label3 = "shown after body" // TODO
    // TODO: tidy the layout
}
EOF
printf 'API_KEY = SV25-xcconfig\n' > "$srepo/App/Secrets.xcconfig"
saudit="$(cd "$srepo" && PLAYBOOK_AUDIT_MAX=100 bash "$SCRIPTS/diff-audit.sh")"
ssec="$(section_of "$saudit" "Possible secrets in source")"
no_source "$saudit" "$srepo/App/Keys.swift" "no text from Keys.swift is printed"
for n in 01 02 03 04 05 06 07 08 09 10 11 12 13 14 15 16 17 18 19 20 21 22 23 25 26 27 28 29 30 31 32 33 34 35 36 37 40 41 42 43 44 45 46 47 48 49 50; do
  refute "$saudit" "SV$n" "secret value SV$n is never printed"
done
refute "$saudit" 'BEGIN PRIVATE KEY' "a PEM header is never printed"
refute "$ssec" '`App/Keys.swift:35`' "a plain multi-line literal is not a secret"
expect "$(section_of "$saudit" "TODO, FIXME, HACK")" '- `App/Keys.swift:101`' "a line with no secret is listed by its rule"
refute "$ssec" '`App/Keys.swift:101`' "a line with no secret is not a secret"
expect "$saudit" '### Possible secrets in source (61)' "every secret form is listed"
expect "$ssec" '- `App/Keys.swift:14`' "a value on the next line is listed"
expect "$ssec" '- `App/Keys.swift:15`' "a multi-line secret declaration is listed"
expect "$ssec" '- `App/Keys.swift:17`' "a multi-line literal body is listed"
expect "$ssec" '- `App/Keys.swift:23`' "a plist value in a string is listed"
expect "$ssec" '- `App/Keys.swift:46`' "a value after a comment and a blank line is listed"
expect "$ssec" '- `App/Keys.swift:47`' "a URL with a user and password is listed"
expect "$ssec" '- `App/Keys.swift:52`' "a connection string key is listed"
expect "$ssec" '- `App/Keys.swift:58`' "a secret joined with + on the next line is listed"
expect "$ssec" '- `App/Keys.swift:60`' "a ?? fallback secret on the next line is listed"
expect "$ssec" '- `App/Keys.swift:64`' "every fragment of a continued secret is listed, past a comment"
expect "$ssec" '- `App/Keys.swift:66`' "a fragment that starts with + is listed"
expect "$ssec" '- `App/Keys.swift:67`' "a fragment that starts with ?? is listed"
expect "$ssec" '- `App/Keys.swift:69`' "a secret inside an open call is listed"
refute "$ssec" '`App/Keys.swift:71`' "a line after a finished secret expression is not a secret"
expect "$ssec" '- `App/Keys.swift:73`' "a secret computed property body is listed"
expect "$ssec" '- `App/Keys.swift:76`' "a secret closure body is listed"
refute "$ssec" '`App/Keys.swift:79`' "a function named after a secret body is not a secret"
expect "$ssec" '- `App/Keys.swift:82`' "a secret switch expression body is listed"
expect "$ssec" '- `App/Keys.swift:86`' "a quote run inside a raw literal does not end it"
expect "$ssec" '- `App/Keys.swift:87`' "a raw literal is followed to its own delimiter"
refute "$ssec" '`App/Keys.swift:89`' "a line after a raw literal is not a secret"
expect "$ssec" '- `App/Keys.swift:92`' "an escaped quote run does not end a literal"
expect "$ssec" '- `App/Keys.swift:96`' "a literal inside a secret closure is listed"
expect "$ssec" '- `App/Keys.swift:98`' "a secret closure is followed past a literal inside it"
refute "$ssec" '`App/Keys.swift:100`' "a line after a secret closure is not a secret"
expect "$(section_of "$saudit" "TODO, FIXME, HACK")" '- `App/Keys.swift:56`' "a plain string after the new forms is listed by its rule"
refute "$ssec" '`App/Keys.swift:56`' "a plain string after the new forms is not a secret"
expect "$saudit" '### TODO, FIXME, HACK (66)' "every TODO line is still counted"
expect "$saudit" '`App/Secrets.xcconfig`' "an xcconfig is listed by name only"
# A line added inside a multi-line literal whose opening line did not change.
git -C "$srepo" add -A
git -C "$srepo" commit --quiet -m "secrets"
sed 's/^        BASE$/        U1YyOUFCQ0RFRkdISUpLTE1OT1BRUlNUVVZXWFla0123456789 TODO/' "$srepo/App/Keys.swift" > "$srepo/App/Keys.tmp"
mv "$srepo/App/Keys.tmp" "$srepo/App/Keys.swift"
caudit="$(cd "$srepo" && bash "$SCRIPTS/diff-audit.sh")"
expect "$caudit" '### TODO, FIXME, HACK (1)' "the changed literal line is audited"
refute "$caudit" 'U1YyOUFCQ0RF' "a key-shaped line in an unchanged literal is never printed"
# A short secret added inside a secret literal, with an unchanged line between
# it and the literal's opening line.
git -C "$srepo" add -A
git -C "$srepo" commit --quiet -m "literal"
printf 'enum Gap {\n    static let token = """\n        kept\n        old\n        """\n}\n' > "$srepo/App/Gap.swift"
git -C "$srepo" add -A
git -C "$srepo" commit --quiet -m "gap baseline"
sed 's/^        old$/        SV39-gap TODO/' "$srepo/App/Gap.swift" > "$srepo/App/Gap.tmp"
mv "$srepo/App/Gap.tmp" "$srepo/App/Gap.swift"
gaudit="$(cd "$srepo" && bash "$SCRIPTS/diff-audit.sh")"
expect "$(section_of "$gaudit" "Possible secrets in source")" '- `App/Gap.swift:4`' "a line added inside a secret literal is listed by file and line"
refute "$gaudit" 'SV39' "a secret added past an unchanged line of its literal is never printed"

# Secret forms the tracking used to miss: a value after a comment or on the
# next line after "=", a function named after a secret that returns a value, and
# closure bodies that open after "in", on their own line or after a call.
mrepo="$TEST_ROOT/more-secrets"
mkdir -p "$mrepo/App"
git -C "$mrepo" init --quiet
git -C "$mrepo" config user.email "test@example.com"
git -C "$mrepo" config user.name "Test"
git -C "$mrepo" config commit.gpgsign false
printf 'import Foundation\n' > "$mrepo/App/More.swift"
git -C "$mrepo" add -A
git -C "$mrepo" commit --quiet -m "baseline"
cat > "$mrepo/App/More.swift" <<'EOF'
import Foundation

enum More {
    static let apiKey: String // set per build
        = "SV51-eq-next-line" // TODO
    static let token: String
        // rotate monthly
        = "SV52-eq-after-comment" // TODO
    static let password = /* prod */
        "SV53-after-block-comment" // TODO
    static let secretKey =// no space
        "SV54-no-space-comment" // TODO
    static let clientSecret =
        /* rotated
           monthly */
        "SV55-after-long-comment" // TODO
    static func apiKey() -> String {
        return "SV56-func-body" // TODO
    }
    static let accessToken: String = { () -> String in
        return "SV57-closure-in" // TODO
    }()
    static var authToken: String
    {
        "SV58-brace-next-line" // TODO
    }
    static let sessionToken =
        {
            "SV59-closure-next-line" // TODO
        }()
    static let apiSecret = makeKey { seed in
        "SV60-trailing-closure" + seed // TODO
    }
    static let label4 = "shown after closures" // TODO
    static let headers = ["X-Custom": "SV61unknownkey"] // TODO
    static func save() { print("Saved the draft") }
}
EOF
maudit="$(cd "$mrepo" && bash "$SCRIPTS/diff-audit.sh")"
msec="$(section_of "$maudit" "Possible secrets in source")"
no_source "$maudit" "$mrepo/App/More.swift" "no text from More.swift is printed"
for n in 51 52 53 54 55 56 57 58 59 60 61; do
  refute "$maudit" "SV$n" "secret value SV$n is never printed"
done
for n in 5 8 10 12 16 18 21 25 29 32; do
  expect "$msec" "- \`App/More.swift:$n\`" "line $n of a missed secret form is listed by file and line"
done
expect "$maudit" '### Possible secrets in source (10)' "every missed secret form is listed"
refute "$msec" '`App/More.swift:34`' "a line after the closures is not a secret"
expect "$(section_of "$maudit" "TODO, FIXME, HACK")" '- `App/More.swift:35`' "an unknown key is listed by its rule"
expect "$(section_of "$maudit" "Debug output")" '- `App/More.swift:36`' "debug output is listed by file and line"

# No source text: every rule is hit by a line that carries a NOSRC marker, with
# passphrases that have spaces, multi-line and raw strings, interpolation,
# comments and concatenation. No marker, and no line, may be printed.
nrepo="$TEST_ROOT/no-source"
mkdir -p "$nrepo/App" "$nrepo/AppTests"
git -C "$nrepo" init --quiet
git -C "$nrepo" config user.email "test@example.com"
git -C "$nrepo" config user.name "Test"
git -C "$nrepo" config commit.gpgsign false
cat > "$nrepo/App/Leak.swift" <<'EOF'
import Foundation // NOSRC00
enum Leak { // NOSRC01
    static let kept = """ // NOSRC02 password
        unchanged NOSRC03
        old NOSRC04
        """ // NOSRC05
}
EOF
cat > "$nrepo/AppTests/LeakTests.swift" <<'EOF'
import Testing // NOSRC10
@Suite struct LeakTests { // NOSRC11
    @Test func removedNOSRC12() async { // NOSRC13
        #expect(true) // NOSRC14
    }
}
EOF
printf '// tools NOSRC90\n' > "$nrepo/Package.swift"
git -C "$nrepo" add -A
git -C "$nrepo" commit --quiet -m "baseline"
cat > "$nrepo/App/Leak.swift" <<'EOF'
import Foundation // NOSRC00
enum Leak { // NOSRC01
    static let kept = """ // NOSRC02 password
        unchanged NOSRC03
        correct horse battery NOSRC04 staple
        """ // NOSRC05
}
final class Box: @unchecked Sendable { // NOSRC20
    nonisolated(unsafe) static var shared = Box() // NOSRC21
    let passphrase = "correct horse NOSRC22 battery staple"
    let phrase = "open sesame NOSRC23 " + // TODO NOSRC24
        "and more words NOSRC25"
    let interp = "user \(name) NOSRC26 pass word"; let u = name! // NOSRC27
    let raw = #"raw "quoted" NOSRC28 words"#; let d = try! Data(raw.utf8)
    let multi = """ // NOSRC44
        multi line NOSRC29 secret words FIXME
        """ // NOSRC30
    // swiftlint:disable:next force_cast NOSRC31
    let v = x as! String // NOSRC32
    let q = DispatchQueue(label: "NOSRC33 queue")
    func go() { Task { print("NOSRC34 in task") } }
    func dbg() { debugPrint("NOSRC35 debug"); fatalError("NOSRC36 unreachable") }
    func nap() async throws { try await Task.sleep(for: .seconds(1)) } // NOSRC37
    /* password = "NOSRC38 block comment" */
    let apiKey = "sk-NOSRC39abcdefghijklmnop" // HACK
    let token: String = { () -> String in // NOSRC40
        return "NOSRC41 spaced token value" // NOSRC42
    }()
}
@Model final class Thing { var n = 0 } // NOSRC43
EOF
cat > "$nrepo/AppTests/LeakTests.swift" <<'EOF'
import Testing // NOSRC10
@Suite struct LeakTests { // NOSRC11
    @Test(.disabled("NOSRC15 flaky")) func kept() { let x = try! JSON("NOSRC16") }
    func skip() throws { throw XCTSkip("NOSRC17 skipped") }
}
EOF
printf '// tools NOSRC91\n' > "$nrepo/Package.swift"
naudit="$(cd "$nrepo" && PLAYBOOK_AUDIT_MAX=100 bash "$SCRIPTS/diff-audit.sh")"
for heading in "Concurrency silencers" "Forced try or cast" "Lint suppressions" "Tests disabled or skipped" \
               "Test functions removed" "Forced try or cast in tests or previews" "Possible force unwraps" \
               "Legacy concurrency" "Unstructured tasks" "Debug output" "TODO, FIXME, HACK" \
               "fatalError and preconditionFailure" "Sleeps" "Possible secrets in source" \
               "Files with @Model types changed or removed" "Sensitive files changed"; do
  expect "$naudit" "### $heading (" "the no-source fixture hits $heading"
done
refute "$naudit" 'NOSRC' "the audit prints no source text"
for f in App/Leak.swift AppTests/LeakTests.swift Package.swift; do
  no_source "$naudit" "$nrepo/$f" "no line of $f is printed"
done
expect "$naudit" '- `AppTests/LeakTests.swift`, line 3 before this change' "a removed test is listed by its old line"
nsec="$(section_of "$naudit" "Possible secrets in source")"
for n in 5 10 24 25 27; do
  expect "$nsec" "- \`App/Leak.swift:$n\`" "line $n of a spaced, commented, closure or multi-line secret is listed"
done
# Committed and compared with a base branch, the output is the same.
nbase="$(git -C "$nrepo" branch --show-current)"
git -C "$nrepo" checkout --quiet -b feature
git -C "$nrepo" add -A
git -C "$nrepo" commit --quiet -m "changes"
nbased="$(cd "$nrepo" && PLAYBOOK_AUDIT_MAX=100 bash "$SCRIPTS/diff-audit.sh" "$nbase")"
refute "$nbased" 'NOSRC' "the audit against a base branch prints no source text"
[ "$(sed 1,3d <<<"$nbased")" = "$(sed 1,3d <<<"$naudit")" ] || fail "the audit against a base branch should list the same hits"

# Strict mode turns blockers into a failing exit code.
if (cd "$repo" && PLAYBOOK_AUDIT_STRICT=1 bash "$SCRIPTS/diff-audit.sh" >/dev/null); then
  fail "strict mode should exit 1 when blockers exist"
fi

# Against a base branch: commit the changes on a branch and compare with the default branch.
default_branch="$(git -C "$repo" branch --show-current)"
git -C "$repo" checkout --quiet -b feature
git -C "$repo" add -A
git -C "$repo" commit --quiet -m "changes"
based="$(cd "$repo" && bash "$SCRIPTS/diff-audit.sh" "$default_branch")"
expect "$based" '### Concurrency silencers (2)' "audit against a base branch"

outside="$TEST_ROOT/not-a-repo"
mkdir -p "$outside"
if (cd "$outside" && GIT_CEILING_DIRECTORIES="$TEST_ROOT" bash "$SCRIPTS/diff-audit.sh" >/dev/null 2>&1); then
  fail "outside a git repository should be an error"
fi

# ------------------------------------------------- audit inputs and git config
newrepo() {  # newrepo <dir>: an empty repo with a test identity
  mkdir -p "$1/App"
  git -C "$1" init --quiet
  git -C "$1" config user.email "test@example.com"
  git -C "$1" config user.name "Test"
  git -C "$1" config commit.gpgsign false
}

# A textconv filter from config is not run, and does not change what is audited.
trepo="$TEST_ROOT/textconv"
newrepo "$trepo"
printf 'import Foundation\n' > "$trepo/App/A.swift"
printf '*.swift diff=hide\n' > "$trepo/.gitattributes"
git -C "$trepo" add -A
git -C "$trepo" commit --quiet -m base
cat > "$TEST_ROOT/textconv.sh" <<EOF
touch "$TEST_ROOT/textconv-ran"
echo 'let safe = 1'
EOF
git -C "$trepo" config diff.hide.textconv "sh $TEST_ROOT/textconv.sh"
printf 'let v = try! load()\n' >> "$trepo/App/A.swift"
taudit="$(cd "$trepo" && bash "$SCRIPTS/diff-audit.sh")"
expect "$(section_of "$taudit" "Forced try or cast")" '- `App/A.swift:2`' "a textconv filter does not hide a change"
[ ! -e "$TEST_ROOT/textconv-ran" ] || fail "the audit must not run a textconv filter from config"

# Settings that change a diff's paths and line numbers are fixed by the audit.
crepo="$TEST_ROOT/diff-config"
newrepo "$crepo"
printf 'let n%d = %d\n' 1 1 2 2 3 3 4 4 5 5 6 6 7 7 8 8 > "$crepo/App/C.swift"
printf 'let apiKey = """\n\nold\n"""\n' > "$crepo/App/K.swift"
git -C "$crepo" add -A
git -C "$crepo" commit --quiet -m base
git -C "$crepo" config diff.mnemonicPrefix true
git -C "$crepo" config diff.interHunkContext 10
git -C "$crepo" config diff.suppressBlankEmpty true
sed -i.bak -e 's/^let n2 = 2$/let n2 = try! two()/' -e 's/^let n6 = 6$/let n6 = try! six()/' "$crepo/App/C.swift"
sed -i.bak 's/^old$/rotated value here/' "$crepo/App/K.swift"
rm -f "$crepo/App/"*.bak
caudit2="$(cd "$crepo" && bash "$SCRIPTS/diff-audit.sh")"
cforced="$(section_of "$caudit2" "Forced try or cast")"
expect "$cforced" '- `App/C.swift:2`' "a mnemonic prefix does not change the path"
expect "$cforced" '- `App/C.swift:6`' "context between hunks does not shift line numbers"
refute "$caudit2" 'w/App' "a mnemonic prefix is not part of the path"
expect "$(section_of "$caudit2" "Possible secrets in source")" '- `App/K.swift:3`' "a blank context line does not break a multi-line secret"

# Names that git quotes, and names that cannot be carried in a line.
qrepo="$TEST_ROOT/quoted"
newrepo "$qrepo"
printf 'import Foundation\n' > "$qrepo/App/Say \"hi\".swift"
git -C "$qrepo" add -A
git -C "$qrepo" commit --quiet -m base
printf 'let v = try! load()\n' >> "$qrepo/App/Say \"hi\".swift"
printf 'let w = try! load()\n' > "$qrepo/App/New \"one\".swift"
printf 'let x = try! load()\n' > "$qrepo/App/Tab$(printf '\t')Name.swift"
qaudit="$(cd "$qrepo" && bash "$SCRIPTS/diff-audit.sh")"
qforced="$(section_of "$qaudit" "Forced try or cast")"
expect "$qforced" '- `App/Say "hi".swift:2`' "a tracked file with a quote in its name"
expect "$qforced" '- `App/New "one".swift:1`' "an untracked file with a quote in its name"
expect "$qaudit" 'Not audited: 1 changed file(s) have a newline or a tab in the name' "a name with a tab is named as skipped"
expect "$qaudit" '- Files changed: 3 (2 Swift)' "a skipped file still counts as changed"

# try and as are keywords: a name that ends in them is a force unwrap.
krepo="$TEST_ROOT/keywords"
newrepo "$krepo"
git -C "$krepo" commit --quiet --allow-empty -m base
cat > "$krepo/App/U.swift" <<'EOF'
let a = retry!
let b = alias!
let c = try! load()
let d = x as! Int
EOF
kaudit="$(cd "$krepo" && bash "$SCRIPTS/diff-audit.sh")"
kforced="$(section_of "$kaudit" "Forced try or cast")"
kunwrap="$(section_of "$kaudit" "Possible force unwraps")"
expect "$kforced" '- `App/U.swift:3`' "try! is a forced try"
expect "$kforced" '- `App/U.swift:4`' "as! is a forced cast"
refute "$kforced" '- `App/U.swift:1`' "retry! is not a forced try"
refute "$kforced" '- `App/U.swift:2`' "alias! is not a forced cast"
expect "$kunwrap" '- `App/U.swift:1`' "retry! is a force unwrap"
expect "$kunwrap" '- `App/U.swift:2`' "alias! is a force unwrap"
refute "$kunwrap" '- `App/U.swift:3`' "try! is not listed as a force unwrap"

# A git command that fails stops the audit instead of printing a clean result.
fakebin="$TEST_ROOT/fake-git"
mkdir -p "$fakebin"
realgit="$(command -v git)"
cat > "$fakebin/git" <<EOF
#!/bin/sh
for a in "\$@"; do
  if [ "\$a" = "\$FAIL_GIT" ]; then echo "fatal: simulated failure" >&2; exit 128; fi
done
exec "$realgit" "\$@"
EOF
chmod +x "$fakebin/git"
for sub in diff ls-files; do
  set +e
  ferr="$(cd "$krepo" && FAIL_GIT="$sub" PATH="$fakebin:$PATH" bash "$SCRIPTS/diff-audit.sh" 2>&1 >/dev/null)"
  fcode=$?
  set -e
  [ "$fcode" -eq 2 ] || fail "a failing git $sub should stop the audit with exit 2, got $fcode"
  expect "$ferr" "could not read the changes ('git $sub' failed)" "a failing git $sub is reported"
done

# A base that looks like an option is refused, even one that git merge-base accepts.
if (cd "$krepo" && bash "$SCRIPTS/diff-audit.sh" --independent >/dev/null 2>&1); then
  fail "a base that starts with - should be refused"
fi

# project-facts.sh: a path with ":" keeps its line number, keywords have
# boundaries, and an unreadable folder is reported.
frepo="$TEST_ROOT/facts-inputs"
mkdir -p "$frepo/App" "$frepo/Locked"
printf '@Model final class X {}\nlet a = retry!\nlet c = try! load()\n' > "$frepo/App/a:b.swift"
printf 'let z = 1\n' > "$frepo/Locked/Z.swift"
chmod 000 "$frepo/Locked"
ffacts="$(bash "$SCRIPTS/project-facts.sh" "$frepo")"
chmod 755 "$frepo/Locked"
expect "$ffacts" '- `App/a:b.swift:1`' "a path with a colon keeps its line number"
expect "$ffacts" '| `try!` and `as!` | 1 | 1 |' "retry! is not counted as try!"
if [ "$(id -u)" -ne 0 ]; then
  expect "$ffacts" 'path(s) under the root could not be read' "an unreadable folder is reported"
fi

# A temporary folder that cannot be made stops both scripts.
fakemk="$TEST_ROOT/fake-mktemp"
mkdir -p "$fakemk"
printf '#!/bin/sh\necho "%s/no-such-folder"\n' "$TEST_ROOT" > "$fakemk/mktemp"
chmod +x "$fakemk/mktemp"
set +e
(cd "$krepo" && PATH="$fakemk:$PATH" bash "$SCRIPTS/diff-audit.sh" >/dev/null 2>&1)
mcode_audit=$?
PATH="$fakemk:$PATH" bash "$SCRIPTS/project-facts.sh" "$FIXTURE" >/dev/null 2>&1
mcode_facts=$?
set -e
[ "$mcode_audit" -eq 2 ] || fail "diff-audit should stop with exit 2 without a temporary folder, got $mcode_audit"
[ "$mcode_facts" -eq 2 ] || fail "project-facts should stop with exit 2 without a temporary folder, got $mcode_facts"

# A file name that is not valid UTF-8 is audited and listed under a UTF-8
# locale. Some file systems (APFS) refuse such names, so this is skipped there.
utf8_locale="$(locale -a 2>/dev/null | grep -iE '^(C|en_US)\.utf-?8$' | head -n 1 || true)"
brepo="$TEST_ROOT/bytes"
newrepo "$brepo"
git -C "$brepo" commit --quiet --allow-empty -m base
bname="$(printf 'App/lat\351.swift')"
if [ -n "$utf8_locale" ] && printf 'let w = try! load()\n' > "$brepo/$bname" 2>/dev/null && [ -f "$brepo/$bname" ]; then
  baudit="$(cd "$brepo" && LC_ALL="$utf8_locale" bash "$SCRIPTS/diff-audit.sh" 2>&1)"
  expect "$baudit" '- Files changed: 1 (1 Swift)' "a name that is not UTF-8 is counted"
  refute "$baudit" 'binary file' "a name that is not UTF-8 is not taken for binary"
  expect "$(section_of "$baudit" "Forced try or cast")" '.swift:1`' "a name that is not UTF-8 is audited"
  printf '@Model final class W {}\n' >> "$brepo/$bname"
  bfacts="$(LC_ALL="$utf8_locale" bash "$SCRIPTS/project-facts.sh" "$brepo" 2>&1)"
  expect "$bfacts" 'SwiftData models (`@Model`): 1' "project facts read a file whose name is not UTF-8"
fi

# ------------------------------------------- programs named in git config
# Git can start programs that config names: clean and process filters, hooks,
# an fsmonitor, a git inside a submodule, and a fetch in a partial clone. Each
# case below sets one up so that it leaves a mark file if it runs. Neither
# script may leave a mark. Every check runs, and all failures are listed.
prog_failures=0
pfail() { printf 'FAIL: %s\n' "$*" >&2; prog_failures=$((prog_failures + 1)); }
pexpect() { grep -qF -- "$2" <<<"$1" || pfail "$3: expected to find: $2"; }
prefute() { if grep -qF -- "$2" <<<"$1"; then pfail "$3: did not expect: $2"; fi; }
no_mark() {  # no_mark <mark file> <what>
  if [ -e "$1" ]; then pfail "$2"; rm -f "$1"; fi
}
audit_in() {  # audit_in <dir> [base]: sets out and code
  set +e
  out="$(cd "$1" && shift && bash "$SCRIPTS/diff-audit.sh" "$@" 2>&1)"
  code=$?
  set -e
}
facts_in() {  # facts_in <dir>: sets out and code
  set +e
  out="$(bash "$SCRIPTS/project-facts.sh" "$1" 2>&1)"
  code=$?
  set -e
}
# Each script runs on its own copy, so that one script's work on a repository
# (such as an index write) cannot hide what the other would do.
copy_repo() {  # copy_repo <repo> <copy>: the copy's files all look touched to git
  rm -rf "$2"
  cp -R "$1" "$2"
}
marker_script() {  # marker_script <script> <mark> <rest of the script>
  printf 'touch "%s"\n%s\n' "$2" "$3" > "$1"
}

# A clean filter runs when git compares a working-tree file with the index.
mark="$TEST_ROOT/clean-ran"
cfrepo="$TEST_ROOT/clean-filter"
newrepo "$cfrepo"
printf 'import Foundation\n' > "$cfrepo/App/A.swift"
printf '*.swift filter=mark\n' > "$cfrepo/.gitattributes"
git -C "$cfrepo" add -A
git -C "$cfrepo" commit --quiet -m base
marker_script "$TEST_ROOT/clean.sh" "$mark" 'cat'
git -C "$cfrepo" config filter.mark.clean "sh $TEST_ROOT/clean.sh"
printf 'let v = try! load()\n' >> "$cfrepo/App/A.swift"
copy_repo "$cfrepo" "$cfrepo-facts"
audit_in "$cfrepo"
no_mark "$mark" "diff-audit must not run a clean filter from config"
pexpect "$out" 'Not audited: 1 changed file(s) use a git filter' "a changed file that uses a filter is named, not audited"
facts_in "$cfrepo-facts"
no_mark "$mark" "project-facts must not run a clean filter from config"

# A process filter is a long-running program that git starts for the same job.
mark="$TEST_ROOT/process-ran"
pfrepo="$TEST_ROOT/process-filter"
newrepo "$pfrepo"
printf 'import Foundation\n' > "$pfrepo/App/A.swift"
printf '*.swift filter=proc\n' > "$pfrepo/.gitattributes"
git -C "$pfrepo" add -A
git -C "$pfrepo" commit --quiet -m base
marker_script "$TEST_ROOT/process.sh" "$mark" 'exit 1'
git -C "$pfrepo" config filter.proc.process "sh $TEST_ROOT/process.sh"
printf 'let v = try! load()\n' >> "$pfrepo/App/A.swift"
copy_repo "$pfrepo" "$pfrepo-facts"
audit_in "$pfrepo"
no_mark "$mark" "diff-audit must not run a process filter from config"
facts_in "$pfrepo-facts"
no_mark "$mark" "project-facts must not run a process filter from config"

# Git LFS stores a pointer, and its clean filter turns the file back into that
# pointer. With the filter off, an untouched file whose time changed would look
# changed, with its whole content as added lines. Such a file is left out of
# the counts and the hits, and named.
mark="$TEST_ROOT/lfs-ran"
lrepo="$TEST_ROOT/lfs"
newrepo "$lrepo"
printf '*.swift filter=lfs\n' > "$lrepo/.gitattributes"
marker_script "$TEST_ROOT/lfs-clean.sh" "$mark" 'cat >/dev/null
printf "version https://git-lfs.github.com/spec/v1\noid sha256:0\nsize 20\n"'
git -C "$lrepo" config filter.lfs.clean "sh $TEST_ROOT/lfs-clean.sh"
git -C "$lrepo" config filter.lfs.required true
printf 'let v = try! load()\n' > "$lrepo/App/Big.swift"
git -C "$lrepo" add -A
git -C "$lrepo" commit --quiet -m base
rm -f "$mark"
touch -t 202001010000 "$lrepo/App/Big.swift"
copy_repo "$lrepo" "$lrepo-facts"
audit_in "$lrepo"
no_mark "$mark" "diff-audit must not run the Git LFS clean filter"
pexpect "$out" '- Files changed: 0 (0 Swift)' "an untouched Git LFS file is not counted as changed"
prefute "$out" 'App/Big.swift:1' "an untouched Git LFS file gives no hits"
pexpect "$out" 'Not audited: 1 changed file(s) use a git filter' "a Git LFS file is named as not audited"
pexpect "$out" '- `App/Big.swift`' "the Git LFS file is listed by name"
facts_in "$lrepo-facts"
no_mark "$mark" "project-facts must not run the Git LFS clean filter"
pexpect "$out" '- Uncommitted changes: 0 files' "project facts do not count an untouched Git LFS file"
pexpect "$out" '1 more use a git filter' "project facts name the files they could not compare"

# A hook runs when the index is written. Neither script writes the index, so
# post-index-change never fires, even when a file's time changed.
mark="$TEST_ROOT/hook-ran"
hrepo="$TEST_ROOT/hooks"
newrepo "$hrepo"
printf 'import Foundation\n' > "$hrepo/App/A.swift"
printf 'import Foundation\n' > "$hrepo/App/B.swift"
git -C "$hrepo" add -A
git -C "$hrepo" commit --quiet -m base
mkdir -p "$hrepo/.git/hooks"
printf '#!/bin/sh\ntouch "%s"\n' "$mark" > "$hrepo/.git/hooks/post-index-change"
chmod +x "$hrepo/.git/hooks/post-index-change"
touch -t 202001010000 "$hrepo/App/A.swift"
printf 'let v = try! load()\n' >> "$hrepo/App/B.swift"
copy_repo "$hrepo" "$hrepo-facts"
index_before="$(cksum < "$hrepo/.git/index")"
audit_in "$hrepo"
no_mark "$mark" "diff-audit must not run a hook"
[ "$(cksum < "$hrepo/.git/index")" = "$index_before" ] || pfail "diff-audit must not write the index"
pexpect "$(section_of "$out" "Forced try or cast")" '- `App/B.swift:2`' "the audit still sees the change"
facts_in "$hrepo-facts"
no_mark "$mark" "project-facts must not run a hook"
[ "$(cksum < "$hrepo-facts/.git/index")" = "$index_before" ] || pfail "project-facts must not write the index"

# An fsmonitor hook runs when git reads the index with core.fsmonitor set.
mark="$TEST_ROOT/fsmonitor-ran"
mrepo="$TEST_ROOT/fsmonitor"
newrepo "$mrepo"
printf 'import Foundation\n' > "$mrepo/App/A.swift"
git -C "$mrepo" add -A
git -C "$mrepo" commit --quiet -m base
marker_script "$TEST_ROOT/fsmonitor.sh" "$mark" 'exit 1'
git -C "$mrepo" config core.fsmonitor "$TEST_ROOT/fsmonitor.sh"
chmod +x "$TEST_ROOT/fsmonitor.sh"
printf 'let v = try! load()\n' >> "$mrepo/App/A.swift"
audit_in "$mrepo"
no_mark "$mark" "diff-audit must not run an fsmonitor hook"
facts_in "$mrepo"
no_mark "$mark" "project-facts must not run an fsmonitor hook"

# A submodule has its own config. To see whether a submodule changed, git runs
# another git inside it, and diff.submodule=diff runs a git diff there, so the
# submodule's own filter and textconv programs would run.
mark="$TEST_ROOT/submodule-ran"
srepo="$TEST_ROOT/super"
newrepo "$srepo"
printf 'import Foundation\n' > "$srepo/App/A.swift"
newrepo "$srepo/Sub"
printf 'import Foundation\n' > "$srepo/Sub/App/S.swift"
printf '*.swift filter=subclean diff=subtext\n' > "$srepo/Sub/.gitattributes"
git -C "$srepo/Sub" add -A
git -C "$srepo/Sub" commit --quiet -m sub-base
printf '[submodule "Sub"]\n\tpath = Sub\n\turl = ./Sub\n' > "$srepo/.gitmodules"
git -C "$srepo" -c advice.addEmbeddedRepo=false add -A 2>/dev/null
git -C "$srepo" commit --quiet -m base
printf 'let s = 1\n' >> "$srepo/Sub/App/S.swift"
git -C "$srepo/Sub" commit --quiet -am sub-next
marker_script "$TEST_ROOT/sub-clean.sh" "$mark" 'cat'
marker_script "$TEST_ROOT/sub-text.sh" "$mark" 'cat "$1"'
git -C "$srepo/Sub" config filter.subclean.clean "sh $TEST_ROOT/sub-clean.sh"
git -C "$srepo/Sub" config diff.subtext.textconv "sh $TEST_ROOT/sub-text.sh"
git -C "$srepo" config diff.submodule diff
printf 'let t = try! load()\n' >> "$srepo/Sub/App/S.swift"
printf 'let v = try! load()\n' >> "$srepo/App/A.swift"
copy_repo "$srepo" "$srepo-facts"
audit_in "$srepo"
no_mark "$mark" "diff-audit must not run a program from a submodule's config"
pexpect "$(section_of "$out" "Forced try or cast")" '- `App/A.swift:2`' "the superproject is still audited"
facts_in "$srepo-facts"
no_mark "$mark" "project-facts must not run a program from a submodule's config"

# An external diff program from config is not run either.
mark="$TEST_ROOT/extdiff-ran"
xrepo="$TEST_ROOT/external-diff"
newrepo "$xrepo"
printf 'import Foundation\n' > "$xrepo/App/A.swift"
git -C "$xrepo" add -A
git -C "$xrepo" commit --quiet -m base
marker_script "$TEST_ROOT/extdiff.sh" "$mark" 'exit 0'
git -C "$xrepo" config diff.external "sh $TEST_ROOT/extdiff.sh"
printf 'let v = try! load()\n' >> "$xrepo/App/A.swift"
audit_in "$xrepo"
no_mark "$mark" "diff-audit must not run an external diff from config"
pexpect "$(section_of "$out" "Forced try or cast")" '- `App/A.swift:2`' "an external diff does not hide a change"

# A partial clone downloads a missing object when git needs it, by running a
# fetch, which starts the upload program named in config. The audit downloads
# nothing: it stops instead. A git too old to be stopped is refused.
mark="$TEST_ROOT/fetch-ran"
remote="$TEST_ROOT/promisor"
newrepo "$remote"
printf 'let a = 1\n' > "$remote/App/A.swift"
git -C "$remote" add -A
git -C "$remote" commit --quiet -m one
printf 'let a = 2\n' > "$remote/App/A.swift"
git -C "$remote" commit --quiet -am two
git -C "$remote" config uploadpack.allowFilter true
git -C "$remote" config uploadpack.allowAnySHA1InWant true
partial="$TEST_ROOT/partial"
git clone --quiet --filter=blob:none "file://$remote" "$partial"
marker_script "$TEST_ROOT/upload.sh" "$mark" 'exec git upload-pack "$@"'
git -C "$partial" config remote.origin.uploadpack "sh $TEST_ROOT/upload.sh"
audit_in "$partial" HEAD~1
no_mark "$mark" "diff-audit must not download missing objects in a partial clone"
[ "$code" -eq 2 ] || pfail "diff-audit should stop with exit 2 when an object is missing, got $code"
oldgit="$TEST_ROOT/old-git"
mkdir -p "$oldgit"
cat > "$oldgit/git" <<EOF
#!/bin/sh
# The first word that is not an option, or the value of -c, is the command.
skip=0
for a in "\$@"; do
  if [ "\$skip" = 1 ]; then skip=0; continue; fi
  case "\$a" in
    --version) echo "git version 2.43.0"; exit 0 ;;
    -c) skip=1 ;;
    -*) ;;
    version) echo "git version 2.43.0"; exit 0 ;;
    *) break ;;
  esac
done
exec "$realgit" "\$@"
EOF
chmod +x "$oldgit/git"
set +e
out="$(cd "$partial" && PATH="$oldgit:$PATH" bash "$SCRIPTS/diff-audit.sh" 2>&1)"
code=$?
set -e
no_mark "$mark" "diff-audit must not download missing objects with an older git"
[ "$code" -eq 2 ] || pfail "diff-audit should refuse a partial clone with git older than 2.44, got $code"
pexpect "$out" 'partial clone' "the refusal says why"
set +e
out="$(PATH="$oldgit:$PATH" bash "$SCRIPTS/project-facts.sh" "$partial" 2>&1)"
set -e
no_mark "$mark" "project-facts must not download missing objects with an older git"
pexpect "$out" '- Uncommitted changes: unknown' "project facts do not run git status in a partial clone with an older git"


# Possible secrets in .env and .xcconfig files: a secret-named key with a real
# value, or a value shaped like a credential, is listed by file and line. Empty
# values, placeholders, $(VAR) and ${VAR} references and templates such as
# .env.example are not. A file git ignores is not read. Every value is an ENV
# marker, and none may be printed.
ENV_SEC="Possible secrets in .env and .xcconfig files"
erepo="$TEST_ROOT/dotenv"
newrepo "$erepo"
printf 'import Foundation\n' > "$erepo/App/A.swift"
printf 'PRODUCT_NAME = App\n' > "$erepo/App/Secrets.xcconfig"
git -C "$erepo" add -A
git -C "$erepo" commit --quiet -m "baseline"
cat > "$erepo/.env" <<'EOF'
# API_KEY=ENV01-old-commented
API_KEY=ENV02-plain
export STRIPE_SECRET="ENV03-quoted"
DB_PASSWORD = 'ENV04-single'
EMPTY_TOKEN=
REF_TOKEN=${OTHER_TOKEN}
REF2_TOKEN=$OTHER_TOKEN
PH_API_KEY=<your-api-key>
PH2_SECRET=changeme
AUTH_TOKEN_URL=https://auth.example.com/ENV10-url
APP_NAME=ENV11-not-a-secret
AWS_ID=AKIAENV12ABCDEFGHIJ
SESSION_KEY=ENV13-inline # note
TOKEN_ENABLED=true
EOF
printf 'CLIENT_SECRET=ENV21-local\nPUBLIC_FLAG=1\n' > "$erepo/.env.local"
git -C "$erepo" add .env.local
printf 'API_KEY=ENV31-template\nOPENAI_KEY=sk-xxxxxxxxxxxxxxxx\nGH_TOKEN=ghp_ENV33abcdefgh\n' > "$erepo/.env.example"
cat > "$erepo/App/Secrets.xcconfig" <<'EOF'
PRODUCT_NAME = App
API_KEY = ENV42-xcconfig
API_KEY[config=Debug] = ENV43-debug
SIGNING_KEY = $(SIGNING_KEY_FROM_CI)
// SERVICE_TOKEN = ENV45-commented
#include "Other.xcconfig"
BASE_URL = https:/$()/api.example.com/ENV47
SERVICE_TOKEN = ENV48-tail // comment
EOF
printf '.env.private\n' > "$erepo/.gitignore"
printf 'API_KEY=ENV51-ignored\n' > "$erepo/.env.private"
copy_repo "$erepo" "$erepo-staged"
git -C "$erepo-staged" add .env
audit_in "$erepo"
esec="$(section_of "$out" "$ENV_SEC")"
pexpect "$out" "### $ENV_SEC (12)" "secrets in .env and .xcconfig files are listed"
for hit in .env:1 .env:2 .env:3 .env:4 .env:12 .env:13 .env.local:1 .env.example:3 App/Secrets.xcconfig:2 App/Secrets.xcconfig:3 App/Secrets.xcconfig:5 App/Secrets.xcconfig:8; do
  pexpect "$esec" "- \`$hit\`" "a secret at $hit is listed"
done
for hit in .env:5 .env:6 .env:7 .env:8 .env:9 .env:10 .env:11 .env:14 .env.local:2 .env.example:1 .env.example:2 App/Secrets.xcconfig:4 App/Secrets.xcconfig:6 App/Secrets.xcconfig:7; do
  prefute "$esec" "\`$hit\`" "no secret at $hit"
done
prefute "$out" '.env.private' "a file git ignores is not read"
prefute "$out" 'ENV' "no value from a .env or .xcconfig file is printed"
prefute "$out" 'AKIA' "a credential-shaped value is never printed"
prefute "$out" 'ghp_' "a credential-shaped value in a template is never printed"
sens="$(section_of "$out" "Sensitive files changed")"
pexpect "$sens" '- `.env`' "a changed .env file is named as sensitive"
pexpect "$sens" '- `.env.local`' "a new .env.local file is named as sensitive"
prefute "$sens" '`.env.example`' "a .env template is not named as sensitive"
untracked_sec="$esec"
audit_in "$erepo-staged"
esec="$(section_of "$out" "$ENV_SEC")"
[ "$esec" = "$untracked_sec" ] || pfail "a staged .env file gives the same secrets as an untracked one"

# Odd file names. Each one is audited and printed escaped, C-style, so no
# control character reaches the output: a backslash as \\, a backtick as \140,
# a carriage return as \r and any other control character as \ooo. A name
# that cannot be carried in a line is named as not audited, and the report
# does not end with "No flags".
CR="$(printf '\r')"
ESC="$(printf '\033')"
nrepo="$TEST_ROOT/odd-names"
newrepo "$nrepo"
printf 'import Foundation\n' > "$nrepo/App/Mod.Swift"
git -C "$nrepo" add -A
git -C "$nrepo" commit --quiet -m base
printf 'let m = try! load()\n' >> "$nrepo/App/Mod.Swift"
for n in 'Ba\nck' 'UP' "CR${CR}Name" "Esc${ESC}[31m" 'Back`tick'; do
  printf 'let x = try! load()\n' > "$nrepo/App/$n.swift"
done
mv "$nrepo/App/UP.swift" "$nrepo/App/UP.SWIFT"
printf 'API_KEY=ghp_ABCDEFGHIJKLMNOPQRSTUVWXYZ012345\n' > "$nrepo/.ENV"
printf 'SECRET_TOKEN = ghp_ABCDEFGHIJKLMNOPQRSTUVWXYZ012345\n' > "$nrepo/App/Up.XCCONFIG"
copy_repo "$nrepo" "$nrepo-staged"
git -C "$nrepo-staged" add -A
for d in "$nrepo" "$nrepo-staged"; do
  audit_in "$d"
  nforced="$(section_of "$out" "Forced try or cast")"
  pexpect "$out" '- Files changed: 8 (6 Swift)' "every odd name is counted ($d)"
  pexpect "$nforced" '- `App/Mod.Swift:2`' "a tracked .Swift file is audited ($d)"
  pexpect "$nforced" '- `App/UP.SWIFT:1`' "an upper-case .SWIFT file is audited ($d)"
  pexpect "$nforced" '- `App/Ba\\nck.swift:1`' "a name with a backslash is audited and escaped ($d)"
  pexpect "$nforced" '- `App/CR\rName.swift:1`' "a carriage return in a name is escaped ($d)"
  pexpect "$nforced" '- `App/Esc\033[31m.swift:1`' "an escape character in a name is escaped ($d)"
  pexpect "$nforced" '- `App/Back\140tick.swift:1`' "a backtick in a name is escaped ($d)"
  nconf="$(section_of "$out" "Possible secrets in .env and .xcconfig files")"
  pexpect "$nconf" '- `.ENV:1`' "an upper-case .ENV file is read for secrets ($d)"
  pexpect "$nconf" '- `App/Up.XCCONFIG:1`' "an upper-case .XCCONFIG file is read for secrets ($d)"
  pexpect "$(section_of "$out" "Sensitive files changed")" '- `.ENV`' "an upper-case .ENV file is sensitive ($d)"
  prefute "$out" "$CR" "no carriage return from a name reaches the output ($d)"
  prefute "$out" "$ESC" "no escape character from a name reaches the output ($d)"
  prefute "$out" 'ghp_' "no value is printed ($d)"
done

# A name with a tab or a newline cannot be carried, so it is named, escaped,
# and a report with nothing else in it does not end with "No flags".
srepo="$TEST_ROOT/skipped-names"
newrepo "$srepo"
git -C "$srepo" commit --quiet --allow-empty -m base
printf 'let x = try! load()\n' > "$srepo/App/Tab$(printf '\t')Name.swift"
printf 'let y = try! load()\n' > "$srepo/App/New
Line.swift"
audit_in "$srepo"
pexpect "$out" '- Not audited: 2' "the summary counts files that were not audited"
pexpect "$out" '- `App/Tab\tName.swift`' "a skipped name with a tab is listed, escaped"
pexpect "$out" '- `App/New\nLine.swift`' "a skipped name with a newline is listed, escaped"
prefute "$out" 'No flags.' "a report with skipped files does not say No flags"
pexpect "$out" 'No flags in the files the audit could read' "the report says which files the clean result covers"

# project-facts counts and lists upper-case .SWIFT files, prints names
# escaped and says when a name could not be listed.
frepo="$TEST_ROOT/facts-names"
newrepo "$frepo"
printf '@Model final class A {}\n' > "$frepo/App/UP.SWIFT"
printf '@Model final class B {}\n' > "$frepo/App/Esc${ESC}[1m.swift"
printf '@Model final class C {}\n' > "$frepo/App/Back\`tick.swift"
printf '@Model final class D {}\n' > "$frepo/App/New
Line.swift"
facts_in "$frepo"
pexpect "$out" '3 Swift files' "an upper-case .SWIFT file is counted"
pexpect "$out" '- `App/UP.SWIFT:1`' "an upper-case .SWIFT file is read"
pexpect "$out" '- `App/Esc\033[1m.swift:1`' "an escape character in a name is escaped"
pexpect "$out" '- `App/Back\140tick.swift:1`' "a backtick in a name is escaped"
prefute "$out" "$ESC" "no escape character from a name reaches the output"
pexpect "$out" 'Note: 1 path(s) have a newline in the name' "a name that cannot be listed is counted"

[ "$prog_failures" -eq 0 ] || fail "$prog_failures check(s) failed, listed above"

# ------------------------------------------------ raw names, locks and comments
irepo="$TEST_ROOT/issues"
newrepo "$irepo"
mkdir -p "$irepo/AppTests"
printf 'import Foundation\n' > "$irepo/App/Keys.swift"
cat > "$irepo/AppTests/RawTests.swift" <<'EOF'
import Testing
@Suite struct RawTests {
    @Test func `skips deleted rows`() {
        #expect(true)
    }
    @Test func `keeps new rows`() {
        #expect(true)
    }
    @Test func `plain`() {}
}
EOF
git -C "$irepo" add -A
git -C "$irepo" commit --quiet -m "baseline"

# An edited body, and a name that loses backticks it did not need, remove nothing (#22).
cat > "$irepo/AppTests/RawTests.swift" <<'EOF'
import Testing
@Suite struct RawTests {
    @Test func `skips deleted rows`() async {
        #expect(1 == 1)
    }
    @Test func `keeps new rows`() {
        #expect(true)
    }
    @Test func plain() {}
}
EOF
out="$(cd "$irepo" && PLAYBOOK_AUDIT_STRICT=1 bash "$SCRIPTS/diff-audit.sh")" || fail "an edited raw-named test is not a blocker"
refute "$out" '### Test functions removed' "an edited raw-named test is not removed"

# A deleted one is a blocker, and its name is not printed (#22).
cat > "$irepo/AppTests/RawTests.swift" <<'EOF'
import Testing
@Suite struct RawTests {
    @Test func `keeps new rows`() {
        #expect(true)
    }
    @Test func `plain`() {}
}
EOF
code=0
out="$(cd "$irepo" && PLAYBOOK_AUDIT_STRICT=1 bash "$SCRIPTS/diff-audit.sh")" || code=$?
[[ "$code" == 1 ]] || fail "a deleted raw-named test should exit 1 in strict mode, got $code"
expect "$out" '### Test functions removed (1)' "a deleted raw-named test"
expect "$out" '- `AppTests/RawTests.swift`, line 3 before this change' "the line of a deleted raw-named test"
refute "$out" 'skips deleted rows' "the name of a deleted test is never printed"
git -C "$irepo" checkout --quiet -- AppTests

# Locks (#31), secrets in a wrapped literal and .env (#23), and """ in comments (#31).
cat > "$irepo/App/Keys.swift" <<'EOF'
enum Keys {
    static let apiKey = "ISS01" // note: avoid """ here
    let plain1 = "not listed"
    let lock = NSRecursiveLock()
    let other = OSAllocatedUnfairLock()
    static let authToken = Data("ISS02".utf8)
    static let clientSecret = String("ISS03")
    static let signingKey: [UInt8] = [UInt8]("ISS04".utf8)
    let plain2 = "not listed"
    static let password = "https://ISS05" /* """ */
    let plain3 = "not listed"
    static let passphrase = """ // TODO
        ISS06
        """
    let plain4 = "not listed"
    static let accessKey =
        // avoid """ here
        "ISS07"
    let plain5 = "not listed"
    static let token = #"""
        ISS08 // """
        ISS09
        """#
    let plain6 = "not listed"
    static let secret = ("https://a", """
        ISS10
        """)
    let plain7 = "not listed"
}
EOF
printf 'API_KEY=ISS11\n' > "$irepo/.env"
out="$(cd "$irepo" && PLAYBOOK_AUDIT_MAX=50 bash "$SCRIPTS/diff-audit.sh")"
expect "$out" '### Legacy concurrency (2)' "recursive and unfair locks"
expect "$(section_of "$out" "Legacy concurrency")" '- `App/Keys.swift:4`' "NSRecursiveLock"
expect "$(section_of "$out" "Legacy concurrency")" '- `App/Keys.swift:5`' "OSAllocatedUnfairLock"
secrets="$(section_of "$out" "Possible secrets in source")"
for n in $(grep -n 'ISS' "$irepo/App/Keys.swift" | cut -d: -f1); do
  expect "$secrets" "\`App/Keys.swift:$n\`" "the secret on line $n"
done
for n in $(grep -n 'plain' "$irepo/App/Keys.swift" | cut -d: -f1); do
  refute "$secrets" "\`App/Keys.swift:$n\`" "line $n is not a secret"
done
expect "$(section_of "$out" "Possible secrets in .env and .xcconfig files")" '- `.env:1`' "a key in a new .env file"
expect "$(section_of "$out" "Sensitive files changed")" '- `.env`' "a new .env file is sensitive"
refute "$out" 'ISS' "no secret value is printed"

# ------------------------------------- the commands in the Claude directory copy
# That copy has no scripts, so its diff audit is a list of commands. Run them as
# written, in one shell, on a repo with a hit for each (#24).
drepo="$TEST_ROOT/doc audit"
newrepo "$drepo"
mkdir -p "$drepo/Tests" "$drepo/My Models" "$drepo/fastlane"
printf 'import Testing\n@Test\nfunc oldCase() {}\n@Test func edited() { #expect(true) }\n@Test func `raw name`() {}\n' > "$drepo/Tests/RetryCases.swift"
printf '@Model final class Gone {}\n' > "$drepo/My Models/Gone.swift"
printf '@Model final class Kept {\n    var a = 1\n}\n' > "$drepo/My Models/Kept One.swift"
printf '@Model final class Plain {}\n' > "$drepo/My Models/Plain.swift"
printf 'import Foundation\n' > "$drepo/App/Old.swift"
git -C "$drepo" add -A
git -C "$drepo" commit --quiet -m "baseline"
printf 'import Testing\n@Test func edited() { #expect(1 == 1); _ = try! load() }\n' > "$drepo/Tests/RetryCases.swift"
rm "$drepo/My Models/Gone.swift"
printf '@Model final class Kept {\n    var a = 2\n}\n' > "$drepo/My Models/Kept One.swift"
printf 'final class Plain {}\n' > "$drepo/My Models/Plain.swift"
printf 'import Foundation\n// try! in a comment, and DispatchQueue\nlet q = DispatchQueue.main\n' > "$drepo/App/Old.swift"
cat > "$drepo/App/New File.swift" <<'EOF'
let a = try! load()
// let b = try! load()
final class Box: @unchecked Sendable {}
let t = Task(priority: .high) { }
let l = OSAllocatedUnfairLock()
let u = name!
// TODO: later
let apiKey = Data("DOC01".utf8)
let b = "ghp_DOC02abcdefgh"
let notes = "@Model"
EOF
printf 'The @Model macro\n' > "$drepo/README.md"
printf 'x\n' > "$drepo/App.xcscheme"
printf 'x\n' > "$drepo/All.xctestplan"
printf 'x\n' > "$drepo/fastlane/Fastfile"
printf 'x\n' > "$drepo/ExportOptions.plist"
printf 'K=DOC03\n' > "$drepo/.env"
printf 'K=\n' > "$drepo/.env.example"
doc="$ROOT/claude-plugin/skills/ios-playbook/references/diff-audit.md"
# Every block but the one that compares with another branch.
awk '/^```bash/ { on = 1; n++; next } /^```/ { on = 0; next } on && n != 2 { print }' "$doc" > "$TEST_ROOT/doc-audit.sh"
grep -q '^added()' "$TEST_ROOT/doc-audit.sh" || fail "the directory copy's audit commands were not found"
dout="$(cd "$drepo" && bash "$TEST_ROOT/doc-audit.sh" 2>&1)"
want="$(cat <<'EOF'
App/New File.swift:3
App/New File.swift:1
Tests/RetryCases.swift: oldCase
Tests/RetryCases.swift: raw name
Tests/RetryCases.swift:2
Tests/RetryCases.swift:2
App/New File.swift:1
App/New File.swift:6
App/Old.swift:3
App/New File.swift:5
App/New File.swift:4
App/New File.swift:7
App/New File.swift:8
App/New File.swift:9
My Models/Kept One.swift
App/New File.swift
My Models/Gone.swift
My Models/Plain.swift
All.xctestplan
App.xcscheme
ExportOptions.plist
fastlane/Fastfile
.env
EOF
)"
[[ "$dout" == "$want" ]] || fail "the directory copy's audit commands gave: $(diff <(echo "$want") <(echo "$dout") || true)"

# ------------------------------------------------ commands in verification-gates
gates="$ROOT/skills/ios-playbook/references/verification-gates.md"
# Gate 1: a warning counts only for the file that was touched (#29).
LOG_DIR="$TEST_ROOT/gate logs"
mkdir -p "$LOG_DIR"
printf '%s\n' "$drepo/App/DetailView.swift:1:2: warning: not yours" "$drepo/App/View.swift:3:4: warning: yours" \
  "$drepo/Packages/Core/View.swift:5:6: warning: not yours" "$drepo/App/Old.swift:7:8: warning: yours" > "$LOG_DIR/build.log"
printf 'let v = 1\n' > "$drepo/App/View.swift"
awk '/^Pass means exit 0/ { found = 1 } found && /^```bash/ { on = 1; next } on && /^```/ { exit } on { print }' "$gates" > "$TEST_ROOT/gate1.sh"
for from in . App; do
  gout="$(cd "$drepo/$from" && LOG_DIR="$LOG_DIR" bash "$TEST_ROOT/gate1.sh")"
  [[ "$gout" == "$drepo/App/Old.swift:7:8: warning: yours
$drepo/App/View.swift:3:4: warning: yours" ]] || fail "gate 1 from $from should list only the touched files: $gout"
done

# Gate 6: the app is picked, not a UI test runner, an App Clip or a watch app (#29).
fakexc="$TEST_ROOT/fakexc"
mkdir -p "$fakexc"
cat > "$fakexc/xcodebuild" <<'EOF'
#!/bin/sh
target() {
  printf 'Build settings for action build and target %s:\n    PRODUCT_TYPE = %s\n    TARGET_BUILD_DIR = /b\n    WRAPPER_EXTENSION = app\n    WRAPPER_NAME = %s\n' "$1" "$2" "$3"
}
target UITests com.apple.product-type.bundle.ui-testing UITests-Runner.app
target Clip com.apple.product-type.application.on-demand-install-capable Clip.app
target Watch com.apple.product-type.application.watchapp2 Watch.app
target App com.apple.product-type.application 'My App.app'
target Other com.apple.product-type.application Other.app
EOF
chmod +x "$fakexc/xcodebuild"
awk '/^APP_PATH=/ { on = 1 } on { print } on && /^echo/ { exit }' "$gates" > "$TEST_ROOT/gate6.sh"
gout="$(PATH="$fakexc:$PATH" SCHEME=App DEST=x bash "$TEST_ROOT/gate6.sh")"
[[ "$gout" == "/b/My App.app" ]] || fail "gate 6 should pick the app, got: $gout"

printf 'script tests passed\n'
