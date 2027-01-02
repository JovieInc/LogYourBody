# Public web canonical host (LYB-223)

Public metadata uses `https://www.logyourbody.com`, matching the existing Vercel
serving domain. The product registry owns this origin and public links. The root
layout supplies `metadataBase` and the title template; each public page supplies
its own canonical and title. `/download/ios` intentionally canonicalizes to `/`
because it renders the same landing content.

## Landing-only web (LYB-100)

The `lyb-web-landing-only-v1` lock makes the product app iOS-only. Dashboard,
logging, photos, settings, onboarding, import, steps, and training canvas web
pages are removed and return 404, with or without a session. The shared public
route inventory now covers every remaining UI page; it no longer exempts product
routes. `/signin` is a noindex LogYourBody login page (LYB-432) that OAuth error
callbacks land on; legacy `/login` and `/signup` redirect to it with their query. OAuth return
destinations are limited to the public inventory, defaulting to `/`.

Marketing and legal pages retain their content and navigation. The root no
longer mounts account auth or PWA app providers and prompts. First-party API
handlers, including native bearer endpoints, are retained. Middleware preserves
API credential checks and accepts bearer headers for validation by the handlers;
missing credentials return JSON 401 instead of a web sign-in redirect.

This cleanup follows the 1.2.0 submission receipt in
[`RELEASE_APP_STORE.md`](../RELEASE_APP_STORE.md): `WAITING_FOR_REVIEW` on
2026-10-31 at 06:35 UTC in release run 41177144249. No native source, release
configuration, or App Store metadata changes are part of the cleanup.

The required web tests discover public page files, execute their metadata, and
reject missing or mismatched canonicals and doubled brand titles. Dynamic blog
and tag metadata have explicit cases. Deployment smoke validates rendered public
HTML against the same single alias exception. New dynamic public routes require
adding corresponding test cases.

## Vercel domain redirect

Next.js permanently redirects requests whose Host is `logyourbody.com` to the
same path and query on `www.logyourbody.com` with HTTP 308. That rule runs only
after the request reaches this deployment.

The Vercel project domain redirect runs first. On 2026-10-24 the live apex
answered `https://logyourbody.com/security?x=1` with HTTP 307 to
`https://www.logyourbody.com/security?x=1`. The project and team ids are the
ones pinned in `packages/shared-lib/src/deploy-vercel-env-verify.test.ts`.
This checkout had no Vercel token, so that domain setting was not changed.
Set the existing redirect to 308; do not remove and re-add the domain:

```http
PATCH /v9/projects/$VERCEL_PROJECT_ID/domains/logyourbody.com?teamId=$VERCEL_ORG_ID
Content-Type: application/json

{"redirect":"www.logyourbody.com","redirectStatusCode":308}
```

After deployment, the apex response should be 308 and preserve the path and
query. `www` should return 200 with one self-referencing canonical and one
brand in each public title.

## Apex answered by Cloudflare (LYB-385)

On 2026-11-19, and again on 2026-12-08, the live apex answered
`GET https://logyourbody.com/` with HTTP 308, `Location: https://logyourbody.com/`,
and `refresh: 0;url=https://logyourbody.com/`. That response carries
`server: cloudflare`, and `logyourbody.com` resolves to Cloudflare anycast
addresses. `www.logyourbody.com` resolves through `vercel-dns-017.com` and
answers with `server: Vercel`.

The public response is not the Next redirect above, which already targets
`www` and is covered by the config test. Public headers show the loop on the
Cloudflare-facing path but do not identify the exact rule or origin settings.
The zone owner should inspect Cloudflare Redirect Rules, Bulk Redirects, Page
Rules, Workers, and the origin redirect/TLS settings. Only adjust the Vercel
domain redirect if the apex is meant to be forwarded there.

On 2027-01-01 the live apex answered from Vercel with HTTP 307 to
`https://www.logyourbody.com/` (no self-loop). That still fails the 301/308
contract, and it still redirects `/.well-known/apple-app-site-association`.
Next now uses a path-aware 308: ordinary paths (including
`/consumer-health-data?utm_source=redirect-check`) go to www; association
files stay on the requested host. The Vercel project domain redirect still
answers first until its status is 308 or it is removed so this app can see
apex requests. LYB-INV-WEB-001 and the uptime probe (`--check`, LYB-386)
guard the self-loop and 301/308 classes.

Configure one 301 or 308 hop from the HTTPS apex to
`https://www.logyourbody.com`, preserving the path and query, except
association files on entitled hosts. Verify recovery with the read-only
probe. It sends two public GETs and exits non-zero on a self-loop, a paused
deployment (`x-vercel-error: DEPLOYMENT_PAUSED`), an apex that does not
redirect directly to `www`, or a `www` that is not HTTP 200:

```bash
node .github/scripts/lyb-uptime-probe.mjs --check
```

`--check` never writes to Linear or Summer. If it passes, spot-check path and
query preservation with `curl -sI 'https://logyourbody.com/security?x=1'`.

## Sitemap and robots policy (LYB-224)

`apps/web/src/data/publicMarketingRoutes.ts` supplies the sitemap and marketing
route tests with the same public routes. Required web tests compare the
sitemap URLs with that inventory and check the inventory against public page
files, excluding redirect aliases and dynamic blog routes. Both the sitemap and
robots host/sitemap directives use the registry's serving origin. Modification
dates are omitted until reliable content or build timestamps are available.
`/signin` and `/signup` remain blocked in robots; `/signin` is a noindex login page and `/signup` redirects to it.

Tim decision flagged: should `/blog` stay in the header and footer while there
are zero published posts? Navigation remains unchanged pending that product
decision; `/blog` stays in the public route inventory.
