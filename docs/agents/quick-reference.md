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

