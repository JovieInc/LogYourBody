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

