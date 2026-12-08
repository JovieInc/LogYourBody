## Authentication & Data

### Authentication Flow

- iOS: Jovie Better Auth OAuth PKCE (`logyourbody-ios`) with Sign in with Apple
- Web: Jovie Better Auth OAuth PKCE (`logyourbody-web`) with Sign in with Apple
- Both platforms share the same Jovie user (`sub`)

### Data Persistence

- iOS: Core Data is the device source of truth
- Cloud: Neon via first-party bearer APIs (native never talks to Postgres)

