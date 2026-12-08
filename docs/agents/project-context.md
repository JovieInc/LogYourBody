## Project Context

- **Mission**: Help users monitor weight, body composition, and progress photos with HealthKit integration and first-party Neon sync.
- **Platforms**: Native iOS app (SwiftUI, Swift 5.9+) and Next.js web app share Jovie Better Auth (`logyourbody-ios` / `logyourbody-web`).
- **Key Stacks**:
  - **Authentication**: Jovie Better Auth issuer with Sign in with Apple. No Clerk.
  - **Design System**: iOS 26 Liquid Glass with graceful fallbacks.
  - **Data**: Core Data is the device source of truth. Neon via first-party bearer APIs is the cloud data plane. Native never connects to Postgres.
  - **Feature Flags**: Statsig for non-launch/core rollouts and A/B tests. Launch and core work follows contract v2 §1.16 (see [Feature Flags & Safety](#feature-flags--safety-statsig)): ship live or keep the PR a draft.

### Product Scope Guardrails

The canonical product and brand standards are:

- [`docs/product/brand-ethos.md`](docs/product/brand-ethos.md)
- [`docs/product/evidence-and-recommendation-standard.md`](docs/product/evidence-and-recommendation-standard.md)

- Optimize changeable aspects of physical appearance within health, informed consent, user agency, and body-image safety.
- Never assign aesthetic goals from race, phenotype, hair or eye color, height, or another immutable trait.
- Never infer a user's aesthetic preferences solely from sex or gender. Use biological sex only where a validated physiological calculation materially requires it.
- Treat measured values, estimates, population references, and user-selected targets as distinct concepts in code and copy.
- Do not provide prescriptive aesthetic coaching to minors, pregnant/postpartum users, users with known eating-disorder risk, or users pursuing unsafe targets.
- Use scientific literature as the evidence source. Practitioners and creators may interpret research but do not replace it.

- Treat the native paid iOS app as the only default product surface until usage proves otherwise.
- Core product promise: answer "How am I doing?" from weight, body-composition, HealthKit, and progress-photo data with minimal user input.
- Design should follow the Joby/Jovie-style system: dark-only, clean, concise, generous white space, pill-shaped auth controls, neutral surfaces, and Geist-like accent colors only where they communicate metric meaning or state.
- Do not build a web app before the product has at least 1,000 activated iOS users, or 250 paying subscribers plus repeated web-access requests. Web work before then is limited to marketing, legal, support, and billing/account surfaces that unblock iOS.
- Do not build an Apple Watch app unless users explicitly ask for it. Initial Watch scope is read-only basic stats and trend direction.
- Do not build iPad-specific layouts unless there is clear user pull, a measurable kiosk experiment, or enough active iPad usage to justify it. Target future landscape layout: photo left, stats right, timeline along the bottom.
- The product includes an evidence-grounded hypertrophy coach. A deterministic programming engine owns all training prescriptions; the conversation model may explain only engine-returned output and cite the opaque evidence IDs supplied with it. It must not create, calculate, or adjust numeric prescriptions.
- Do not build a food logger or a general-purpose workout tracker. Hypertrophy programming is in scope as an engine-led product capability alongside the body-composition heads-up display.

**Standing rule (contract v2 §1.16):** no feature flags on launch or core work until Linear records a completed golden task by a real external person. Those changes ship live or the PR stays a draft. Details, the LogYourBody term map, and the Tim-ordered kill-switch exemption are in [Feature Flags & Safety](#feature-flags--safety-statsig).

---

