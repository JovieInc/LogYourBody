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

