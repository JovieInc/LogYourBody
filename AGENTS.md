# LogYourBody Codebase Guidelines

> **Source of truth**: This document consolidates all AI-assistant rules for LogYourBody (including the former `apps/ios/docs/development/CLAUDE.md` notes and `.windsurf/rules/ios-rules.md`). Update this file whenever process guidance changes so every agent uses a single, canonical reference.

## Repository Overview

LogYourBody is a comprehensive fitness tracking application with native iOS and web applications. The codebase follows a monorepo structure with shared utilities and independent app implementations.

### Directory Structure

```
LogYourBody/
├── apps/
│   ├── ios/           # Native iOS app (SwiftUI, Swift 5.9+)
│   └── web/           # Next.js marketing/legal/API surface
├── agent/             # External eve.dev backend definition for core chat
├── packages/          # Shared packages and libraries
│   ├── design-tokens/ # Shared design tokens
│   ├── product-registry/ # Canonical product identity and endpoints
│   └── shared-lib/    # CI policy / migration guards
├── apps/web/db/       # Canonical Neon migrations
├── .github/           # GitHub Actions workflows and configurations
└── docs/              # Project documentation
```

`agent/` is the external [eve.dev](https://eve.dev/) backend definition for
LogYourBody core chat. It is not Jovie's internally named Eve agent/product,
and the native SwiftUI client does not embed this TypeScript runtime. See
[`docs/architecture/eve-core-chat-migration.md`](docs/architecture/eve-core-chat-migration.md).

### Monorepo Setup

- **Package Manager**: pnpm (NEVER use npm or yarn)
- **Build System**: Turborepo for orchestrating builds, lints, tests, and typechecks
- **Root Scripts**: All common tasks run through root `package.json` scripts that leverage Turborepo

## Project Context

- **Mission**: Help users monitor weight, body composition, and progress photos with HealthKit integration and first-party Neon sync.
- **Platforms**: Native iOS app (SwiftUI, Swift 5.9+) and Next.js web app share Jovie Better Auth (`logyourbody-ios` / `logyourbody-web`).
- **Key Stacks**:
  - **Authentication**: Jovie Better Auth issuer with Sign in with Apple. No Clerk.
  - **Design System**: iOS 26 Liquid Glass with graceful fallbacks.
  - **Data**: Core Data is the device source of truth. Neon via first-party bearer APIs is the cloud data plane. Native never connects to Postgres.
  - **Feature Flags**: Statsig for non-launch/core rollouts and A/B tests. Launch and core work follows contract v2 §1.16 (see [Feature Flags & Safety](#feature-flags--safety-statsig)): ship live or keep the PR a draft.

### Product Scope Guardrails

The canonical product and brand standards are:

- [`docs/product/brand-ethos.md`](docs/product/brand-ethos.md)
- [`docs/product/evidence-and-recommendation-standard.md`](docs/product/evidence-and-recommendation-standard.md)

- Optimize changeable aspects of physical appearance within health, informed consent, user agency, and body-image safety.
- Never assign aesthetic goals from race, phenotype, hair or eye color, height, or another immutable trait.
- Never infer a user's aesthetic preferences solely from sex or gender. Use biological sex only where a validated physiological calculation materially requires it.
- Treat measured values, estimates, population references, and user-selected targets as distinct concepts in code and copy.
- Do not provide prescriptive aesthetic coaching to minors, pregnant/postpartum users, users with known eating-disorder risk, or users pursuing unsafe targets.
- Use scientific literature as the evidence source. Practitioners and creators may interpret research but do not replace it.

- Treat the native paid iOS app as the only default product surface until usage proves otherwise.
- Core product promise: answer "How am I doing?" from weight, body-composition, HealthKit, and progress-photo data with minimal user input.
- Design should follow the Joby/Jovie-style system: dark-only, clean, concise, generous white space, pill-shaped auth controls, neutral surfaces, and Geist-like accent colors only where they communicate metric meaning or state.
- Do not build a web app before the product has at least 1,000 activated iOS users, or 250 paying subscribers plus repeated web-access requests. Web work before then is limited to marketing, legal, support, and billing/account surfaces that unblock iOS.
- Do not build an Apple Watch app unless users explicitly ask for it. Initial Watch scope is read-only basic stats and trend direction.
- Do not build iPad-specific layouts unless there is clear user pull, a measurable kiosk experiment, or enough active iPad usage to justify it. Target future landscape layout: photo left, stats right, timeline along the bottom.
- The product includes an evidence-grounded hypertrophy coach. A deterministic programming engine owns all training prescriptions; the conversation model may explain only engine-returned output and cite the opaque evidence IDs supplied with it. It must not create, calculate, or adjust numeric prescriptions.
- Do not build a food logger or a general-purpose workout tracker. Hypertrophy programming is in scope as an engine-led product capability alongside the body-composition heads-up display.

**Standing rule (contract v2 §1.16):** no feature flags on launch or core work until Linear records a completed golden task by a real external person. Those changes ship live or the PR stays a draft. Details, the LogYourBody term map, and the Tim-ordered kill-switch exemption are in [Feature Flags & Safety](#feature-flags--safety-statsig).

---

## Brain-First Knowledge (gbrain)

`gbrain` is the shared knowledge brain holding prior decisions, bug post-mortems, conventions, and architecture notes for this repo. **Query it before exploring the codebase or making an architectural decision.**

```bash
gbrain search "jovie better auth"          # keyword (tsvector)
gbrain query "what is the timeline scrubber convention?"   # hybrid
```

- **Setup (one-time per machine):** `pnpm setup:gbrain` (or `bash scripts/setup-gbrain.sh`). It resolves the brain's Supabase URL from `GBRAIN_DATABASE_URL` or Doppler (`jovie-web/dev`) and writes `~/.gbrain/config.json`. The connection string is a secret and is never committed.
- **Code-aware search (optional):** run `/sync-gbrain --full` in Claude Code to index this repo, enabling `gbrain code-def` / `code-refs` / `code-callers`. It pins the worktree with `.gbrain-source` (gitignored).
- **Graceful degradation:** if gbrain is unreachable, fall back to normal repo exploration — never block on it.
- **Writeback:** after non-trivial work, write durable findings to GBrain and read the same slug back. A configured memory-sync hook or successful write request alone is not persistence proof. If unavailable, report the exact write/readback gap.

Local worktrees and Codex Cloud use the dependency-only bootstrap in
`scripts/codex-setup.sh`. See [`CODEX.md`](CODEX.md) for lifecycle setup,
runtime pins, hook trust, cleanup, and cloud verification boundaries.

---

## Branching Model

### Production / Trunk Branch

- **`main`** is the single trunk and production branch.
- `main` must **always** be:
  - ✅ Green in CI
  - ✅ Deployable
  - ✅ Reviewed by the required automated controls, with human review only when explicitly required by policy or risk

### Branch Types

**No long-lived `dev` branch exists.** All work happens on short-lived branches off `main`:

- **Features**: `feat/<short-desc>`
  Example: `feat/new-onboarding`
- **Fixes**: `fix/<short-desc>`
  Example: `fix/paywall-crash`
- **Refactors**: `refactor/<area>-<short-desc>`
  Example: `refactor/metrics-layer`
- **Agent Scratch Branches** (if needed): `agent/<agent-name>/<short-desc>`
  Example: `agent/claude/explore-healthkit`

### Rules

1. **Agents and humans NEVER commit directly to `main`.**
2. **All changes flow via PRs into `main`.**
3. **Branches should be small and focused**, optimized for quick review and merge.
4. **Delete branches after merge** to keep the repository clean. GitHub auto-deletes head branches on merge; run `pnpm sync:main` locally to switch back to `main`, fast-forward, and prune the local copies.

---

## Fully Autonomous Development Cycles

> **Rule of Thumb**: Agents ship through the same controls every time. `main` only contains PR-merged, CI-passing, deployable code with evidence in the PR.

### Default Operating Mode

When a user asks for implementation, ship, land, continue, fix CI, or release work, treat it as authorization to close the loop autonomously. Do not stop at a plan, draft, local commit, green local check, or open pull request unless the user explicitly asks for that pause.

The expected cycle is:

1. Make the smallest shippable change that preserves the product goal.
2. Validate locally with scoped commands appropriate to the diff.
3. Open or update the pull request with evidence.
4. Wait for required checks and required deployments.
5. Enqueue or merge through the configured PR path when gates are green.
6. Watch the post-merge `main` workflows and release workflows.
7. Verify the real external surface that matters for the change.
8. Open follow-up PRs for non-blocking issues instead of expanding the landed PR.

### Agents May:

- Work only on non-`main` branches (`feat/*`, `fix/*`, `refactor/*`, `agent/*`).
- Make messy/frequent local commits while working (these will be cleaned up later).
- Attempt to run validation commands before declaring work complete:
  - `pnpm lint`
  - `pnpm typecheck`
  - `pnpm test` or `pnpm test:ci`
- Open draft PRs to share progress.
- Mark PRs ready for review when the implementation and validation evidence are complete.
- Enable auto-merge, enqueue, or merge PRs after required checks, required deployments, merge queue rules, and configured automated review controls pass.
- Trigger release workflows after the merged `main` commit is green and the release checklist evidence is present.
- Open small follow-up PRs for advisory findings, cleanup, coverage expansion, docs, or hardening that are not release blockers.

### Agents Must NOT:

- ❌ Push directly to `main`
- ❌ Bypass required checks, required deployments, branch rulesets, merge queue, or PR requirements
- ❌ Relax security, privacy, payment, auth, or data-loss controls to make a merge pass
- ❌ Hide launch or core work behind a feature flag, or merge it dark. Ship those changes live or keep the PR a draft (contract v2 §1.16).
- ❌ Ship App Store, billing, legal, credential, or customer-data changes without the release evidence required by this file and the relevant checklist
- ❌ Change branch protection, CI configuration, workflow files, or this file unless explicitly requested
- ❌ Relax security or quality gates

### Humans:

- Set product priorities, acceptable risk, legal/compliance constraints, and external account approvals.
- Intervene when an external provider requires account-owner approval, payment, legal attestation, App Review decisions, or credentials Codex cannot access.
- Review high-risk changes when explicitly requested or when repo rulesets require it.

### Autonomous Closeout Loop

When the user asks an agent to ship, land, deploy, or continue an active release goal, the agent should:

1. Refresh the PR, branch, ruleset, CI, deployment, and release-workflow state from GitHub.
2. Fix any still-valid release blockers with the smallest aligned diff.
3. Run the scoped local validation needed for the change and rely on GitHub CI as the merge gate.
4. Push the branch and wait for required checks and required deployments.
5. Enqueue or merge through the configured PR/merge-queue path once gates are green.
6. Watch `main` CI and deployment after merge.
7. Run `pnpm sync:main` to fast-forward local `main`, prune remotes, and delete local branches whose upstream was auto-deleted on merge.
8. Trigger the appropriate release workflow from `main` when the release checklist says to do so.
9. Verify the actual external state: TestFlight/App Store, Vercel, RevenueCat, Neon, Jovie Auth, or other provider state as applicable.
10. Open follow-up PRs for non-blocking issues instead of holding the main PR when the product remains deployable.

Only stop before merge/release when there is a hard external blocker the agent cannot satisfy, such as missing credentials, account-owner approval, App Review rejection, provider outage, merge conflicts that cannot be resolved safely, or an unresolved failing required check.

### Blockers vs Follow-Ups

Block only on deterministic evidence that the PR can break production, customer data, auth, billing, App Store release, signing, migrations, secrets, or required CI. Treat speculative quality concerns, subjective AI review comments, broad refactors, performance ideas without measured regression, and nice-to-have tests as follow-up work.

When a non-blocking issue is worth doing, prefer a focused follow-up PR with its own validation instead of keeping the original PR open. This keeps the merge queue moving while still closing the quality loop.

---

## Plan file size before writing (pre-generation)

Before the first edit, plan the change so every code file stays within the
Company Guards size-500 ratchet that CI runs (500 lines per code file; a
baselined file may not grow). Split large new files into modules, and split
large changes into small sibling PRs. Run `bash scripts/hooks/company-size-local.sh`
before pushing, and push with hooks enabled. This repo has no PR-level
line/file cap like Jovie's PR Size Guard.

## Commits and PRs

### Commit Messages

Use **Conventional Commits** style:

- `feat: add new onboarding flow`
- `fix: resolve paywall crash on iOS 17`
- `refactor: extract metrics layer into service`
- `chore: update dependencies`
- `test: add unit tests for sync manager`

Agents can generate these; humans may edit for clarity before merge.

### Commit Shape

- **For merge into `main`**: Prefer a small number of meaningful commits (1–3 clean commits per PR).
- **For large agent work**: Squash many agent commits into 1–3 clean commits before merge.

### PR Requirements

Every change to `main` must come via a **Pull Request** targeting `main`.

**PRs must**:

1. Be small and focused (single feature/fix/refactor).
2. Pass CI:
   - `js` job from `.github/workflows/ci.yml` (always required)
   - `ios` job if the change affects iOS code (when enabled/required)
3. Pass the active branch rulesets, required deployments, merge queue, and automated review controls. Human review is required only when the ruleset, change risk, or user explicitly requires it.
4. Include a clear description of what changed and why.

### Merge Strategy

- **Prefer "Squash and merge"** for PRs into `main` to keep history clean.
- Agents must use the configured PR merge path and must not bypass PR requirements or required checks.

---

## CI and Required Checks

### Core CI Commands (via pnpm + Turborepo)

Run these from the repository root:

```bash
pnpm install        # Install dependencies
pnpm lint           # Runs: turbo run lint
pnpm typecheck      # Runs: turbo run typecheck
pnpm test           # Runs: turbo run test
pnpm test:ci        # Runs: turbo run test -- --runInBand (for CI)
pnpm build          # Runs: turbo run build
```

For specific apps/packages, use filters:

```bash
pnpm --filter apps/web lint
pnpm --filter @jovieinc/product-registry test
```

### CI Workflows

#### `.github/workflows/ci.yml` (PR Checks)

Runs on **all PRs to `main`**. Required jobs:

- **`js` job** (always required):
  - `pnpm install`
  - `pnpm lint`
  - `pnpm typecheck`
  - `pnpm test:ci`
- **`ios` job** (when relevant/required):
  - iOS-specific tests and builds

**PRs into `main` must pass these checks before merge.**

#### `.github/workflows/deploy.yml` (Deployment)

Runs on **pushes to `main`** (after merge). Jobs:

- **`web` job**:
  - `pnpm install`
  - `pnpm lint`
  - `pnpm typecheck`
  - `pnpm test:ci`
  - `pnpm --filter apps/web build`
  - Deploy to Vercel
- **`ios-beta` job** (optional, usually disabled):
  - iOS beta deployment via Fastlane

### Branch Protection

- **`main` is protected**:
  - ❌ No direct pushes
  - ✅ Required status checks from `ci.yml` must pass before merge
  - ✅ Active rulesets, required deployments, merge queue, and automated review controls must pass
- **Agents must assume**:
  - Any PR that doesn't pass `ci.yml` will be rejected.
  - They cannot and should not relax branch protection unless explicitly asked to update governance.

### Agent Responsibilities

- **Always use `pnpm`**, never `npm` or `yarn`.
- **Rely on root scripts** (`pnpm lint`, `pnpm typecheck`, etc.) instead of inventing new command entrypoints.
- **Keep workflow names and job names stable** once they are referenced by branch protection/rulesets.
- **Do not introduce conflicting script patterns** (e.g., running `eslint` directly instead of via `pnpm lint`).

---

## Canonical Product Registry

`packages/product-registry/src/products/logyourbody.mjs` is the source of truth for product identity, brand messaging, features, entitlements, reference prices, support options, canonical surfaces, and landing-page recipes.

- Web and documentation code import `@jovieinc/product-registry`.
- iOS uses `GeneratedProductRegistry.swift`, produced by `pnpm product:generate`.
- Never hand-edit generated registry outputs.
- Never hard-code canonical contacts, RevenueCat entitlement/product IDs, or unsupported social-proof claims in product code.
- Run `pnpm product:check` after registry or public-copy changes.
- For cross-repo reuse, publish/extract a versioned Jovie-owned package. Do not use local symlinks or copy the registry into another repository.

See `docs/architecture/shared-product-platform.md` for the architecture and extraction path.

## Feature Flags & Safety (Statsig)

### No flags on launch or core work (company contract v2 §1.16)

Until Linear records at least one completed golden task by a real external person (paid or free; not Tim, the team, test accounts, or agents; finished end to end, not just started), launch and core changes ship live: no default-off, percentage, or allowlist flags, and no merged-but-dark code. If a change is not safe to ship live, it does not merge; it stays a draft until it is. Any runtime toggle that hides launch or core behavior counts as a flag, whatever it is named (Statsig gate, environment variable, allowlist, or otherwise).

**Launch/core in this repo** uses the names already defined in these docs:

| Company term | LogYourBody equivalent |
| --- | --- |
| Signup | Sign in with Apple / "continue with Apple" ([GOLDEN_PATH.md](docs/GOLDEN_PATH.md) stage 2, Sign in) |
| Onboarding | First-run and profile completion (name + DOB + height + gender; "authed + onboarded + complete profile") |
| The golden path | The six stages in [GOLDEN_PATH.md](docs/GOLDEN_PATH.md): Launch, Sign in, Subscribe, Log weight, See it, It survives |
| Pricing / billing / checkout | Subscribe stage, the RevenueCat `Premium` entitlement, and the paywall |
| Homepage and launch surfaces | The Home canvas (photo timeline HUD / body through time), the pinned paid surface, and the web marketing, legal, and billing surfaces that unblock iOS |
| Launch dependencies | Anything those stages depend on, including Jovie Better Auth, Core Data persistence, and sync |
| Public profiles | Not a named LogYourBody product surface in these docs today; the company term still applies if one is added |

Non-core internal tooling and non-launch accelerants (for example hypertrophy-coach experiments, voice, or training MCP) may still use flags. For launch and core work, this rule overrides every "default-off flag" or "gate every user-visible change" line elsewhere in this file and in adjacent repo docs, including the Agent Build Rules in [docs/product-development-roadmap.md](docs/product-development-roadmap.md).

**Exempt:** incident kill switches Tim explicitly ordered. Those default ON and exist only to roll back, never to hide unshipped work.

Existing launch or core flags should be inventoried into Linear and removed (shipped on or deleted) through normal autonomous landing. This docs change does not flip product flags.

Company canon remains `JovieInc/ci canon/COMPANY.md` (this file is the repo delta). Keep the required pointer line at the bottom of this file. The LogYourBody term map and the conflicting-rule fixes in this delta stay here even if the shared canon later restates §1.16.

### When flags are still used (non-core work)

Statsig remains the feature-flag vendor for non-core work, accessed only through Platform Ports (see Vendor Adapter Rule below).

### Gate Naming Examples (non-core)

- `hypertrophy_coach_voice_v1`
- `training_optimizer_experiment`
- `strict_reminders`

Do not add default-off, percentage, or allowlist gates named for launch or core surfaces such as `new_onboarding_v2`, `new_dashboard_v2`, or other Golden Path / Home / paywall / sign-in toggles.

### Pattern for non-core changes

1. **Implement new non-core logic behind a Statsig gate.**
2. **Default gate OFF** for production users.
3. **Internal testing**: Enable for staff/test users via Statsig console.
4. **Gradual rollout**: 1% → 10% → 50% → 100%, controlled outside code.

### Agent Rules

- ✅ Ship launch and core changes live, or keep the PR a draft until they are safe to ship live.
- ✅ Respect existing gates. Do not silently bypass them.
- ✅ Add new gates only for non-core behavior, or for a Tim-ordered incident kill switch (default ON, rollback-only).
- ❌ Never hide launch or core behavior behind a default-off, percentage, or allowlist flag, and never merge it dark.
- ❌ Never hard-code a Tim-ordered kill switch to the unsafe side.
- Existing launch or core flags are removed by inventorying them in Linear and shipping them on or deleting them through a normal PR, not by bypassing the gate in place.

**Example** (launch/core — ships live or stays a draft):

```typescript
// Good: new onboarding ships live
return <NewOnboardingFlow />;

// Bad: launch/core work hidden behind a flag
if (statsig.checkGate('new_onboarding_v2')) {
  return <NewOnboardingFlow />;
}
return <LegacyOnboardingFlow />;
```

**Example** (non-core work may still be gated):

```typescript
if (statsig.checkGate('hypertrophy_coach_voice_v1')) {
  return <VoiceCoach />;
}
```

---

## Monorepo + pnpm/Turbo Expectations

### Package Manager

- **Always use `pnpm`**, never `npm` or `yarn`.
- Check `pnpm-lock.yaml` into git, not `package-lock.json` or `yarn.lock`.

### Monorepo Commands

From the **repository root**:

```bash
pnpm install        # Install all dependencies
pnpm lint           # Lint all packages
pnpm typecheck      # Type-check all packages
pnpm test           # Run all tests
pnpm test:ci        # Run all tests in CI mode
pnpm build          # Build all packages/apps
```

For **specific apps/packages**, use filters:

```bash
pnpm --filter apps/web lint
pnpm --filter apps/web build
pnpm --filter @jovieinc/product-registry test
pnpm --filter @jovieinc/product-registry test
```

### Do Not Introduce

- ❌ New package managers (npm, yarn, bun, etc.)
- ❌ Conflicting script patterns (e.g., running `eslint` or `tsc` directly instead of via `pnpm lint` or `pnpm typecheck`)
- ❌ Workspace-level scripts that bypass Turborepo caching

### Align with Existing Scripts

Agents must align with existing scripts instead of inventing new command entrypoints for common tasks. If a script doesn't exist, propose adding it to the root `package.json` rather than running tools directly.

---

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

## Working with the Web App

### Key Directories

- `apps/web/` - Next.js application
  - `app/` - App router pages and layouts
  - `components/` - React components
  - `lib/` - Utilities and shared logic
  - `public/` - Static assets

### Validation Commands

**Always run from the repository root** using Turborepo scripts:

```bash
pnpm install            # Install all dependencies
pnpm lint               # Lint all packages including web
pnpm typecheck          # Type-check all packages including web
pnpm test               # Run all tests including web
pnpm test:ci            # Run all tests in CI mode
pnpm build              # Build all packages/apps
```

To run commands for **web app only**, use filters:

```bash
pnpm --filter apps/web lint
pnpm --filter apps/web typecheck
pnpm --filter apps/web test
pnpm --filter apps/web build
```

## Code Style Guidelines

### Swift (iOS)

- Follow Apple's Swift API Design Guidelines
- Use SwiftUI for all new UI code
- Prefer value types (structs) over reference types (classes)
- Use `@MainActor` for UI-related code
- Follow existing patterns in the codebase
- Use meaningful variable and function names
- Add comments only when the code isn't self-explanatory
- Keep each screen/view/controller focused on a single responsibility. If a screen contains distinct sections, repeated patterns, or section-specific state/logic, split it into subviews/components and move non-UI logic into a ViewModel. Use line counts only as guardrails: aim for ≤500 lines per view/controller and ≤40 lines per function; refactor into named components when exceeding those limits. Always reuse existing components instead of re-implementing near-identical UI.
- Typography: stick to SF Pro / system fonts (or Inter where specified) for a confident, neutral tone.
- Color palette: blacks, whites, and neutral grays with subtle accent colors reserved for UX cues (progress indicators, toggles, CTA states).
- Backgrounds: true or near-black Liquid Glass surfaces; ensure text respects AA contrast in light and dark modes.
- Copywriting: concise, Apple-style language—capitalize sparingly and avoid filler text.
- Accessibility: test against Dynamic Type, avoid low-contrast combinations, and never rely on color alone for meaning.

### TypeScript/React (Web)

- Use TypeScript strict mode
- Prefer functional components with hooks
- Use Tailwind CSS for styling
- Follow Next.js App Router conventions
- Handle loading and error states properly
- Use React Server Components where appropriate

## Design System

### iOS Design Guidelines

- Follow iOS 26 Liquid Glass design system
- Use system colors and materials
- Ensure proper dark mode support
- Maintain 60fps scrolling performance
- Support Dynamic Type for accessibility
- Test on both iPhone and iPad
- See the Swift guidelines above for typography, color, copywriting, and accessibility guardrails that were previously maintained in `CLAUDE.md`.

### Web Design Guidelines

- Mobile-first responsive design
- Use the established color palette
- Maintain consistency with iOS app
- Ensure WCAG AA accessibility compliance
- Optimize for Core Web Vitals

## Authentication & Data

### Authentication Flow

- iOS: Jovie Better Auth OAuth PKCE (`logyourbody-ios`) with Sign in with Apple
- Web: Jovie Better Auth OAuth PKCE (`logyourbody-web`) with Sign in with Apple
- Both platforms share the same Jovie user (`sub`)

### Data Persistence

- iOS: Core Data is the device source of truth
- Cloud: Neon via first-party bearer APIs (native never talks to Postgres)

## Testing

### Test Coverage Requirements

- iOS: 70% whole-app line coverage is a long-term target. Enforce nonregression
  against the committed [native coverage baselines](scripts/ios/native-coverage-baseline.json)
  for the same real CI selector; do not mix Unit-tier and launch-quality results.
- Native shipping requires meaningful regression and failure-path tests for changed
  behavior, named passing cases for changed risky paths, and current exact-head
  execution and coverage from the repository's real native runner.
- Missing, skipped, stale or unavailable relevant native evidence remains unverified.
  A global percentage or module-import test does not replace behavior proof.
- Preserve the existing required function-coverage, UI, Golden Path and eval gates.
  Baselines may only rise with verified same-selector native receipts; removing
  retained app source from a report or lowering a floor is not an allowed update.
- Web: 80% code coverage is aspirational; CI runs the test suite but does not enforce this threshold
- All new features must include tests

### Running Tests

From the repository root:

```bash
pnpm test           # Run all tests
pnpm test:ci        # Run all tests in CI mode (sequential, for CI environments)
```

For specific apps/packages:

```bash
pnpm --filter apps/web test
pnpm --filter @jovieinc/product-registry test
```

For iOS tests, see "Working with the iOS App" section above.

## Migration Notes

### Current Migrations

1. **iOS Code Signing**: Moving to Fastlane Match for certificate management
2. **CI Performance**: CI jobs use macOS-15 runners; certificate regeneration remains on macOS-14 pending LYB-65
3. **Design System**: Updating to iOS 26 Liquid Glass design patterns

---

## Working with AI Agents

### Mechanize corrections in the same PR (LYB-208)

For every LYB correction, record its source and classification in
`packages/shared-lib/corrections.json`. On the first receipt, cloud agents must
implement a codebase fix or deterministic lint/test/CI guard when that level is
feasible, wire it into the existing required check, and prove a regression fails
without the change and passes with it. Do not wait for a repeated correction.
Prose/human-only corrections require the explicit rationale enforced by coverage CI.

If a new guard finds existing violations, warn on a reviewed baseline and fail
new violations immediately. Baselines may only shrink against the exact Git base;
remove resolved findings in the same PR. Use the executable guard contract in
[`docs/engineering/correction-mechanization.md`](docs/engineering/correction-mechanization.md).
Never downgrade an existing hard gate to warnings. Keep mechanization PRs ready
for the existing automatic merge queue once required checks pass. A harness that
owns push/PR operations retains that ownership; do not create a second shipper.

### Context Files

- Reference this `agents.md` for _all_ AI-assistant guidance. Other docs (e.g., `CLAUDE.md`, `.windsurf/rules/ios-rules.md`) now simply point back here.
- Update this file whenever process guidance changes.

### Best Practices

1. **Exploration**: Use grep/glob tools to understand code structure before making changes.
2. **Validation**: Always run `pnpm lint`, `pnpm typecheck`, and `pnpm test` before declaring work complete.
3. **Documentation**: Update relevant documentation when changing APIs.
4. **PRs**: Include test results and coverage in PR descriptions.
5. **Branch naming**: Follow the branching conventions (`feat/*`, `fix/*`, `refactor/*`, `agent/*`).
6. **Commit messages**: Use Conventional Commits style.
7. **Feature flags**: For launch or core work, ship live or keep the PR a draft (§1.16). Gate only non-core risky changes with Statsig.

### Common Tasks

- **Adding a new feature**:
  1. Create a branch: `feat/<short-desc>` off `main`.
  2. Start by understanding existing patterns in similar features.
  3. If the change is launch or core work, ship it live or keep the PR a draft (§1.16). Otherwise, implement behind a Statsig gate if it is user-visible or risky.
  4. Run `pnpm lint`, `pnpm typecheck`, `pnpm test` before pushing.
  5. Open a PR targeting `main`.
  6. Land through the configured PR/merge-queue path once required checks and deployments pass.

- **Fixing bugs**:
  1. Create a branch: `fix/<short-desc>` off `main`.
  2. Reproduce the issue first, add a failing test, then fix.
  3. Run `pnpm lint`, `pnpm typecheck`, `pnpm test` before pushing.
  4. Open a PR targeting `main`.
  5. Land through the configured PR/merge-queue path once required checks and deployments pass.

- **Refactoring**:
  1. Create a branch: `refactor/<area>-<short-desc>` off `main`.
  2. Ensure tests pass before and after, refactor in small steps.
  3. Run `pnpm lint`, `pnpm typecheck`, `pnpm test` before pushing.
  4. Open a PR targeting `main`.
  5. Land through the configured PR/merge-queue path once required checks and deployments pass.

- **Performance**:
  1. Profile before optimizing, focus on user-perceived performance.
  2. Add performance tests/benchmarks if applicable.
  3. Follow the same branch/PR flow as above.

### Swift Missing-File Rule

If the compiler reports that a referenced Swift file or type cannot be found, assume the reference is correct and the project setup needs to be updated. Follow these steps in order:

1. Ask the user to create the missing file and provide its complete contents.
2. If the file already exists, instruct the user to add it to the correct Xcode target/group.
3. As a last resort, resolve import, module, or path configuration issues.

Never “fix” this by swapping to legacy classes (for example `DashboardOld.swift`), commenting out the new feature, or reverting without explicit user approval. If you genuinely believe reverting is the only option, ask the user first.

## Change Management Discipline (formerly `.windsurf/rules/ios-rules.md`)

- Treat the current project files, build settings, and dependency graph as the single source of truth; never resurrect deleted code or alternate implementations without explicit direction.
- Before creating a new file/module/component, verify that an equivalent does not already exist. Prefer incremental updates over parallel versions, and ensure new code is fully wired into the runtime flow (routes, DI, targets, etc.).
- Keep a single active implementation per feature. If you replace a screen or service, update every call site and clearly mark any deprecated code so it is unused.
- Respect task scope: when asked to adjust a label/metric/endpoint, change only what is required to fulfill that request. Avoid opportunistic refactors or renames unless mandatory for the fix.
- Favor minimal diffs. Touch the fewest files/lines necessary and avoid unrelated formatting churn. Document in explanations which files changed, how they are used, and whether any previous files became obsolete.
- On Xcode projects, honor target membership: ensure new files are added to the correct targets, avoid reintroducing files that the project no longer references, and never leave “floating” alternative implementations disconnected from the app.

## Vendor Adapter Rule (Platform Boundary)

NEVER call third-party vendor SDKs/APIs directly from product/domain/UI code.
All external services (feature flags, analytics, email/notifications, payments, auth, logging, etc.) MUST be accessed only through our internal Platform Ports (protocol/interface) with vendor-specific Adapters.

### Requirements

- Product/Domain/UI layers import only Platform modules (ports + types).
- Vendor SDK imports are allowed only inside adapters.
- Ports define stable app-level IDs/schemas (event names, flag keys, template IDs).
- Swapping vendors must require changes only in adapters + DI wiring, not call sites.
- New vendor integration = add adapter, do not add new direct calls.

### Example

- ✅ `Analytics.track(AppEvent.signup_completed)`
- ❌ `posthog.capture("signup_completed")` in product code

## Security Considerations

### Secrets Management

Doppler remains the secrets manager. Operating rules are in [docs/engineering/secrets-policy.md](docs/engineering/secrets-policy.md) ([LYB-95](https://linear.app/jovie/issue/LYB-95)).

- Never commit secrets or API keys, and never print secret values.
- Use `.xcconfig` files for iOS configuration (not in git).
- Use environment variables for web configuration.
- Add new secrets directly to GitHub Actions and Vercel. Grok Bot performs the add after Tim supplies the value through a secure input.
- Leave Doppler sync changes and Doppler billing to Tim.
- Keep existing Doppler reads, including gbrain setup against `jovie-web/dev`.

### Code Security

- Validate all user inputs
- Use parameterized queries for database operations
- Follow OWASP guidelines for web security
- Enable all iOS security features (ATS, code signing, etc.)

## Getting Help

### Resources

- iOS: Apple Developer Documentation, SwiftUI tutorials
- Web: Next.js docs, React docs, Tailwind CSS docs
- Both: Neon docs, Jovie Better Auth docs

### Debugging

- iOS: Use Xcode debugger and Instruments
- Web: Chrome DevTools, React Developer Tools
- Both: Check first-party API and Neon logs for backend issues

### Performance

- iOS: Profile with Instruments, optimize Core Data queries
- Web: Use Lighthouse, optimize bundle size
- Both: Monitor Neon query performance

---

## Quick Reference for Agents

### Critical Rules (NEVER VIOLATE)

1. ❌ **NEVER push directly to `main`**
2. ❌ **NEVER bypass PRs, required checks, required deployments, branch rulesets, or merge queue**
3. ❌ **NEVER use npm or yarn** (always use `pnpm`)
4. ❌ **NEVER hide launch or core work behind a flag**, and never silently bypass an existing gate
5. ❌ **NEVER change branch protection or CI configuration** without explicit request
6. ❌ **NEVER relax security or quality gates**

### Always Do

1. ✅ Work on short-lived branches off `main` (`feat/*`, `fix/*`, `refactor/*`, `agent/*`)
2. ✅ Run `pnpm lint`, `pnpm typecheck`, `pnpm test` before declaring work complete
3. ✅ Use Conventional Commits style (`feat:`, `fix:`, `refactor:`, etc.)
4. ✅ Ship launch or core changes live or keep the PR a draft; gate only non-core risky changes with Statsig
5. ✅ Open PRs targeting `main` and land them through the configured autonomous PR/merge-queue path when gates are green
6. ✅ Keep PRs small and focused
7. ✅ Use root-level `pnpm` scripts that leverage Turborepo
8. ✅ Respect existing code patterns and architecture

### Workflow Summary

```
1. Create branch: feat/<short-desc> (or fix/*, refactor/*, agent/*)
2. Make changes (commit frequently)
3. Run validation: pnpm lint && pnpm typecheck && pnpm test
4. Push to branch
5. Open PR targeting main
6. Wait for required checks, required deployments, automated review controls, and merge queue readiness
7. Agent enqueues/merges through the configured PR path when gates are green, unless a human-only external approval is required
```

### Package Manager Commands

```bash
# From repository root (always):
pnpm install            # Install dependencies
pnpm lint               # Lint all packages
pnpm typecheck          # Type-check all packages
pnpm test               # Run all tests
pnpm test:ci            # Run all tests in CI mode
pnpm build              # Build all packages/apps

# For specific apps/packages:
pnpm --filter apps/web lint
pnpm --filter @jovieinc/product-registry test
```

### CI/CD Workflows

- **`.github/workflows/ci.yml`**: Runs on PRs to `main` (required checks: `js` job, optional `ios` job)
- **`.github/workflows/deploy.yml`**: Runs on pushes to `main` (deploys web app to Vercel, optional iOS beta)

### Branch Protection

- `main` is protected: no direct pushes, PRs required, CI must pass, active rulesets and merge queue required

---

Remember: When in doubt, follow the existing patterns in the codebase. Consistency is more important than perfection.

**Agents ship through gates. `main` only contains PR-merged, CI-passing, deployable code with release evidence.**

## Repository documentation

See [source parity](docs/DOCUMENTATION.md) and the generated
[source map](docs/REPOSITORY_SOURCES.md). Shared policy is pinned; local
manifest, build, test and release instructions remain owned by this repository.

<!-- BEGIN:turborepo-agent-rules -->

# This is NOT the Turborepo you know

Turborepo configuration, task behavior, and CLI commands can vary between installed versions and may differ from your training data. Resolve the `turbo` package from this file's directory or relevant workspace; in monorepos, it may not be visible from the repository root. For example, run `node -p "require.resolve('turbo/package.json')"` from a workspace that depends on `turbo`.

Read `docs/README.md` inside that installed package first, then read the relevant pages from its `docs/` directory before changing Turborepo configuration or commands. Heed deprecation notices. These bundled docs match the installed package version and are available without network access.

This block is written and re-added by `turbo` before repository-scoped commands when an AI agent is detected. In the Turborepo source repository, its template is defined in `crates/turborepo-cli/src/cli/agent_guidance.rs`. Removing the managed block while updates are enabled means a later qualifying invocation will add it again. Set `"agentGuidance": false` in the root `turbo.json` or `turbo.jsonc` to opt out; this does not remove an existing block. Keep the block committed with your work to avoid an uncommitted change on the next agent invocation.
<!-- END:turborepo-agent-rules -->

Company canon: JovieInc/ci canon/COMPANY.md (applies in full; this file is the repo delta).
