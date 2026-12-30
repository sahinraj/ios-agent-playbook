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
expect "$facts" 'swiftLanguageModes: [.v6]' "package language mode"
expect "$facts" '- FieldLog' "shared scheme"
expect "$facts" '- FieldLog.xctestplan' "test plan"
expect "$facts" 'SwiftData models (`@Model`): 2' "model count"
expect "$facts" '`FieldLog/Persistence/InspectionStore.swift:4` @ModelActor' "model actor"
expect "$facts" 'no `VersionedSchema`' "unversioned schema note"
expect "$facts" '| `@unchecked Sendable` | 1 | 1 |' "escape hatch count"
expect "$facts" '`FieldLog/Sync/SyncEngine.swift:2` @preconcurrency import Combine' "escape hatch list"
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
expect "$audit" '`App/Sync.swift:3` final class Sync: @unchecked Sendable {' "silencer line number"
expect "$audit" '### Forced try or cast (1)' "forced try"
expect "$audit" '### Forced try or cast in tests or previews (1)' "forced try in a test file is not a blocker"
expect "$audit" '`AppTests/SyncTests.swift:5`' "forced try in a test file is listed"
expect "$audit" '### Lint suppressions (1)' "lint suppression in a comment"
expect "$audit" '### Tests disabled or skipped (1)' "disabled test"
expect "$audit" '### Test functions removed (1)' "removed test"
expect "$audit" '`AppTests/SyncTests.swift` func retriesAfterTimeout' "removed test name"
refute "$audit" '`AppTests/SyncTests.swift` func runsOnce' "an edited test is not a removed test"
expect "$audit" '### Possible force unwraps' "force unwraps"
expect "$audit" '`App/New.swift:4`' "untracked file is audited"
expect "$audit" '### Legacy concurrency (1)' "legacy concurrency"
expect "$audit" '### Unstructured tasks (1)' "unstructured task"
expect "$audit" '### Debug output (1)' "print"
expect "$audit" '### TODO, FIXME, HACK (2)' "todo"
expect "$audit" '### fatalError and preconditionFailure (1)' "fatalError"
expect "$audit" '### Sleeps (1)' "sleep"
expect "$audit" '### Possible secrets in source (3)' "secret"
expect "$audit" '`App/Sync.swift:18` (line not shown, it may hold a secret)' "a secret is listed by file and line"
refute "$audit" 'abc123' "a secret value is never printed"
refute "$audit" 'hunter2-plaintext' "a secret in a TODO comment is never printed"
refute "$audit" 'tok-in-unwrap-line' "a secret on a force unwrap line is never printed"
expect "$audit" '### Files with @Model types changed or removed (1)' "model file"
expect "$audit" '`App/Trip.swift`' "model file name"
expect "$audit" '### Sensitive files changed (1)' "sensitive file"
expect "$audit" '`App.xcodeproj/project.pbxproj`' "project file"
refute "$audit" 'data.count != 0' "inequality is not a force unwrap"

# Secrets: every common declaration form is hidden. Each line also carries TODO,
# so the TODO rule would print it if redaction missed it. Values are SV01..SV50.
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
for n in 01 02 03 04 05 06 07 08 09 10 11 12 13 14 15 16 17 18 19 20 21 22 23 25 26 27 28 29 30 31 32 33 34 35 36 37 40 41 42 43 44 45 46 47 48 49 50; do
  refute "$saudit" "SV$n" "secret value SV$n is never printed"
