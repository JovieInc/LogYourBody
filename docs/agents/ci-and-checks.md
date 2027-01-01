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

Runs on **all PRs to `main`**. Required aggregate: **`CI Summary`** (stable name for branch protection).

JavaScript lanes (when web inputs change) split for parallel critical path versus merge-queue depth ([LYB-INV-CI-001](https://linear.app/jovie/issue/JOV-16988)):

| Lane                            | Events                      | Work                                                        |
| ------------------------------- | --------------------------- | ----------------------------------------------------------- |
| `JavaScript Lint & Typecheck`   | PR, merge group, main push  | lint, typecheck, registry guards                            |
| `JavaScript Tests (N/3)`        | PR, merge group, main push  | Vitest/Jest shards (`scripts/ci/run-js-test-shard.mjs`)     |
| `JavaScript Postgres Contracts` | merge group, main push only | disposable PostgreSQL16 contract scripts                    |
| `JavaScript Eve Smoke`          | merge group only            | `pnpm eve:build` + `pnpm eve:smoke`                         |
| `JavaScript/TypeScript`         | all web events              | aggregate gate (`.github/scripts/assert-javascript-ci.mjs`) |

Do **not** raise job timeouts or heap sizes to mask slow suites; fix topology (shard, defer, cache). Vitest worker caps live in `scripts/lib/ci-vitest-workers.mjs`.

Ask provider quota (LYB-INV-CHAT-001): `scripts/invariants/chat-provider-quota.mjs` fails if the chat adapter re-enables SDK retries, Ask copy promises recovery in minutes, or Sentry collapses quota into an undifferentiated `LYB_CHAT_STREAM provider_error`.

**`nightly-tests.yml`** runs Playwright launch-funnel projects (route-mocked APIs) on schedule; it is not PR-blocking.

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

## Positive monitor → Linear invariant

Scheduled health checks, synthetic probes, and remediation intakes must **dedupe** production signals before Linear intake. File or reopen **one** issue per stable fingerprint with a `remediation:<fingerprint>` label; never open a new issue per probe retry, per-check flake, or rate-limit backoff.

When the Linear API is rate-limited, defer visibly (`unknown`, not healthy) and retry on the next schedule; do not resolve the underlying incident or claim the monitored surface is green.

Before adding a monitor that files to Linear, fix aggregation at the source (batch failures, fingerprint idempotency) and add the invariant or test that would have caught one-off noise ([JOV-16988](https://linear.app/jovie/issue/JOV-16988)).

Public LogYourBody host contracts:

- **LYB-INV-WEB-001** (`scripts/invariants/lyb-canonical-host.mjs`): ordinary apex traffic permanently redirects to `www` with path and query intact; a self-`Location` is a defect; `/.well-known/apple-app-site-association` is not host-redirected.
- **LYB-INV-WEB-002** (`scripts/invariants/lyb-uptime-probe.mjs`): `.github/workflows/lyb-386-uptime-probe.yml` is the Symphony-routed install of `symphony-route/lyb-386-uptime-probe.workflow.yml`, checks both hostnames, and upserts one Linear issue per hostname + failure class. Live paging uses Tim's fail-loud path (Summer founder alert: factory dashboard, Ovie push, urgent SMS for prod-down classes); no Slack. Enable with `LYB_UPTIME_PROBE_ENABLED=true` after `SUMMER_CUSTOMER_VOICE_SIGNATURE_SECRET` and `VERCEL_OIDC_TOKEN` are wired. That same flag skips the legacy `remediation-signal.yml` schedule/manual HTTP path so a www 503 cannot open both a hostname/class incident and `remediation:synthetic-monitoring`; CI and Deploy remediation signals stay.

---
