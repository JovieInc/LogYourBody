import Link from 'next/link';
import { APP_CONFIG } from '@/constants/app';
import { BrandName } from './BrandName';

export function MarketingBrand() {
  return (
    <Link
      href="/"
      prefetch={false}
      aria-label={`${APP_CONFIG.appName} home`}
      className="text-primary-token focus-visible:outline-focus inline-flex min-h-11 min-w-11 items-center rounded-md focus-visible:outline-2 focus-visible:outline-offset-4"
    >
      <BrandName className="h-[17px] w-auto" />
    </Link>
  );
}
