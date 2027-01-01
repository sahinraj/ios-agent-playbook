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
grep -rhoE '"?(IPHONEOS|MACOSX|XROS|WATCHOS|TVOS)_DEPLOYMENT_TARGET(\[[^]]*\])*"?[[:space:]]*=[[:space:]]*[^;]+' --include=project.pbxproj --include='*.xcconfig' . | sort | uniq -c
grep -rhoE '"?(SWIFT_VERSION|SWIFT_STRICT_CONCURRENCY|SWIFT_DEFAULT_ACTOR_ISOLATION|SWIFT_APPROACHABLE_CONCURRENCY|SWIFT_UPCOMING_FEATURE_[A-Z0-9_]+)(\[[^]]*\])*"?[[:space:]]*=[[:space:]]*[^;]+' --include=project.pbxproj --include='*.xcconfig' . | sort | uniq -c
```

The count says how many build configurations use each value. A condition in brackets, such as `[sdk=iphoneos*]`, means the value applies only there. Mixed values are a finding: two deployment targets or two Swift versions usually mean targets with different settings, so find out which target you are changing. Unset settings fall back to Xcode defaults. To see the resolved values for one scheme, run `xcodebuild -scheme <Scheme> -showBuildSettings`.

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
grep -rhoE '^[[:space:]]*((@[A-Za-z_]+([(][^)]*[)])?|public|package|internal|fileprivate|private)[[:space:]]+)*import[[:space:]]+[A-Za-z_]+' --include='*.swift' . | awk '{print $NF}' | sort | uniq -c | sort -rn | head -20
```

## Persistence

```bash
grep -rnE '@Model([^A-Za-z]|$)|VersionedSchema|SchemaMigrationPlan|MigrationStage\.|ModelContainer\(|@ModelActor' --include='*.swift' . | grep -vE '^[^:]+:[0-9]+:[[:space:]]*//'
grep -rnE 'cloudKitDatabase|NSPersistentCloudKitContainer|NSPersistentContainer|NSManagedObjectContext' --include='*.swift' . | grep -vE '^[^:]+:[0-9]+:[[:space:]]*//'
find . -name '*.xcdatamodeld' -not -path '*/.build/*'
```

## Concurrency already in the code

```bash
grep -rnE '@unchecked[[:space:]]+Sendable|nonisolated\(unsafe\)|@preconcurrency' --include='*.swift' . | grep -vE '^[^:]+:[0-9]+:[[:space:]]*//'
grep -rnE 'DispatchQueue|DispatchGroup|DispatchSemaphore|OperationQueue|Task\.detached|NSLock|NSRecursiveLock|os_unfair_lock|OSAllocatedUnfairLock' --include='*.swift' . | grep -vE '^[^:]+:[0-9]+:[[:space:]]*//' | cut -d: -f1 | sort -u | wc -l
```

The last `grep` in each command leaves out lines that are only a comment, since text that mentions a pattern is not a use of it. The last command counts files.

## Tests

```bash
grep -rlE '^[[:space:]]*((@[A-Za-z_]+([(][^)]*[)])?|public|package|internal|fileprivate|private)[[:space:]]+)*import[[:space:]]+Testing([[:space:]]|$)' --include='*.swift' . | wc -l
grep -rlE '^[[:space:]]*((@[A-Za-z_]+([(][^)]*[)])?|public|package|internal|fileprivate|private)[[:space:]]+)*import[[:space:]]+XCTest([[:space:]]|$)' --include='*.swift' . | wc -l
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
