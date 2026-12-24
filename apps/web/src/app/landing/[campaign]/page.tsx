import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { CampaignLanding } from '@/app/landing/CampaignLanding';
import {
  CAMPAIGN_LANDINGS,
  campaignPage,
  resolveCampaignLanding,
} from '@/lib/marketing/campaigns/registry';

export const dynamicParams = false;

export const metadata: Metadata = {
  title: 'Campaign draft',
  robots: { index: false, follow: false, nocache: true },
};

export function generateStaticParams() {
  return Object.keys(CAMPAIGN_LANDINGS).map((campaign) => ({ campaign }));
}

export default async function CampaignLandingPage({
  params,
}: {
  params: Promise<{ campaign: string }>;
}) {
  const entry = resolveCampaignLanding((await params).campaign);
  if (!entry) notFound();
  return <CampaignLanding page={campaignPage(entry)} />;
}
