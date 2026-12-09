# LogYourBody Codebase Guidelines

> **Source of truth**: This file is the agent entry point for LogYourBody. Domain guidance lives under [`docs/agents/`](docs/agents/). Update those shards when process guidance changes.

Company canon: `JovieInc/ci canon/COMPANY.md` (applies in full). This file is the repo delta.

## Execute the task

- Query **gbrain** before exploring the codebase or making architectural decisions; if unreachable, fall back to normal repo exploration and note the gap in the PR.
- Ship through PRs only: short-lived branches off `main`, smallest shippable change, then `pnpm lint`, `pnpm typecheck`, and `pnpm test` before push.
- When asked to implement, ship, land, continue, fix CI, or release, close the loop through required checks and the merge queue unless explicitly paused.
- Launch and core work ships **live** (contract v2 §1.16): no default-off, percentage, or allowlist flags; gate only non-core risky work with Statsig.
- Never push to `main`, bypass required checks or the merge queue, use npm or yarn, hide launch/core work behind flags, relax security or quality gates, or change CI or branch protection unless explicitly requested.

## Pre-generation

Read **Load-bearing constraints** before generating or fixing code. Positive invariants live in core or the cited shard; `pnpm agent-context:check` enforces them ([JOV-16988](https://linear.app/jovie/issue/JOV-16988)).

## Every-layer fix

Never fix a problem with only a guardrail at one layer. Fix the code that generates the behavior, architecture that permits it, process/review that let it ship, and the invariant/check that should have caught it ([JOV-16988](https://linear.app/jovie/issue/JOV-16988)).

## Engineering standard (JOV-17157)

- Generate the smallest correct diff; fix every layer; mechanize corrections in the same PR when feasible.
- Deliberate tech debt is allowed and must be visible: `tech-debt` label, Linear issue, payoff date, and `## Deliberate tech debt` in the PR body (stricter on shared/agent-replicated paths).
- Honor one-way CI ratchets (company size, corrections, agent context, Vercel function size ≤ 250 MB); tighten baselines only by removing debt.
- Full policy and ratchet table: [`.claude/rules/engineering-standard.md`](.claude/rules/engineering-standard.md).

## Load-bearing constraints

| Constraint                        | Home                                                                             | When                                                                          |
| --------------------------------- | -------------------------------------------------------------------------------- | ----------------------------------------------------------------------------- |
| CI, checks, monitor→Linear filing | [ci-and-checks](docs/agents/ci-and-checks.md)                                    | Monitors, remediation intake, cron, CI edits                                  |
| Smart link `/l/{code}` URL shape  | —                                                                                | **N/A:** no smart-links generator in this repo (Jovie owns `POST /api/links`) |
| iOS / web / monorepo / registry   | [Load context on demand](#load-context-on-demand)                                | Platform and domain tasks                                                     |
| Engineering standard (JOV-17157)  | [`.claude/rules/engineering-standard.md`](.claude/rules/engineering-standard.md) | Generation, debt, ratchets, paydown                                           |

## Load context on demand

| When                                          | Read                                                                |
| --------------------------------------------- | ------------------------------------------------------------------- |
| Repo layout                                   | [repository-overview](docs/agents/repository-overview.md)           |
| Product mission and scope                     | [project-context](docs/agents/project-context.md)                   |
| Prior decisions (gbrain)                      | [gbrain](docs/agents/gbrain.md)                                     |
| Branching, autonomous ship loop, commits, PRs | [workflow](docs/agents/workflow.md)                                 |
| CI, checks, monitor→Linear invariant          | [ci-and-checks](docs/agents/ci-and-checks.md)                       |
| Product registry                              | [product-registry](docs/agents/product-registry.md)                 |
| Feature flags and §1.16                       | [feature-flags](docs/agents/feature-flags.md)                       |
| pnpm and Turborepo                            | [monorepo](docs/agents/monorepo.md)                                 |
| iOS app                                       | [ios](docs/agents/ios.md)                                           |
| Web app                                       | [web](docs/agents/web.md)                                           |
| Code style                                    | [code-style](docs/agents/code-style.md)                             |
| Design system                                 | [design-system](docs/agents/design-system.md)                       |
| Auth and data                                 | [auth-and-data](docs/agents/auth-and-data.md)                       |
| Testing                                       | [testing](docs/agents/testing.md)                                   |
| Migration notes                               | [migration-notes](docs/agents/migration-notes.md)                   |
| AI agents, corrections, common tasks          | [ai-agents](docs/agents/ai-agents.md)                               |
| Change discipline                             | [change-management](docs/agents/change-management.md)               |
| Vendor adapter rule                           | [vendor-adapters](docs/agents/vendor-adapters.md)                   |
| Security and secrets                          | [security](docs/agents/security.md)                                 |
| Debugging and performance                     | [getting-help](docs/agents/getting-help.md)                         |
| Quick reference                               | [quick-reference](docs/agents/quick-reference.md)                   |
| Documentation parity and Turborepo agent note | [repository-documentation](docs/agents/repository-documentation.md) |

## Tools and workflow

- Use root `pnpm` scripts and Turborepo (`pnpm install`, `pnpm lint`, `pnpm typecheck`, `pnpm test`, `pnpm test:ci`, `pnpm build`).
- After product registry or public-copy changes: `pnpm product:generate` and `pnpm product:check`.
- iOS validation commands live in [ios](docs/agents/ios.md).

Company canon: JovieInc/ci canon/COMPANY.md (applies in full; this file is the repo delta).
