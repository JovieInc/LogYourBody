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

