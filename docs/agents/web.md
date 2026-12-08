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

