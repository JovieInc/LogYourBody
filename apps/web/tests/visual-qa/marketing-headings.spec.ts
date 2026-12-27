import { expect, test, type Page } from '@playwright/test';
import { PUBLIC_MARKETING_ROUTES } from '../../src/data/publicMarketingRoutes';
// Unmodified JovieInc/Jovie main apps/web/tests/e2e/utils/heading-line-limits.ts
// Git blob ef39b28ba3a0411530a40525ba3bc40decce3aef. Replace with JOV-7772 on merge.
import {
  measureLineLimits,
  EYEBROW_SELECTOR,
  HOMEPAGE_LINE_LIMITS,
} from '../e2e/utils/heading-line-limits';
import baseline from './marketing-headings.json';

async function inspect(page: Page) {
  const measured = await measureLineLimits(page, 'body');
  return page.evaluate(
    ({ measured, eyebrow, limits }) => {
      const normalize = (s: string) => s.replace(/\s+/g, ' ').trim();
      return Array.from(document.querySelectorAll('h1,h2,h3,' + eyebrow), (el) => {
        const role = el.matches(eyebrow)
          ? 'eyebrow'
          : (el.tagName.toLowerCase() as 'h1' | 'h2' | 'h3');
        const text = normalize(el.textContent ?? '');
        const style = getComputedStyle(el);
        const step = parseFloat(style.lineHeight) || parseFloat(style.fontSize) * 1.2;
        const fragments: { top: number; word: number }[] = [];
        const problems = new Set<string>();
        const walker = document.createTreeWalker(el, NodeFilter.SHOW_TEXT);
        let word = 0;
        let space = true;
        for (let node = walker.nextNode(); node; node = walker.nextNode()) {
          const content = node.textContent ?? '';
          for (const match of content.matchAll(/\s+|\S+/gu)) {
            if (!match[0].trim()) {
              space = true;
              continue;
            }
            if (space) word++;
            space = false;
            const range = document.createRange();
            range.setStart(node, match.index!);
            range.setEnd(node, match.index! + match[0].length);
            const rects = Array.from(range.getClientRects()).filter((r) => r.width && r.height);
            if (!rects.length) problems.add('hidden');
            for (const rect of rects) {
              fragments.push({ top: rect.top, word });
              if (rect.left < -1 || rect.right > innerWidth + 1 || rect.bottom + scrollY <= 0)
                problems.add('clipped');
              for (let p = node.parentElement; p; p = p.parentElement) {
                const css = getComputedStyle(p);
                if (
                  css.visibility !== 'visible' ||
                  +css.opacity === 0 ||
                  css.contentVisibility === 'hidden' ||
                  css.color === 'rgba(0, 0, 0, 0)' ||
                  css.webkitTextFillColor === 'rgba(0, 0, 0, 0)'
                )
                  problems.add('hidden');
                if (css.clipPath !== 'none' || css.clip !== 'auto') problems.add('clipped');
                if (css.overflowX === 'visible' && css.overflowY === 'visible') continue;
                const box = p.getBoundingClientRect();
                const left = box.left + p.clientLeft,
                  top = box.top + p.clientTop;
                if (
                  (css.overflowX !== 'visible' &&
                    (rect.left < left - 1 || rect.right > left + p.clientWidth + 1)) ||
                  (css.overflowY !== 'visible' &&
                    (rect.top < top - 1 || rect.bottom > top + p.clientHeight + 1))
                )
                  problems.add('clipped');
              }
            }
          }
        }
        const rows: Set<number>[] = [];
        let top = -Infinity;
        for (const f of fragments.sort((a, b) => a.top - b.top)) {
          if (f.top - top > step / 2) {
            rows.push(new Set());
            top = f.top;
          }
          rows[rows.length - 1].add(f.word);
        }
        if (!rows.length) problems.add('hidden');
        const lines = Math.max(
          rows.length,
          ...measured.filter((m) => m.text === text && m.role === role).map((m) => m.lines),
        );
        if (lines > limits[role]) problems.add(lines + ' lines');
        if (rows.length >= 2 && rows[rows.length - 1].size === 1) problems.add('orphan');
        if (parseInt(style.webkitLineClamp) < lines) problems.add('clamped');
        return { role, text, lines, problems: [...problems] };
      });
    },
    {
      measured,
      eyebrow: EYEBROW_SELECTOR + ',.mf-eyebrow,[class*="EditorialLanding_chapter"]',
      limits: HOMEPAGE_LINE_LIMITS,
    },
  );
}

test.use({ reducedMotion: 'reduce' });
test('public marketing heading budget', async ({ page }, info) => {
  test.setTimeout(480000);
  // Inter uses font-display: optional. Warm both bundled faces before navigation
  // so a cold download cannot lock the first paint to fallback metrics.
  await page.goto('/', { waitUntil: 'domcontentloaded' });
  await page.locator('main h1').waitFor();
  const loaded = await page.evaluate(async () => {
    const styles = getComputedStyle(document.body);
    return Promise.all(
      ['--font-inter', '--font-satoshi'].map(async (variable) => {
        const family = styles.getPropertyValue(variable).split(',')[0].trim();
        const faces = await document.fonts.load('500 20px ' + family);
        return faces.some((face) => face.status === 'loaded');
      }),
    );
  });
  expect(loaded).toEqual([true, true]);

  const violations: string[] = [];
  for (const route of PUBLIC_MARKETING_ROUTES) {
    expect((await page.goto(route, { waitUntil: 'domcontentloaded' }))?.status()).toBe(200);
    await expect(page.locator('main h1')).toHaveCount(1);
    for (const width of [320, 390, 768, 1440, 2560]) {
      await page.setViewportSize({ width, height: width < 768 ? 844 : 900 });
      await page.evaluate(
        () =>
          new Promise<void>((resolve) =>
            requestAnimationFrame(() => requestAnimationFrame(() => resolve())),
          ),
      );
      const headings = await inspect(page);
      for (const h of headings)
        for (const problem of h.problems)
          violations.push([route, width, h.role, h.text, problem].join(' | '));
      if (route === '/' && [390, 1440].includes(width)) {
        await page.screenshot({
          path: info.outputPath('home-' + width + '.png'),
          fullPage: true,
          style: 'nextjs-portal { display:none }',
        });
      }
    }
  }
  expect(violations.sort()).toEqual(baseline);
});

test('measures nested runs, hidden words, clipping, clamping and single-word endings', async ({
  page,
}) => {
  await page.setContent(`
    <h1>Two words<br>two more<br>last pair</h1>
    <h2>First line<br><em>one</em></h2>
    <h3>Visible <span style="display:none">missing</span></h3>
    <p data-eyebrow>first pair<br>second pair</p>
    <h2 style="white-space:nowrap;width:30px;overflow:hidden">Too wide</h2>
    <h2 style="display:-webkit-box;-webkit-box-orient:vertical;-webkit-line-clamp:1;overflow:hidden">First pair<br>second pair</h2>
    <h1 style="opacity:0">Not painted</h1>
    <h3>One pair<br>next pair<br>last pair</h3>
  `);
  const results = await inspect(page);
  for (const [i, issue] of [
    '3 lines',
    'orphan',
    'hidden',
    '2 lines',
    'clipped',
    'clamped',
    'hidden',
  ].entries())
    expect(results[i].problems).toContain(issue);
  expect(results[7].problems).toEqual([]);
});
