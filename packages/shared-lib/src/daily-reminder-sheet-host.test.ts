import { readFileSync } from 'node:fs';
import { expect, it } from 'vitest';

/**
 * The reminder page has to be presented by Today itself. A presenter on
 * `MainTabView` or `ContentView` is an ancestor of the edit-entry sheet, and
 * SwiftUI then drops that presentation. Launch quality caught it in
 * `testWeightEntryPhotoImportControlsAreExcludedFromMonkeyCandidates`:
 * Edit entry was tapped, Context stayed up, and `home_v2_log_sheet` never
 * appeared.
 */
export function offerPagesHostProblem(contentView: string, today: string): string | null {
  if (/HomeV2ReminderPage|HomeV2OfferPages|DailyWeighInReminderPromptView/.test(contentView)) {
    return 'the reminder page is presented from an ancestor of Today';
  }
  const hosts = today.match(/\.modifier\(HomeV2OfferPages\(/g) ?? [];
  return hosts.length === 1 ? null : 'Today must present the offer pages exactly once';
}

const todayHost = '.modifier(HomeV2OfferPages(model: offers, weighIns: typedWeighIns))';

it('rejects a reminder page that wraps Today', () => {
  const ancestor = 'MainTabView().sheet(isPresented: $shows) { HomeV2ReminderPage() }';
  expect(offerPagesHostProblem(ancestor, todayHost)).toBe(
    'the reminder page is presented from an ancestor of Today',
  );
  expect(offerPagesHostProblem(`MainTabView()${todayHost}`, todayHost)).toBe(
    'the reminder page is presented from an ancestor of Today',
  );
});

it('accepts offer pages presented once by Today', () => {
  expect(offerPagesHostProblem('MainTabView()', todayHost)).toBeNull();
  expect(offerPagesHostProblem('MainTabView()', '')).toBe(
    'Today must present the offer pages exactly once',
  );
});

it('presents the reminder page from Today', () => {
  const read = (path: string) =>
    readFileSync(new URL(`../../../apps/ios/LogYourBody/${path}`, import.meta.url), 'utf8');
  expect(
    offerPagesHostProblem(read('ContentView.swift'), read('Views/HomeV2/HomeV2TodayView.swift')),
  ).toBeNull();
});

/** A pushed screen must own the sheet its controls present. */
function contextEditSheetHostProblem(source: string): string | null {
  const context = source
    .split('.navigationDestination(isPresented: $isHomeV2ContextPresented) {')[1]
    ?.split('.navigationDestination(isPresented: $isHomeV2EntriesPresented) {')[0];
  const visibleHost =
    /^\s*homeV2ContextView\s*\.sheet\(item: \$homeV2EditingSession(?:, onDismiss: \w+)?\) \{ session in\s*homeV2EditEntrySheet\(for: session\)/;
  if (!context || !visibleHost.test(context)) {
    return 'Context must host its edit-entry sheet on the visible navigation destination';
  }
  const presenters = [...source.matchAll(/\.sheet\s*\(\s*item\s*:\s*\$homeV2EditingSession\b/g)];
  if (presenters.length !== 1) {
    return 'Context must have exactly one edit-entry sheet presenter';
  }
  return null;
}

const contextHost = `
    .navigationDestination(isPresented: $isHomeV2ContextPresented) {
        homeV2ContextView
            .sheet(item: $homeV2EditingSession) { session in
                homeV2EditEntrySheet(for: session)
            }
    }
    .navigationDestination(isPresented: $isHomeV2EntriesPresented) {
        homeV2EntriesView
    }
`;

it('rejects the edit-entry presenter on the covered timeline root', () => {
  const sheet = `.sheet(item: $homeV2EditingSession) { session in
                homeV2EditEntrySheet(for: session)
            }`;
  expect(contextEditSheetHostProblem(sheet + contextHost.replace(sheet, ''))).toBe(
    'Context must host its edit-entry sheet on the visible navigation destination',
  );
  const rootHost = contextHost
    .replace(sheet, '')
    .replace(
      '.navigationDestination(isPresented: $isHomeV2EntriesPresented)',
      sheet + '\n.navigationDestination(isPresented: $isHomeV2EntriesPresented)',
    );
  expect(contextEditSheetHostProblem(rootHost)).toBe(
    'Context must host its edit-entry sheet on the visible navigation destination',
  );
});

it('accepts one edit-entry presenter owned by Context and rejects duplicates', () => {
  expect(contextEditSheetHostProblem(contextHost)).toBeNull();
  expect(
    contextEditSheetHostProblem(
      contextHost.replace('$homeV2EditingSession)', '$homeV2EditingSession, onDismiss: openNext)'),
    ),
  ).toBeNull();
  expect(contextEditSheetHostProblem(contextHost + contextHost)).toBe(
    'Context must have exactly one edit-entry sheet presenter',
  );
});

it.each([
  '.sheet( item: $homeV2EditingSession)',
  '.sheet(\n    item: $homeV2EditingSession\n)',
  '.sheet(item: $homeV2EditingSession, onDismiss: resetEditSession)',
])('rejects a second edit-entry presenter with alternate formatting: %s', (presenter) => {
  expect(
    contextEditSheetHostProblem(
      contextHost + `${presenter} { session in homeV2EditEntrySheet(for: session) }`,
    ),
  ).toBe('Context must have exactly one edit-entry sheet presenter');
});

it('keeps the edit-entry presenter on the visible Context destination', () => {
  const source = readFileSync(
    new URL(
      '../../../apps/ios/LogYourBody/Views/DashboardViewLiquid+PhotoTimelineHUD.swift',
      import.meta.url,
    ),
    'utf8',
  );
  expect(contextEditSheetHostProblem(source)).toBeNull();
  const turbo = JSON.parse(readFileSync(new URL('../turbo.json', import.meta.url), 'utf8'));
  expect(turbo.tasks.test.inputs).toContain('$TURBO_ROOT$/apps/ios/LogYourBody/**/*.swift');
});
