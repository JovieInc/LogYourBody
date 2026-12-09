## Platform-Specific Guidelines

The sections below provide platform-specific details for iOS and web development. Always follow the general workflow rules above (branching, PRs, CI, feature flags) regardless of platform.

## Working with the iOS App

### Swift Data Architecture (enforced)

LogYourBody follows the company Swift ADR (JovieInc/Jovie `docs/architecture/swift-architecture-adr-2026-10-29.md`):

- **The main actor only assigns finished values.** Core Data fetches and saves, JSON, file I/O, image decode and derived data (sort, filter, interpolate, chart prep) run off it.
  - Never compute from a whole collection in `body`, or in a computed property that `body` reads. Compute once per data change, or memoize on a content fingerprint, as `MetricsInterpolationService` does.
  - Every production App Hanging event in October 2026 was this pattern.
- **Core Data:** `viewContext` serves small UI-bound reads only. Dashboard and history fetches and all writes use background contexts.
- **Observation:** new stores use `@MainActor @Observable`. Do not add new `ObservableObject`, `@Published` or `@EnvironmentObject`.
- **Mutations:** replace one item by id. Do not reassign whole arrays for one value. Use push over polling.

For dashboard/history changes, test the first build on a worker as well as warm
scrub lookups. Confirm corrected history and account resets cannot publish an old
build. To close an App Hanging signal, replay cold launch, foreground and history
scrubbing with a large history on a physical device, then check Sentry for the
exact replayed build. An empty query before that build is exercised does not verify the fix.

The `scripts/ios/swift-arch/guard.mjs` ratchet (CI: iOS Static Audits) fails on any new violation, and on a stale-high baseline. After you fix debt, run `node scripts/ios/swift-arch/guard.mjs --write-baseline` in the same PR. Never raise the baseline by hand. The guard is vendored from JovieInc/Jovie `scripts/swift-arch/`; change it there first.

### Key Directories

- `apps/ios/LogYourBody/` - Main iOS application code
  - `Views/` - SwiftUI views and UI components
  - `Models/` - Data models and Core Data entities
  - `Services/` - Business logic and API services
  - `Managers/` - Singleton managers (Auth, Sync, CoreData, etc.)
  - `Utils/` - Utility functions and extensions
  - `Resources/` - Assets, fonts, and static resources

### Important Files

- `LogYourBody.xcodeproj` - Xcode project file
- `LogYourBody/Config.xcconfig` - App configuration (not in git)
- `CLAUDE.md` - Legacy iOS-specific AI assistant context (all guidance now mirrored here)

### Validation Commands

When making iOS changes, run these commands from `apps/ios/`:

```bash
# Lint Swift code
swiftlint lint --strict

# Build for testing
xcodebuild -project LogYourBody.xcodeproj \
  -scheme LogYourBody \
  -destination 'platform=iOS Simulator,name=iPhone 16' \
  build-for-testing

# Run tests
xcodebuild -project LogYourBody.xcodeproj \
  -scheme LogYourBody \
  -destination 'platform=iOS Simulator,name=iPhone 16' \
  test
```
