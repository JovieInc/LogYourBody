import { renderAdSlides, renderPage, type BrandPack, type CampaignBrief } from '@jovie/campaign';
import { LOG_YOUR_BODY_BRAND_PACK } from './brand-pack';
import { LOG_YOUR_BODY_DOG_BRIEF } from './dog-brief';

export interface CampaignLanding {
  readonly id: string;
  /** Drafts render noindex, nofollow, outside the sitemap and unlinked. */
  readonly status: 'draft';
  readonly brief: CampaignBrief;
  readonly pack: BrandPack;
}

/** Campaign pages are registry data rendered by app/campaign (/campaign?id=); never a new route. */
export const CAMPAIGN_LANDINGS: Readonly<Record<string, CampaignLanding>> = {
  [LOG_YOUR_BODY_DOG_BRIEF.id]: {
    id: LOG_YOUR_BODY_DOG_BRIEF.id,
    status: 'draft',
    brief: LOG_YOUR_BODY_DOG_BRIEF,
    pack: LOG_YOUR_BODY_BRAND_PACK,
  },
};

export function resolveCampaignLanding(id: string): CampaignLanding | null {
  return Object.hasOwn(CAMPAIGN_LANDINGS, id) ? CAMPAIGN_LANDINGS[id] : null;
}

export function campaignPage(entry: CampaignLanding) {
  return renderPage(entry.brief, entry.pack);
}

/** Every rotation variant's 4:5 slides, in rotation order. */
export function campaignAdSets(entry: CampaignLanding) {
  return entry.brief.rotation.map((variant, variantIndex) => ({
    variant: variant.id,
    label: variant.label,
    slides: renderAdSlides(entry.brief, entry.pack, { size: 'portrait', variantIndex }),
  }));
}
