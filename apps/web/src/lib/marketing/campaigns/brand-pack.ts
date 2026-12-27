import type { BrandPack, ClaimViolation } from '@jovie/campaign';
import { logYourBody } from '@jovieinc/product-registry';
import { scanWebClaimText } from '../../../../../../scripts/lint-claims.mjs';

/** Only features the registry marks available and marketable can be claimed. */
export const LOG_YOUR_BODY_FACTS: readonly string[] = logYourBody.features
  .filter((feature) => feature.availability === 'available' && feature.marketing)
  .map((feature) => feature.id);

/** Photos campaigns may use. Each is a swappable slot until larger originals land. */
export const LOG_YOUR_BODY_PHOTO_POOL: readonly string[] = [
  'golden',
  'bulldog',
  'greyhound',
].flatMap((dog) => [1, 2, 3].map((n) => `${dog}-${n}`));

/** Brand-ethos rules (docs/product/brand-ethos.md) on top of the pnpm lint:knowledge web rules. */
const ETHOS_RULES: readonly { rule: string; pattern: RegExp; message: string }[] = [
  {
    rule: 'no-results-or-counts',
    pattern:
      /\b(?:results?|testimonials?|reviews?|rated|\d[\d,.]*\s*(?:k|m)?\+?\s*(?:users|people|members|customers|downloads))\b/i,
    message: 'No results, testimonials or user counts.',
  },
  {
    rule: 'no-weight-loss-promise',
    pattern:
      /\b(?:lose|losing|lost|shed|drop|burn)\s+(?:the\s+|your\s+)?(?:weight|fat|pounds|lbs|kilos|kg|belly)\b/i,
    message: 'Never claim tracking makes you lose weight.',
  },
  {
    rule: 'no-body-shaming',
    pattern:
      /\b(?:ugly|gross|disgusting|lazy|flabby|dad bod|beach body|bikini body|let yourself go|ashamed|shameful|you(?:'re| are) (?:fat|out of shape))\b/i,
    message: 'No body shaming.',
  },
  {
    rule: 'no-before-after',
    pattern:
      /\bbefore\s*(?:and|&|\/|-)\s*after\b|\btransform(?:ation|ed)?\b|\bin \d+ (?:days|weeks)\b/i,
    message: 'No before/after pictures or promised results.',
  },
  {
    rule: 'no-download-button',
    pattern: /\bdownload\b/i,
    message: 'Request early access until the App Store is live; never "Download".',
  },
];

export function logYourBodyClaimsCheck(text: string): readonly ClaimViolation[] {
  return [
    ...scanWebClaimText(text).map(({ rule }: { rule: string }) => ({
      rule,
      message: 'Fails pnpm lint:knowledge.',
    })),
    ...ETHOS_RULES.filter(({ pattern }) => pattern.test(text)).map(({ rule, message }) => ({
      rule,
      message,
    })),
  ];
}

export const LOG_YOUR_BODY_BRAND_PACK: BrandPack = {
  name: 'LogYourBody',
  fonts: {
    display: {
      family: 'Satoshi',
      src: '/marketing/campaigns/fonts/Satoshi-Latin.woff2',
      weight: 500,
    },
    text: { family: 'Inter', src: '/marketing/campaigns/fonts/Inter-Latin.woff2', weight: 400 },
  },
  accent: '#5E6AD2',
  photoPool: LOG_YOUR_BODY_PHOTO_POOL,
  button: { label: 'Request early access', hrefKind: 'waitlist' },
  facts: LOG_YOUR_BODY_FACTS,
  claimsCheck: logYourBodyClaimsCheck,
  endSlide: {
    text: 'LogYourBody',
    background: '#050505',
    color: '#ffffff',
    sizePct: 0.104,
    letterSpacingEm: -0.022,
    weight: 500,
  },
  record: {
    background: '#050505',
    emptyPhotoColor: '#17181c',
    fadeStart: 0.44,
    fadeEnd: 1,
    timeTop: 0.866,
    timeSize: 0.084,
    timeLetterSpacingEm: -0.04,
    linesTop: 0.978,
    lineGap: 0.064,
    lineSize: 0.047,
    valueOffset: 0.205,
    sideMargin: 0.08,
    labelColor: '#a6a7b0',
    valueColor: '#ffffff',
  },
  message: {
    background: '#050505',
    color: '#ffffff',
    sizePct: 0.088,
    maxSizePct: 0.088,
    maxLines: 3,
    lineHeight: 1.22,
    letterSpacingEm: -0.022,
    weight: 500,
  },
  maxRecordLines: 3,
};
