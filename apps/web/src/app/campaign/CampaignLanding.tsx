import Link from 'next/link';
import type { CampaignPage } from '@jovie/campaign';
import { WaitlistForm } from '@/app/WaitlistForm';
import foundation from '@/app/LaunchLanding.module.css';
import styles from './CampaignLanding.module.css';

/** The one component every campaign page renders through; copy comes only from the brief. */
export function CampaignLanding({ page }: { page: CampaignPage }) {
  return (
    <div
      className={`${foundation.page} ${styles.page} lyb-marketing`}
      style={{ ['--campaign-accent' as string]: page.accent }}
      data-campaign={page.id}
    >
      <header className={styles.header}>
        <Link href="/" className={styles.brand}>
          {page.brand}
        </Link>
      </header>
      <main className={styles.main}>
        <section className={styles.hero} aria-labelledby="campaign-heading">
          <h1 id="campaign-heading" className={styles.headline} aria-label={page.headline}>
            {page.headlineLines.map((line) => (
              <span key={line} className={styles.headlineLine}>
                {line}
              </span>
            ))}
          </h1>
          {page.button.hrefKind === 'waitlist' ? (
            <div id="early-access" className={styles.capture}>
              <WaitlistForm landingId="campaign_draft_v1" variant="waitlist_campaign" />
            </div>
          ) : null}
        </section>
        <section className={styles.sections}>
          {page.sections.map((section) => (
            <article key={section.id} className={styles.section}>
              <h2>{section.heading}</h2>
              <p>{section.body}</p>
            </article>
          ))}
        </section>
      </main>
    </div>
  );
}
