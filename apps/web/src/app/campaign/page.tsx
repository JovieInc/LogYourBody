import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { CampaignLanding } from './CampaignLanding';
import { campaignPage, resolveCampaignLanding } from '@/lib/marketing/campaigns/registry';

export const metadata: Metadata = {
  title: 'Campaign draft',
  robots: { index: false, follow: false, nocache: true },
};

/** The one route every campaign page renders through: /campaign?id=<brief id>. */
export default async function CampaignPage({
  searchParams,
}: {
  searchParams: Promise<{ id?: string | string[] }>;
}) {
  const { id } = await searchParams;
  const entry = typeof id === 'string' ? resolveCampaignLanding(id) : null;
  if (!entry) notFound();
  return <CampaignLanding page={campaignPage(entry)} />;
}
