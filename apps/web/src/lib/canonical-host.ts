import { logYourBody } from '@jovieinc/product-registry';

export const canonicalOrigin = logYourBody.links.home;
export const apexHost = logYourBody.identity.domain;

/** `has.host` is a regex. Anchor it so `www.logyourbody.com` cannot match. */
export const apexHostPattern = `^${apexHost.replace(/\./g, '\\.')}$`;

/**
 * Ordinary apex traffic goes to www. Apple TN3155 requires each entitled
 * hostname to serve its association file without following a redirect, so
 * `/.well-known/*` and `/apple-app-site-association` stay on the requested host.
 */
export const apexPublicRedirectSource =
  '/:path((?!\\.well-known(?:/|$)|apple-app-site-association$).*)';

export function isApexAssociationPath(pathname: string) {
  return (
    pathname === '/.well-known/apple-app-site-association' ||
    pathname === '/apple-app-site-association'
  );
}
