/** @jest-environment node */
import { readFileSync } from 'node:fs';
import path from 'node:path';
import {
  InvalidBriefError,
  renderAdSlides,
  renderPage,
  renderedText,
  validateBrief,
  type CampaignBrief,
} from '@jovie/campaign';
import { logYourBody } from '@jovieinc/product-registry';
import { PUBLIC_MARKETING_ROUTES } from '@/data/publicMarketingRoutes';
import { LOG_YOUR_BODY_BRAND_PACK as pack, LOG_YOUR_BODY_FACTS } from '../campaigns/brand-pack';
import { LOG_YOUR_BODY_DOG_BRIEF as brief } from '../campaigns/dog-brief';
import { campaignAdSets, resolveCampaignLanding } from '../campaigns/registry';
import {
  containsForbiddenIdentity,
  parseDenylist,
} from '../../../../../../scripts/lint-no-specifics.mjs';

const root = path.resolve(process.cwd(), '../..');
const codes = (candidate: CampaignBrief) => validateBrief(candidate, pack).map((e) => e.code);
const text = (html: string) => html.replace(/<style>.*?<\/style>/s, '').replace(/<[^>]+>/g, '|');

describe('LogYourBody dog campaign on the shared brief renderer (LYB-432)', () => {
  it('validates and renders three sets of six 4:5 slides', () => {
    expect(validateBrief(brief, pack)).toEqual([]);
    const sets = campaignAdSets(resolveCampaignLanding(brief.id)!);
    expect(sets.map((set) => set.variant)).toEqual(['golden', 'bulldog', 'greyhound']);
    for (const set of sets) {
      expect(set.slides).toHaveLength(6);
      expect(set.slides[0]).toContain('width:1080px;height:1350px');
    }
  });

  it('claims only available, marketable registry features', () => {
    const expected = logYourBody.features
      .filter((feature) => feature.availability === 'available' && feature.marketing)
      .map((feature) => feature.id);
    expect(LOG_YOUR_BODY_FACTS).toEqual(expected);
    expect(LOG_YOUR_BODY_FACTS).not.toContain('phase-insight');
    expect(LOG_YOUR_BODY_FACTS).not.toContain('data-export');
    expect(codes({ ...brief, facts: [...brief.facts, 'phase-insight'] })).toEqual(['unknown-fact']);
    expect(() => renderPage({ ...brief, facts: ['ai-body-scan'] }, pack)).toThrow(
      InvalidBriefError,
    );
  });

  it.each([
    ['You will lose 10 pounds.', 'guaranteed-outcome'],
    ['Start your free trial today.', 'free-trial-claim'],
    ['Track daily and lose weight.', 'no-weight-loss-promise'],
    ['Join 10k users.', 'no-results-or-counts'],
    ['Real results.', 'no-results-or-counts'],
    ['See your before and after.', 'no-before-after'],
    ['No more dad bod.', 'no-body-shaming'],
    ['Download', 'no-download-button'],
  ])('refuses %s', (line, rule) => {
    const candidate: CampaignBrief = {
      ...brief,
      page: { sections: [{ id: 'x', heading: 'Progress photos', body: line }] },
    };
    const errors = validateBrief(candidate, pack);
    expect(errors.map((e) => e.code)).toContain('claim-violation');
    expect(errors.some((e) => e.message.startsWith(rule))).toBe(true);
  });

  it('passes every rendered string through pnpm lint:knowledge no-specifics', () => {
    const entries = parseDenylist(
      readFileSync(path.join(root, 'scripts/knowledge/denylist.sha256'), 'utf8'),
    );
    for (const { text: value } of renderedText(brief))
      expect(containsForbiddenIdentity(value, entries)).toBe(false);
  });

  it('keeps every end slide to the brand pack word only', () => {
    for (const set of campaignAdSets(resolveCampaignLanding(brief.id)!)) {
      const end = set.slides[5];
      expect(
        text(end)
          .split('|')
          .filter((part) => part.trim()),
      ).toEqual(['LogYourBody']);
      expect(end).toContain('font-size:112.32px');
      expect(end).toContain('letter-spacing:-0.022em');
      expect(end).not.toMatch(/<img|<a |button/i);
    }
    const custom = {
      ...brief,
      slides: [...brief.slides.slice(0, 5), { kind: 'end', text: 'Download now' }],
    } as unknown as CampaignBrief;
    expect(codes(custom)).toContain('end-customised');
  });

  it('caps message type at slide 5 size and three lines', () => {
    const message = renderAdSlides(brief, pack)[4];
    expect(message).toContain('font-size:95.04px');
    expect(message).toContain('line-height:1.22');
    expect(
      codes({ ...brief, slides: [{ kind: 'message', sizePct: 0.1 }, { kind: 'end' }] }),
    ).toEqual(['message-too-large']);
    expect(codes({ ...brief, headline: ['a', 'b', 'c', 'd'] })).toEqual(
      expect.arrayContaining(['headline-too-long']),
    );
  });

  it('changing the brief headline changes both the ad and the page', () => {
    expect(renderPage(brief, pack).headline).toBe('Your dog has better progress photos than you.');
    const edited = { ...brief, headline: ['Your dog has', 'a fuller record', 'than you.'] };
    expect(renderPage(edited, pack).headline).toBe('Your dog has a fuller record than you.');
    const message = renderAdSlides(edited, pack)[4];
    expect(message).toContain('>a fuller record<');
    expect(message).not.toContain('better progress');
  });

  it('never mixes dogs within a set and keeps the words identical', () => {
    const sets = campaignAdSets(resolveCampaignLanding(brief.id)!);
    for (const set of sets) {
      const html = set.slides.join('');
      for (const other of ['golden', 'bulldog', 'greyhound'].filter((dog) => dog !== set.variant))
        expect(html).not.toContain(`/${other}-`);
      expect(html).toContain(`/${set.variant}-1.jpg`);
    }
    const words = sets.map((set) =>
      set.slides.map((slide) => text(slide.replace(/<img[^>]*>/g, ''))),
    );
    expect(words[1]).toEqual(words[0]);
    expect(words[2]).toEqual(words[0]);
  });

  it('keeps the draft page noindex, unlisted and out of the sitemap', async () => {
    for (const route of ['campaign/page', 'campaign/slides/page']) {
      const page = await import(`@/app/${route}`);
      expect(page.metadata.robots).toMatchObject({ index: false, follow: false });
    }
    expect(PUBLIC_MARKETING_ROUTES.some((route) => route.startsWith('/campaign'))).toBe(false);
    const { default: sitemap } = await import('@/app/sitemap');
    const urls = (await sitemap()).map((entry) => entry.url);
    expect(urls.some((url) => url.includes('/campaign'))).toBe(false);
  });
});
