## Feature Flags & Safety (Statsig)

### No flags on launch or core work (company contract v2 §1.16)

Until Linear records at least one completed golden task by a real external person (paid or free; not Tim, the team, test accounts, or agents; finished end to end, not just started), launch and core changes ship live: no default-off, percentage, or allowlist flags, and no merged-but-dark code. If a change is not safe to ship live, it does not merge; it stays a draft until it is. Any runtime toggle that hides launch or core behavior counts as a flag, whatever it is named (Statsig gate, environment variable, allowlist, or otherwise).

**Launch/core in this repo** uses the names already defined in these docs:

| Company term | LogYourBody equivalent |
| --- | --- |
| Signup | Sign in with Apple / "continue with Apple" ([GOLDEN_PATH.md](docs/GOLDEN_PATH.md) stage 2, Sign in) |
| Onboarding | First-run and profile completion (name + DOB + height + gender; "authed + onboarded + complete profile") |
| The golden path | The six stages in [GOLDEN_PATH.md](docs/GOLDEN_PATH.md): Launch, Sign in, Subscribe, Log weight, See it, It survives |
| Pricing / billing / checkout | Subscribe stage, the RevenueCat `Premium` entitlement, and the paywall |
| Homepage and launch surfaces | The Home canvas (photo timeline HUD / body through time), the pinned paid surface, and the web marketing, legal, and billing surfaces that unblock iOS |
| Launch dependencies | Anything those stages depend on, including Jovie Better Auth, Core Data persistence, and sync |
| Public profiles | Not a named LogYourBody product surface in these docs today; the company term still applies if one is added |

Non-core internal tooling and non-launch accelerants (for example hypertrophy-coach experiments, voice, or training MCP) may still use flags. For launch and core work, this rule overrides every "default-off flag" or "gate every user-visible change" line elsewhere in this file and in adjacent repo docs, including the Agent Build Rules in [docs/product-development-roadmap.md](docs/product-development-roadmap.md).

**Exempt:** incident kill switches Tim explicitly ordered. Those default ON and exist only to roll back, never to hide unshipped work.

Existing launch or core flags should be inventoried into Linear and removed (shipped on or deleted) through normal autonomous landing. This docs change does not flip product flags.

Company canon remains `JovieInc/ci canon/COMPANY.md` (this file is the repo delta). Keep the required pointer line at the bottom of this file. The LogYourBody term map and the conflicting-rule fixes in this delta stay here even if the shared canon later restates §1.16.

### When flags are still used (non-core work)

Statsig remains the feature-flag vendor for non-core work, accessed only through Platform Ports (see Vendor Adapter Rule below).

### Gate Naming Examples (non-core)

- `hypertrophy_coach_voice_v1`
- `training_optimizer_experiment`
- `strict_reminders`

Do not add default-off, percentage, or allowlist gates named for launch or core surfaces such as `new_onboarding_v2`, `new_dashboard_v2`, or other Golden Path / Home / paywall / sign-in toggles.

### Pattern for non-core changes

1. **Implement new non-core logic behind a Statsig gate.**
2. **Default gate OFF** for production users.
3. **Internal testing**: Enable for staff/test users via Statsig console.
4. **Gradual rollout**: 1% → 10% → 50% → 100%, controlled outside code.

### Agent Rules

- ✅ Ship launch and core changes live, or keep the PR a draft until they are safe to ship live.
- ✅ Respect existing gates. Do not silently bypass them.
- ✅ Add new gates only for non-core behavior, or for a Tim-ordered incident kill switch (default ON, rollback-only).
- ❌ Never hide launch or core behavior behind a default-off, percentage, or allowlist flag, and never merge it dark.
- ❌ Never hard-code a Tim-ordered kill switch to the unsafe side.
- Existing launch or core flags are removed by inventorying them in Linear and shipping them on or deleting them through a normal PR, not by bypassing the gate in place.

**Example** (launch/core — ships live or stays a draft):

```typescript
// Good: new onboarding ships live
return <NewOnboardingFlow />;

// Bad: launch/core work hidden behind a flag
if (statsig.checkGate('new_onboarding_v2')) {
  return <NewOnboardingFlow />;
}
return <LegacyOnboardingFlow />;
```

**Example** (non-core work may still be gated):

```typescript
if (statsig.checkGate('hypertrophy_coach_voice_v1')) {
  return <VoiceCoach />;
}
```

---