done
refute "$saudit" 'BEGIN PRIVATE KEY' "a PEM header is never printed"
expect "$saudit" 'SV24-plain-text TODO' "a plain multi-line literal is still shown"
expect "$saudit" '// TODO: tidy the layout' "a line with no secret is still shown"
expect "$saudit" '### Possible secrets in source (45)' "every secret form is listed"
expect "$saudit" '`App/Keys.swift:14` (line not shown, it may hold a secret)' "a value on the next line is listed"
expect "$saudit" '`App/Keys.swift:15` (line not shown, it may hold a secret)' "a multi-line secret declaration is listed"
expect "$saudit" '`App/Keys.swift:17` (line not shown, it may hold a secret)' "a multi-line literal body is hidden"
expect "$saudit" '`App/Keys.swift:23` (line not shown, it may hold a secret)' "a plist value in a string is listed"
expect "$saudit" '`App/Keys.swift:46` (line not shown, it may hold a secret)' "a value after a comment and a blank line is listed"
expect "$saudit" '`App/Keys.swift:47` (line not shown, it may hold a secret)' "a URL with a user and password is listed"
expect "$saudit" '`App/Keys.swift:52` (line not shown, it may hold a secret)' "a connection string key is listed"
expect "$saudit" '`App/Keys.swift:58` (line not shown, it may hold a secret)' "a secret joined with + on the next line is listed"
expect "$saudit" '`App/Keys.swift:60` (line not shown, it may hold a secret)' "a ?? fallback secret on the next line is listed"
expect "$saudit" '`App/Keys.swift:64` (line not shown, it may hold a secret)' "every fragment of a continued secret is listed, past a comment"
expect "$saudit" '`App/Keys.swift:66` (line not shown, it may hold a secret)' "a fragment that starts with + is listed"
expect "$saudit" '`App/Keys.swift:67` (line not shown, it may hold a secret)' "a fragment that starts with ?? is listed"
expect "$saudit" '`App/Keys.swift:69` (line not shown, it may hold a secret)' "a secret inside an open call is listed"
expect "$saudit" 'static let label = "shown after chain"' "a line after a finished secret expression is still shown"
expect "$saudit" '`App/Keys.swift:73` (line not shown, it may hold a secret)' "a secret computed property body is listed"
expect "$saudit" '`App/Keys.swift:76` (line not shown, it may hold a secret)' "a secret closure body is listed"
expect "$saudit" 'let note = "shown in func"' "a function named after a secret still shows its body"
expect "$saudit" '`App/Keys.swift:82` (line not shown, it may hold a secret)' "a secret switch expression body is listed"
expect "$saudit" '`App/Keys.swift:86` (line not shown, it may hold a secret)' "a quote run inside a raw literal does not end it"
expect "$saudit" '`App/Keys.swift:87` (line not shown, it may hold a secret)' "a raw literal stays hidden to its own delimiter"
expect "$saudit" 'static let label2 = "shown after raw"' "a line after a raw literal is still shown"
expect "$saudit" '`App/Keys.swift:92` (line not shown, it may hold a secret)' "an escaped quote run does not end a literal"
expect "$saudit" '`App/Keys.swift:96` (line not shown, it may hold a secret)' "a literal inside a secret closure is hidden"
expect "$saudit" '`App/Keys.swift:98` (line not shown, it may hold a secret)' "a secret closure stays hidden after a literal inside it"
expect "$saudit" 'static let label3 = "shown after body"' "a line after a secret closure is still shown"
expect "$saudit" '`App/Keys.swift:56` static let note = "release notes" // TODO' "a plain string after the new forms is still shown"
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
expect "$gaudit" '`App/Gap.swift:4` (line not shown, it may hold a secret)' "a line added inside a secret literal is listed by file and line"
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
for n in 51 52 53 54 55 56 57 58 59 60 61; do
  refute "$maudit" "SV$n" "secret value SV$n is never printed"
done
for n in 5 8 10 12 16 18 21 25 29 32; do
  expect "$maudit" "\`App/More.swift:$n\` (line not shown, it may hold a secret)" "line $n of a missed secret form is listed by file and line"
done
expect "$maudit" '### Possible secrets in source (10)' "every missed secret form is listed"
expect "$maudit" 'static let label4 = "shown after closures"' "a line after the closures is still shown"
expect "$maudit" '`App/More.swift:35` static let headers = ["***": "***"] // TODO' "a quoted value with no spaces is masked"
expect "$maudit" 'print("Saved the draft")' "quoted text with spaces is shown"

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

printf 'script tests passed\n'
