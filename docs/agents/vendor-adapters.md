## Vendor Adapter Rule (Platform Boundary)

NEVER call third-party vendor SDKs/APIs directly from product/domain/UI code.
All external services (feature flags, analytics, email/notifications, payments, auth, logging, etc.) MUST be accessed only through our internal Platform Ports (protocol/interface) with vendor-specific Adapters.

### Requirements

- Product/Domain/UI layers import only Platform modules (ports + types).
- Vendor SDK imports are allowed only inside adapters.
- Ports define stable app-level IDs/schemas (event names, flag keys, template IDs).
- Swapping vendors must require changes only in adapters + DI wiring, not call sites.
- New vendor integration = add adapter, do not add new direct calls.

### Example

- ✅ `Analytics.track(AppEvent.signup_completed)`
- ❌ `posthog.capture("signup_completed")` in product code

