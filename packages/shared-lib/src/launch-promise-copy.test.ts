import { readFileSync, readdirSync } from 'node:fs';
import { describe, expect, it } from 'vitest';

const app = new URL('../../../apps/ios/LogYourBody/', import.meta.url);
const source = (path: string) => readFileSync(new URL(path, app), 'utf8');

// JovieInc/Jovie#21838, docs/product/lyb-launch-contract.md at
// 197a96ff21c53cb4ccd8f6c1e3d733058b8c1cf7. Dates guide planning, never guarantee a result.
const approved = {
  // LYB-273 adopted native sentence, 2026-10-30; legacy strings stay gated off.
  datedOutcomePromise: 'Pick a date. We build the plan backward from it and adjust every week.',
  headline: 'Your body-composition goal, planned around your next date.',
  explanation:
    'Set an outcome and a date. LogYourBody follows your photos and measurements, spots drift, and gives you one next action.',
  framing: 'Dates guide the plan. They do not guarantee a result.',
};

const launchSources = [
  'Views/LoginView.swift',
  'Views/MainTabView.swift',
  'Views/HomeV2/HomeV2OnboardingViews.swift',
  'Views/PaywallView.swift',
  'Services/LaunchJourney.swift',
  'Services/LaunchJourneyUI.swift',
  'Features/Onboarding/Components/SetupParts.swift',
  ...readdirSync(new URL('Features/Onboarding/Views/', app))
    .filter((name) => name.endsWith('.swift'))
    .map((name) => `Features/Onboarding/Views/${name}`),
];

function duplicateApprovedCopy(text: string) {
  const literals = [...text.matchAll(/"((?:\\.|[^"\\])*)"/g)].map((match) => match[1]);
  return Object.values(approved).filter(
    (copy) => literals.filter((literal) => literal === copy).length > 1,
  );
}

function resultPromises(text: string) {
  const literals = [...text.matchAll(/"((?:\\.|[^"\\])*)"/g)].map((match) => match[1]);
  return literals.filter((literal) => {
    if (Object.values(approved).includes(literal)) return false;
    const normalized = literal.normalize('NFKC').replace(/[’‘]/g, "'").replace(/[-_]/g, ' ');
    return [
      /\b(?:guarantee\w*|promise\w*)\b[^.!?]*\b(?:results?|body|weight|fat|muscle|lean)\b/i,
      /\b(?:lose|losing|lost|shed|burn\w*|drop\w*|reduc\w*)\b[^.!?]*\b(?:fat|weight|pounds?|lbs?|kg|kilograms?)\b/i,
      /\b(?:build\w*|gain\w*|grow\w*|increas\w*)\b[^.!?]*\b(?:muscle|lean mass)\b/i,
      /\b(?:reach|achieve|hit|deliver\w*)\b[^.!?]*\b(?:goal|target|body|physique|body composition)\b/i,
      /\b(?:get|become|you'll be|you will be)\b[^.!?]*\b(?:leaner|slimmer|muscular|shredded)\b/i,
      /\btransform\w*\b[^.!?]*\b(?:body|physique)\b/i,
    ].some((claim) => claim.test(normalized));
  });
}

describe('LYB-286 approved date-driven launch promise', () => {
  it('rejects approved copy duplicated by a merge outside the canonical table', () => {
    expect(duplicateApprovedCopy(launchSources.map(source).join('\n'))).toEqual([]);
  });

  it.each(Object.values(approved))('detects a restored legacy copy constant: %s', (copy) => {
    const merged = `${launchSources.map(source).join('\n')}\nstatic let legacyCopy = "${copy}"`;
    expect(duplicateApprovedCopy(merged)).toContain(copy);
  });

  it('keeps the app copy table exactly equal to the approved strings', () => {
    const table = source('Services/LaunchJourney.swift').match(
      /enum LaunchPromiseCopy \{([^}]+)\}/,
    )?.[1];
    expect(table).toBeDefined();
    const entries = [...(table ?? '').matchAll(/static let (\w+)\s*=\s*"([^"]+)"/g)];
    expect(Object.fromEntries(entries.map((entry) => [entry[1], entry[2]]))).toEqual(approved);
  });

  // LYB-432 changes LYB-286 on the sign-in screen only: it names the app and leaves the promise to later screens.
  it('titles sign-in with the app name and never restates the promise there', () => {
    const signIn = source('Views/LoginView.swift');
    expect(signIn).toContain('static let title = "Log in to \\(ProductRegistry.appName)"');
    expect(signIn).toContain('Text(SignInCopy.title)');
    expect(signIn).not.toContain('LaunchPromiseCopy');
    expect(source('Views/HomeV2/HomeV2OnboardingViews.swift')).not.toContain('LaunchPromiseCopy');
  });

  // The redrawn first data screen (2026-12-27) opens on what the app shows, not on the plan promise.
  // The date editor keeps the promise, and the no-result-promise check below covers the setup words too.
  it('opens the first data screen on its own headline and keeps the table on the date editor', () => {
    const firstData = source('Features/Onboarding/Views/BodyScoreHookView.swift');
    expect(source('Features/Onboarding/Components/SetupParts.swift')).toContain(
      'static let startTitle = "See your body change, week by week"',
    );
    expect(firstData).toContain('SetupHeadline(title: SetupCopy.startTitle');
    expect(source('Features/Onboarding/Views/BodyScoreHookView.swift')).toMatch(
      /title:\s*showsSavedOutcome\s*\?\s*"Your outcome and date"\s*:\s*LaunchPromiseCopy\.datedOutcomePromise/,
    );
    const ask = source('Views/MainTabView.swift');
    expect(ask).toMatch(/@State private var messages: \[ChatMessage\] = \[\]/);
    expect(ask).not.toContain('LaunchPromiseCopy');
    expect(ask).not.toContain('.welcome');
    expect(ask).not.toContain('chat-welcome');
    for (const copy of Object.values(approved)) expect(ask).not.toContain(copy);
    expect(source('Services/LaunchJourneyUI.swift')).toContain('Text(LaunchPromiseCopy.framing)');
    expect(source('Services/LaunchJourney.swift')).toContain(
      'Action(title: "Set an outcome and a date", detail: LaunchPromiseCopy.explanation)',
    );
  });

  it('has no other launch string promising a body-composition result', () => {
    for (const path of launchSources) {
      expect(resultPromises(source(path)), path).toEqual([]);
    }
  });

  it.each([
    'You will lose fat by your date.',
    'Build muscle by your next shoot.',
    "You'll be leaner by summer.",
    'Reach your body-composition goal on time.',
    'Guaranteed results by your date.',
    'Transform your body before travel.',
  ])('rejects a result promise added to a launch screen: %s', (claim) => {
    const screen = `${source('Views/LoginView.swift')}\nText("${claim}")`;
    expect(resultPromises(screen)).toContain(claim);
  });
});
