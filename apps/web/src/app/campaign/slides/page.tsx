import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { campaignAdSets, resolveCampaignLanding } from '@/lib/marketing/campaigns/registry';
import styles from './slides.module.css';

export const metadata: Metadata = {
  title: 'Campaign slides draft',
  robots: { index: false, follow: false, nocache: true },
};

/** Internal review sheet: every rotation set's 4:5 slides, rendered from the brief. */
export default async function CampaignSlidesPage({
  searchParams,
}: {
  searchParams: Promise<{ id?: string | string[] }>;
}) {
  const { id } = await searchParams;
  const entry = typeof id === 'string' ? resolveCampaignLanding(id) : null;
  if (!entry) notFound();
  return (
    <main className={styles.sheet}>
      {campaignAdSets(entry).map((set) => (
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
