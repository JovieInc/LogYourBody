import { logYourBody } from '@jovieinc/product-registry';
import {
  apexHost,
  apexHostPattern,
  apexPublicRedirectSource,
  canonicalOrigin,
  isApexAssociationPath,
} from './canonical-host';

describe('canonical host (LYB-385)', () => {
  it('sends the apex to www, never to itself', () => {
    expect(apexHost).toBe('logyourbody.com');
    expect(canonicalOrigin).toBe('https://www.logyourbody.com');
    expect(new URL(canonicalOrigin).hostname).not.toBe(apexHost);
    expect(apexHostPattern).toBe('^logyourbody\\.com$');
    expect(new RegExp(apexHostPattern).test('www.logyourbody.com')).toBe(false);
    expect(new RegExp(apexHostPattern).test('logyourbody.com')).toBe(true);
  });

  it('keeps Universal Links association files off the public redirect', () => {
    expect(apexPublicRedirectSource).toContain('\\.well-known');
    expect(apexPublicRedirectSource).toContain('apple-app-site-association');
    expect(isApexAssociationPath('/.well-known/apple-app-site-association')).toBe(true);
    expect(isApexAssociationPath('/apple-app-site-association')).toBe(true);
    expect(isApexAssociationPath('/consumer-health-data')).toBe(false);
    expect(logYourBody.endpoints.deepLinks.applinksHosts).toEqual([
      'logyourbody.com',
      'www.logyourbody.com',
    ]);
  });
});
