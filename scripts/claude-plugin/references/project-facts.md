# Collecting project facts

Run these read-only commands from the repo root and read every result. None of them builds, resolves packages or writes into the project. Skip build and dependency folders (`DerivedData`, `.build`, `Pods`, `Carthage`) when you read the results.

## Workspaces, projects and packages

```bash
find . -name '*.xcworkspace' -not -path '*/.build/*' -not -path '*/Pods/*' -not -path '*.xcodeproj/*'
find . -name '*.xcodeproj' -not -path '*/.build/*' -not -path '*/Pods/*'
find . -name Package.swift -not -path '*/.build/*'
```

## Build settings

```bash
grep -rhoE '(IPHONEOS|MACOSX|XROS|WATCHOS|TVOS)_DEPLOYMENT_TARGET = [^;]+' --include=project.pbxproj --include='*.xcconfig' . | sort | uniq -c
grep -rhoE '(SWIFT_VERSION|SWIFT_STRICT_CONCURRENCY|SWIFT_DEFAULT_ACTOR_ISOLATION|SWIFT_APPROACHABLE_CONCURRENCY|SWIFT_UPCOMING_FEATURE_[A-Z_]+) = [^;]+' --include=project.pbxproj --include='*.xcconfig' . | sort | uniq -c
```

The count says how many build configurations use each value. Mixed values are a finding: two deployment targets or two Swift versions usually mean targets with different settings, so find out which target you are changing. Unset settings fall back to Xcode defaults. To see the resolved values for one scheme, run `xcodebuild -scheme <Scheme> -showBuildSettings`.

## Package manifests

In each `Package.swift`, read the tools version on line 1, `platforms:`, `swiftLanguageModes:` or per-target `.swiftLanguageMode(...)`, and `swiftSettings` such as `.enableUpcomingFeature(...)` and `.defaultIsolation(...)`. The tools version is not the language mode.

## Schemes and test plans

```bash
find . -path '*/xcshareddata/xcschemes/*.xcscheme' -not -path '*/.build/*'
find . -name '*.xctestplan' -not -path '*/.build/*'
xcodebuild -list
```

Schemes that are not shared, and package schemes, only show up in `xcodebuild -list`.

## Frameworks the sources import

```bash
grep -rhoE '^[[:space:]]*(@[A-Za-z_]+[[:space:]]+)*import[[:space:]]+[A-Za-z_]+' --include='*.swift' . | awk '{print $NF}' | sort | uniq -c | sort -rn | head -20
```

## Persistence

```bash
grep -rnE '@Model([^A-Za-z]|$)|VersionedSchema|SchemaMigrationPlan|MigrationStage\.|ModelContainer\(|@ModelActor' --include='*.swift' .
grep -rnE 'cloudKitDatabase|NSPersistentCloudKitContainer|NSPersistentContainer|NSManagedObjectContext' --include='*.swift' .
find . -name '*.xcdatamodeld' -not -path '*/.build/*'
```

## Concurrency already in the code

```bash
grep -rnE '@unchecked[[:space:]]+Sendable|nonisolated\(unsafe\)|@preconcurrency' --include='*.swift' .
grep -rlE 'DispatchQueue|DispatchGroup|DispatchSemaphore|OperationQueue|Task\.detached|NSLock' --include='*.swift' . | wc -l
```

## Tests

```bash
grep -rlE '^[[:space:]]*import[[:space:]]+Testing' --include='*.swift' . | wc -l
grep -rlE '^[[:space:]]*import[[:space:]]+XCTest' --include='*.swift' . | wc -l
```

## Tooling and instruction files

```bash
ls -d .swiftlint.yml .swiftformat .swift-format fastlane Makefile Project.swift project.yml Podfile Cartfile .github/workflows ci_scripts CLAUDE.md AGENTS.md .github/copilot-instructions.md .playbook 2>/dev/null
```

## Git

```bash
git status --short
git branch --show-current
git log --oneline -5
```
