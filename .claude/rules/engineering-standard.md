# Engineering standard (JOV-17157)

Company canon: `JovieInc/ci canon/COMPANY.md`. This shard is the LogYourBody delta for strict engineering standard v1.

## Why

In an all-AI company, tech debt slows the whole company (like bad hires), not only app performance. Generate code that stays small, typed, tested, and visible when debt is deliberate.

## Generate it this way

- Ship the smallest correct change; match surrounding naming, types, and imports.
- Fix every layer: code that caused the bug, architecture that allowed it, process/review gaps, and the CI invariant that should have caught it ([JOV-16988](https://linear.app/jovie/issue/JOV-16988)).
- Read load-bearing constraints in `AGENTS.md` before generating; run `pnpm agent-context:check` when touching agent docs.
- Mechanize corrections in the same PR when feasible (`docs/agents/ai-agents.md`, LYB-208).
- Keep launch and core product work live (contract v2 §1.16); gate only non-core risky work with Statsig.
- Prefer lazy `fetch()` over heavyweight imports in shared boot paths (especially `instrumentation` and middleware) so serverless bundles stay under Vercel limits.

## Deliberate tech debt (never invisible)

Debt may be taken deliberately; it is never invisible.

When a PR carries intentional debt (lint/type suppressions, ratchet baseline increases, TODO shortcuts, or the `tech-debt` label):

1. Add the GitHub label `tech-debt`.
2. File or link a Linear issue (`JOV-*`, `LYB-*`, or `linear.app/...`).
3. Record a payoff date (ISO `YYYY-MM-DD`) in a `## Deliberate tech debt` section in the PR body.
4. State scope in one line (what is deferred and why).

Shared or agent-replicated surfaces (`AGENTS.md`, `docs/agents/**`, `packages/shared-lib/**`, `packages/product-registry/**`, `.claude/rules/**`, `scripts/agent-context/**`) require the full deliberate-debt block before new suppressions land.

CI: `scripts/engineering-standard/deliberate-debt-gate.mjs` (Detect Changes on PR/MQ).

## One-way ratchets (tighten only)

| Ratchet                                      | Baseline / script                                                          | Enforced in CI               |
| -------------------------------------------- | -------------------------------------------------------------------------- | ---------------------------- |
| Company file size ≤ 500 lines                | `.company-guards/size-baseline.json` via `JovieInc/ci` guards              | Company Guards               |
| LYB company size (mirror guard)              | `packages/shared-lib/scripts/company-size-ratchet.mjs`                     | JS lane / correction ratchet |
| Correction ledger coverage                   | `packages/shared-lib/corrections.json` + `correction-ratchet.mjs`          | Detect Changes               |
| Knowledge / claims                           | `scripts/knowledge/web-claims-baseline.json`                               | `pnpm lint:knowledge`        |
| Agent context budgets                        | `scripts/agent-context/check.mjs`                                          | `pnpm agent-context:check`   |
| iOS split size                               | `.company-guards/size-baseline.json` + `scripts/ios/split_size_ratchet.py` | iOS static audits            |
| Vercel serverless uncompressed size ≤ 250 MB | `scripts/engineering-standard/vercel-function-size.baseline.json`          | JS lane (after web build)    |

Do not weaken ratchets in drive-by changes. Baselines shrink in the PR that removes the debt.

### Gaps (track in Linear, do not pretend covered)

- Jovie GB-104 typecheck-lane timing / `any` escapes — owned by `JovieInc/Jovie`; not duplicated here.
- Wall-clock test budget / workflow token budget — Jovie MQ lanes; coordinate before porting.

## Critical-path debt paydown

Standing loop (not blanket coverage):

1. Pick one ratchet regression or production incident on the money path.
2. Land a fix that shrinks a baseline or removes a suppression.
3. Link the Linear issue in the PR; remove the `tech-debt` label when paid off.

## First-attempt compliance

`pnpm agent-context:check` and `scripts/agent-context/first-attempt-invariants.json` pin positive wording in `AGENTS.md` and monitor→Linear invariants. Failing first-attempt checks block merge.

## Claude / Cursor entry

Repo root `CLAUDE.md` is a symlink to `AGENTS.md` (company guard). Claude reads the same core as other agents, plus this shard on demand.

## Ship loop

- Branch off `main`; reference **JOV-17157** in PR title/body.
- Before push: `pnpm lint`, `pnpm typecheck`, `pnpm test` (scoped when possible).
- Merge through the merge queue when **`CI Summary`** is green (see `.github/merge-queue-policy.json`); the legacy **`Vercel`** commit status may fail when preview deploys are team-blocked and is not MQ-blocking.
- Never bypass hooks or branch protection.
