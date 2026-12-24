import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import {
  CAMPAIGN_LANDINGS,
  campaignAdSets,
  resolveCampaignLanding,
} from '@/lib/marketing/campaigns/registry';
import styles from './slides.module.css';

export const dynamicParams = false;

export const metadata: Metadata = {
  title: 'Campaign slides draft',
  robots: { index: false, follow: false, nocache: true },
};

export function generateStaticParams() {
  return Object.keys(CAMPAIGN_LANDINGS).map((campaign) => ({ campaign }));
}

/** Internal review sheet: every rotation set's 4:5 slides, rendered from the brief. */
export default async function CampaignSlidesPage({
  params,
}: {
  params: Promise<{ campaign: string }>;
}) {
  const entry = resolveCampaignLanding((await params).campaign);
  if (!entry) notFound();
  const sets = campaignAdSets(entry);
  return (
    <main className={styles.sheet}>
      {sets.map((set) => (
        <section
          key={set.variant}
          className={styles.set}
          aria-label={set.label}
          data-variant={set.variant}
        >
          {set.slides.map((html, index) => (
            <div key={index} className={styles.frame}>
              <iframe
                title={`${set.label} slide ${index + 1}`}
                srcDoc={html}
                width={1080}
                height={1350}
                className={styles.slide}
              />
            </div>
          ))}
        </section>
      ))}
    </main>
  );
}
