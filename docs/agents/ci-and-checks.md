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

