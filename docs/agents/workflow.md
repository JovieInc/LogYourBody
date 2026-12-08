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

