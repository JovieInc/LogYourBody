## Change Management Discipline (formerly `.windsurf/rules/ios-rules.md`)

- Treat the current project files, build settings, and dependency graph as the single source of truth; never resurrect deleted code or alternate implementations without explicit direction.
- Before creating a new file/module/component, verify that an equivalent does not already exist. Prefer incremental updates over parallel versions, and ensure new code is fully wired into the runtime flow (routes, DI, targets, etc.).
- Keep a single active implementation per feature. If you replace a screen or service, update every call site and clearly mark any deprecated code so it is unused.
- Respect task scope: when asked to adjust a label/metric/endpoint, change only what is required to fulfill that request. Avoid opportunistic refactors or renames unless mandatory for the fix.
- Favor minimal diffs. Touch the fewest files/lines necessary and avoid unrelated formatting churn. Document in explanations which files changed, how they are used, and whether any previous files became obsolete.
- On Xcode projects, honor target membership: ensure new files are added to the correct targets, avoid reintroducing files that the project no longer references, and never leave “floating” alternative implementations disconnected from the app.

