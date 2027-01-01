# GitHub Actions Workflows

This directory supports fast trunk-based shipping. Required checks should prove a pull request can land; slower or judgment-heavy work should run as advisory automation or post-merge release validation.

## Required PR Gate

### `ci.yml`

Primary pull request workflow for `main`.

- Pull requests target `main`; `preview`, `production`, and `dev` are not active development branches. Pull requests and merge groups targeting `production` also run so the active "Production" ruleset's required `CI Summary` check cannot deadlock.
- `Detect Changes`: path filter for web/package and iOS changes (`.github/scripts/detect-changes.sh`, tested by `detect-changes.test.mjs`). A merge group diffs against its own base (the previous group's head), so a web-only group never inherits a queued iOS PR; iOS runs only when a file the iOS jobs read changed, and an unknown diff selects everything. Also audits the live repository branch rulesets (`verify-ruleset-targets.mjs`) so quoted or missing ref targets cannot silently unprotect `main`/`production`. On every pull request, merge group, and main push it runs `python3 scripts/repository_docs.py` with no `continue-on-error`, so a stale `docs/REPOSITORY_SOURCES.md` fails CI Summary. The shadow workflow remains the nonblocking coverage qualification and is not weakened.
- JavaScript lanes (aggregate required check remains `JavaScript/TypeScript` via `CI Summary`): when web, package, or CI harness files change, parallel jobs run lint/typecheck, three Vitest/Jest shards, merge-queue Postgres contracts, and merge-queue Eve smoke (`scripts/ci/run-js-test-shard.mjs`). Pull requests skip Postgres/Eve; nightly `nightly-tests.yml` runs Playwright launch-funnel with route mocks. Topology invariant: `scripts/invariants/ci-test-topology.mjs` (LYB-INV-CI-001).
- `iOS` (Unit) and `iOS Launch Quality Gate`: each runs once, where it still gates the merge. Launch Quality runs on the PR head once the PR is ready for review (drafts defer it; `ready_for_review` reruns CI). Unit runs in the merge group, on the exact tree that lands; the group also runs Launch Quality when the entry's PR head has no passing Launch Quality run (e.g. entries enqueued before this split). While the `post-merge-lq-red` issue is open (see `ios-post-merge-quality.yml`), iOS merge groups run Launch Quality too, and an unknown hold state counts as held. A web-only change runs neither.
- On a hosted PR run that selects Launch Quality, CI reuses native results only for the exact fingerprint declared in [`.github/scripts/launch-quality-inputs.py`](../scripts/launch-quality-inputs.py): tracked iOS source/project files, audit and setup code, the coverage comparison baseline, and the actual Xcode/macOS/simulator inventory. The receipt must come from a completed native audit in the same PR or the trusted weekly main canary; a reused result never publishes a new receipt. If discovery fails or the latest canary is missing, red, or older than eight days, CI runs the audit. The weekly canary always runs the full native audit, even on an identical tree. Merge-group, post-merge, and manual qualification routing and gates are unchanged. When adding new audit inputs, update the declaration, change classifier and contract tests together.
- `Release signing provisioned`: runs when `apps/ios/fastlane/`, a `project.pbxproj`, or an entitlements file changes. It reads App Store Connect and fails unless every bundle ID the readonly release lane requests is registered, has an active App Store profile, and that profile covers the target entitlements. `CI Summary` requires success for those pulls. A fork pull request has no credentials, finishes neutral, and is not a pass. Runbook: `docs/engineering/signing-expiry.md`.
- `CI Summary`: aggregate required status. Branch protection should depend on this stable aggregate name rather than individual implementation jobs.

`CI Summary` is the normal hard merge gate. Keep it deterministic and fast enough for agent throughput.

## `ios-post-merge-quality.yml`

Launch Quality for `main` after merge, on the latest SHA only (`cancel-in-progress`). It checks iOS inputs changed since the newest SHA this workflow verified (`detect-changes.sh` with that base), so a run cancelled by a newer push is still covered. That supersede skips Report, so the check stays neutral; a manual cancel of the newest commit still fails Report. A failure is retried once. A second failure opens or updates the `post-merge-lq-red` issue (`.github/scripts/post-merge-quality-report.sh`, tested by `post-merge-quality.test.mjs`), and the next passing SHA closes it. There is no auto-revert: Launch Quality failed in 15% of merge groups over 2026-10-06..13, nearly all timeouts and recurring flakes.

A cancelled first attempt with a skipped retry leaves Report green only when the live `main` ref differs from the run's SHA. It leaves the hold issue untouched; the cancelled quality job keeps the workflow cancelled, so the SHA is not selected as a verified base. Cancellation at the current main tip, an unreadable or malformed main ref, and any failure without a passing retry still fail closed.

## Merge Queue Auto-Land

`main` uses GitHub's native merge queue (ruleset "Main - Protect", `ALLGREEN`, `MERGE`, required check `CI Summary`, 60-minute check timeout). Two secret-boundaried workflows make landing hands-off:

1. **`native-merge-queue.yml` — enrollment.** After `CI` completes on a same-repo, non-draft PR (or when a draft is marked ready), it enqueues the PR at its exact green head with `enqueuePullRequest`. An explicit `hold` label blocks admission; missing or malformed label evidence also blocks it. The existing token re-enrollment step re-reads the current PR and its hold immediately before queue mutations. Other labels do not authorize or certify admission. When the queue drops a PR (`dequeued`) whose head is unchanged and green, it re-enqueues it if the removal was a check timeout or the head's first failed merge group; a second failed group at one head is a poison and stays out for the lanes repair owner, and manual or merge-conflict removals are left alone. A changes-requested or missing-approval `UNPROCESSABLE` refusal is `NOT_ELIGIBLE` (`::notice`, exit 0). Known merge-conflict or not-mergeable `UNPROCESSABLE` refusals (including combinations with review blockers) record `NOT_MERGEABLE` in a notice and job summary with the CI head and GitHub details, leaving rebase or repair to the PR's lane. Draft, permission, unexpected, and mixed responses containing any unknown error still fail the job. It runs in the pull-request-triggered context, so it must never checkout code or receive secrets (`.github/scripts/verify-merge-queue-policy.mjs` enforces this). The enrollment script is inline; this workflow does not call a helper.
2. **`merge-queue-token-enrollment.yml` — token re-enqueue.** GitHub creates no workflow runs for events caused by `GITHUB_TOKEN`, and the queue only honours checks from the `merge_group` event's own run, so a bot-owned entry never gets merge-group CI and times out. After enrollment completes (`workflow_run`), this job dequeues bot-owned entries and re-enqueues them with the machine-user secret `MERGE_QUEUE_TOKEN` after re-proving `CI Summary` on the exact head. It never checks out code and never runs on pull-request events; without the secret it is a no-op.

`ALLGREEN` batches every queued entry, so one bot-owned entry blocks the batch. Manual recovery while the secret is absent: `gh pr merge <n> --merge --auto` with a user token (a user-token enqueue starts merge-group CI natively); a stuck entry can be removed with the `dequeuePullRequest` mutation first. While the secret is absent the Jovie lanes LYB binding does this automatically: it re-enqueues green bot-owned entries and dropped green PRs with its user token.

## Advisory Automation

### `codeowners-check.yml`

CODEOWNERS drift check on pushes to main that change a CODEOWNERS file, and on manual dispatch. Upserts JOV-7549 (`remediation:codeowners-drift`) with a comment for this repository when the file is missing or an owner is invalid. Live filing requires repository variable `REMEDIATION_TRIGGERS_ENABLED` to be `true` and `LINEAR_API_KEY`. Otherwise the job dry-runs.

### `advisory-ai-review.yml`

Non-blocking internal AI review for pull requests after the `CI` workflow completes.

- Uses OpenRouter through `.github/scripts/advisory-ai-review.mjs`.
- Posts a sticky PR comment named `Advisory / AI Review`.
- Defaults to `openrouter/free` unless repository variables override the model/router.
- Skips sensitive path diffs by default.
- Never checks out untrusted pull request code in a privileged context.
- Must not be added as a required status check.

Useful repository variables:

| Variable                              | Purpose                                                               |
| ------------------------------------- | --------------------------------------------------------------------- |
| `OPENROUTER_REVIEW_MODELS`            | Comma-separated fallback model/router list.                           |
| `OPENROUTER_REVIEW_MODEL`             | Single model/router fallback; defaults to `openrouter/free`.          |
| `OPENROUTER_PROVIDER_DATA_COLLECTION` | Provider policy; defaults to `deny`.                                  |
| `AI_REVIEW_MAX_DIFF_CHARS`            | Maximum diff sent to the model; defaults to `60000`.                  |
| `AI_REVIEW_ALLOW_SENSITIVE`           | Set `true` only for trusted model/provider review of sensitive paths. |
| `AI_REVIEW_COMMENT_ON_SKIP`           | Set `true` if skipped reviews should still post a PR comment.         |

Required secret:

| Secret               | Purpose                                            |
| -------------------- | -------------------------------------------------- |
| `OPENROUTER_API_KEY` | Authenticates advisory review calls to OpenRouter. |

### `codex-auto-fix-ci.yml`

Retired to `workflow_dispatch` only; the Jovie lanes LYB binding owns PR repair (see `BRANCH_FLOW.md`).
Historically it opened a repair pull request when the primary `CI` workflow failed on a pull request.

- Uses `openai/codex-action`.
- Requires `OPENAI_API_KEY`.
- Skips forked pull requests.
- Opens `codex/auto-fix-<run_id>` against the contributor branch.
- Does not push directly to `main`.

## Release Workflows

### `deploy.yml`

Runs after changes land on `main`. The web job installs, validates, builds, and deploys a prebuilt Vercel production artifact from GitHub Actions. Vercel Git deployments stay disabled on `main`, while non-main branches can produce the required Preview deployments through the existing GitHub integration.

Before migrations and the build, `.github/scripts/verify-public-build-env.mjs env .vercel/.env.production.local` fails the deploy if any `NEXT_PUBLIC_*` value in the pulled environment is the Vercel sensitive-variable placeholder `[SENSITIVE]` (`vercel pull` writes that literal for sensitive variables, and public values are inlined into browser code), or if `NEXT_PUBLIC_STATSIG_CLIENT_KEY` is missing, empty or a placeholder. After `vercel build`, the same script (`bundle .vercel/output/static apps/web/.next/static`) scans the built client output for `[SENSITIVE]` before anything is deployed. Failures name the variable or file and never print values. Fix by making the variable non-sensitive in Vercel or injecting it from a GitHub secret; public client keys must not be marked sensitive.

For the GitHub build, set the repository Actions secret `NEXT_PUBLIC_STATSIG_CLIENT_KEY` to the web project's Statsig **client SDK key** (`client-` prefix). Deploy passes it only to the environment guard, which replaces the pulled Statsig definitions in `.vercel/.env.production.local` after validating the full effective environment. This prevents Vercel's later dotenv load from restoring the redacted value. An unset secret retains the pulled Vercel value; a missing, placeholder, server or console key still blocks deployment. No key values are logged or passed as command arguments. The bundle guard remains blocking. After redeploy, capture `/` and `/download/ios` in a browser and require Statsig initialize and `rgstr` HTTP 200 with no `log_event_failed` or `sdk_exception` requests before closing LYB-232/LYB-226.

After deployment, `.github/scripts/web-production-smoke.mjs` checks the Vercel deployment URL and the production host from the product registry, following redirects. Both must return 200 for `/`, `/privacy`, `/terms`, `/health-disclosure`, `/support`, `/download/ios`, `/robots.txt`, and `/sitemap.xml`. Public pages must have a product title and a production canonical URL. `/signin` must return 200 with its "Log in to LogYourBody" heading and a noindex robots tag; `/login` and `/signup` must land on `/signin`. A pre-merge test in `web-production-smoke.test.mjs` checks every smoke route expectation against the app's `page.tsx`/`route.ts` files, so a route change that would break the smoke fails on the pull request. The waitlist POST sends only a filled `website` honeypot (no email) and requires 202 with `success: true`, without persisting a registration. Each check has three attempts with bounded backoff and a 10-second request timeout; results appear in the run summary.

Smoke failure fails Deploy and is filed to Linear as `remediation:web-deploy` by the existing `remediation-signal.yml` router, subject to its intake switch and credential availability. The unused `web-release-loop.yml` was removed; `deploy.yml` owns the production path. To rerun the smoke locally: `DEPLOYMENT_URL=https://your-deployment.vercel.app node .github/scripts/web-production-smoke.mjs`.

### `ios-release-loop.yml`

Reusable/manual iOS release loop for TestFlight/App Store release paths.
App Store submissions set `automatic_release:false`; the approved-release
monitor owns the pre-release health decision. The already-submitted 1.2.0
release setting is unchanged.

### `ios-app-store-approved-release.yml`

Scheduled backstop for an approved App Store version. The cron expression is
`*/30 * * * *`, and GitHub delivered those runs about 3-7 hours apart from
2026-10-28 15:17Z through 2026-11-01 17:12Z. LYB-139's health gate uses that
gap as the latency for a release request and for pausing a rollout. Scheduled
runs release whichever version is `PENDING_DEVELOPER_RELEASE`; a manual
`app_version` input overrides that. The job checks exact-build Sentry
production crash-free users/sessions before requesting release and during every
active or paused phased rollout. BREACHED and UNVERIFIED outcomes block
release, pause an active rollout through ASC, and create or reopen a GitHub
remediation issue. Decisions and action results appear in the step summary.
Pauses never automatically resume. See
[the release-health policy and first-release handling](../../docs/RELEASE_APP_STORE.md#release-health-and-phased-rollout-lyb-139).

### `app-store-metadata-sync.yml`

Uploads committed Fastlane metadata to App Store version 1.2.0 with deliver (`skip_binary_upload`, no screenshots, no submit, no build attach). deliver skips What's New on the first version. The job still tries to write that field from the committed release notes. Apple's rejection of `whatsNew` on the only iOS version is a warning, not a failure. That same rejection fails the job once a second version exists. It runs on a push to `main` that changes this workflow or `apps/ios/fastlane/metadata/**`.

### `app-store-connect-readiness.yml`

Read-only App Store Connect check for version 1.2.0. It runs on a push to `main` that changes this workflow, the readiness script, or Fastlane metadata, daily at 16:00 UTC, on `workflow_dispatch`, and after `app-store-metadata-sync.yml` succeeds. It reports version state, whether the newest TestFlight upload is processed and selectable, whether both pro1 subscriptions are Ready to Submit or already attached, and whether storefront metadata matches the committed manifest. What's New is N/A when no iOS version was previously released, and FAILs when a prior live version's text differs. It does not submit, attach a build, or write metadata.

### `ios-testflight-deploy.yml`

Reusable TestFlight deployment workflow.

Upload no longer blocks the job on App Store Connect processing. After the IPA is accepted, `distribute_testflight` waits and assigns groups. If that wait times out, re-run this workflow with `resume_only` plus the same `version_name` / `build_number` instead of building a new timestamped binary. Job timeout is 90 minutes.

Release workflows are app-specific and can be stricter than PR CI because they run after a change has already cleared the merge contract.

### `ios-store-captures.yml` and `ios-capture-pictures.yml`

Pushing a `capture/**` branch builds the app on a simulator with fixture data and photographs it. That run has a read-only token and no secrets. `ios-capture-pictures.yml` then runs main's code, keeps only the PNG files and force-pushes them to `pr-visual-<name>` (`capture/lyb-1-plans` shows on `pr-visual-lyb-1-plans`). It is the only job with a write token, and deleting the capture branch deletes the pictures. Never capture a real account.

## Scheduled and Security Workflows

### `codeql-analysis.yml`

CodeQL analysis on pushes, pull requests, and schedule.

### `security-scan.yml`

Main-branch push and manual secret, dependency, and SBOM scanning. No clock. Gitleaks runs through the shared `JovieInc/ci` `secret-scan.yml` workflow, pinned by commit SHA. Main pushes fail on findings introduced by the pushed commit range; manual runs retain the full-history audit.

### `dependabot-auto-merge.yml`

Labels Dependabot patch/minor updates `machine-certified` and routes majors to the compatibility lane. The native merge queue admits any green PR; labels are not required.

### `dependabot-pr-repair.yml`

Keeps Dependabot PRs mergeable without a human. On each Dependabot PR event, every main push and every two hours, it regenerates the stale `docs/REPOSITORY_SOURCES.md`, or merges main and resolves only projection, lockfile and correction-ledger conflicts with `scripts/resolve-repository-docs.py`. The jovie-bot App pushes the result so PR CI runs and the queue admits the green head. Any other conflict fails the job, naming the PR, unless the PR is a draft: a draft cannot merge, so its conflict is a warning until it is marked ready. Every other failure still fails the job, on drafts too. A PR already in the merge queue is skipped with a notice, because GitHub locks its branch.

The automated lockfile path uses the trusted main `packageManager` pin, primed
before reading PR data. It disables lifecycle and pnpm local/global/plugin hooks
and Corepack project selection/version switching. npmrc, package-manager and
runtime configuration changes need a manual lane. Without a trusted YAML parser,
`pnpm-workspace.yaml` must exactly match main, including catalog/override changes;
ordinary manifest bumps still use the canonical seed/refresh/frozen repair.
The normal manual resolver retains its existing configuration/hook behavior.

### `signing-expiry.yml`

Daily read-only check (13:17 UTC) for the Apple Distribution certificate, active App Store profiles, and the App Store Connect API key. Under 30 days it files or reopens one LYB issue, `remediation:signing-expiry`. Under 7 days that issue is Urgent. It never creates, revokes, or nukes signing material. Renew before nuke: `docs/engineering/signing-expiry.md`. Manual dispatch supports `dry_run`.

### `regenerate-certificates.yml`

Manual iOS certificate regeneration. No schedule. The job fails immediately unless the dispatch confirm is `NUKE-AND-REGENERATE` (LYB-74). Prefer the match refresh in `docs/engineering/signing-expiry.md` (LYB-141). Slack runs only when repository variable `CERT_REGEN_SLACK_ENABLED` is `true`.

## Blocking vs Advisory

Blocking checks:

- Deterministic install, lint, typecheck, test, and build failures.
- iOS compile/release-path failures when iOS files changed.
- Secret leaks and concrete security failures.
- Unsafe workflow permission changes.
- Auth, billing, RevenueCat, App Store, signing, or migration changes with concrete release-breaking evidence.

Advisory checks:

- AI code review without deterministic evidence.
- Style, architecture, or maintainability suggestions.
- Performance and accessibility suggestions without measured regression.
- Follow-up cleanup and test coverage ideas.

When advisory review finds a noncritical issue, open a focused follow-up PR or issue instead of delaying a landable PR.

### Shared Mac qualification

Hosted iOS build jobs use GitHub's standard `xcode-27` image and the exact
version in [`.xcode-version`](../../.xcode-version). Self-hosted `jovie-mac`
build jobs require that version at `/Applications/Xcode_<version>.app` or as
the system-selected Xcode. Setup verifies the version without changing the
machine's global selection. Check the hosted image inventory and update
the diagnostics trust digests when changing the pin or SDK checker.

The SDK check requires the iOS 27 device SDK (`DTSDKName`) because Apple already
announced that floor. Fastlane runs the same check on the exported IPA before a
binary upload; submitting or distributing an existing App Store Connect build
does not upload an IPA.

CI tests this hosted policy and the diagnostic heartbeat helpers with Bashcov
4.0.0, requiring at least 80% executed-line coverage for each helper. The coverage
check rejects missing scripts, zero-line reports and reused suite records.
