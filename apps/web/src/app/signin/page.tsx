import type { CSSProperties } from 'react';
import type { Metadata } from 'next';
import Image from 'next/image';
import Link from 'next/link';
import { AppleSignInButton } from '@/components/auth/AppleSignInButton';
import { safeReturnTo } from '@/lib/auth/jovie-oauth';
import { signInErrorMessage } from './sign-in-errors';
import { drawerTopRatio, missingRowsOffset } from './sign-in-layout';

export const metadata: Metadata = {
  title: 'Log in',
  robots: { index: false, follow: false },
};

type SignInPageProps = {
  searchParams?: Promise<Record<string, string | string[] | undefined>>;
};

function firstValue(value: string | string[] | undefined) {
  return Array.isArray(value) ? value[0] : value;
}

const layoutVars = {
  '--signin-drawer-top': `${(drawerTopRatio() * 100).toFixed(4)}svh`,
  '--signin-missing-rows': `${missingRowsOffset()}px`,
} as CSSProperties;

export default async function SignInPage({ searchParams }: SignInPageProps) {
  const params = (await searchParams) ?? {};
  const errorMessage = signInErrorMessage(params.error);
  const returnToParam = firstValue(params.returnTo);
  const returnTo = returnToParam ? safeReturnTo(returnToParam) : undefined;

  return (
    <div
      style={layoutVars}
      className="lyb-marketing bg-surface-page relative min-h-svh lg:grid lg:h-svh lg:min-h-[640px] lg:grid-cols-2"
    >
      <div className="absolute inset-x-0 top-0 h-svh overflow-hidden lg:relative lg:order-last lg:h-auto lg:overflow-visible lg:py-4 lg:pr-4">
        <div className="relative h-full overflow-hidden lg:rounded-[20px]">
          <Image
            src="/marketing/landing/editorial-training.webp"
            alt="Athlete looking over her shoulder in a sunlit gym"
            fill
            priority
            sizes="(min-width: 1024px) 50vw, 100vw"
            className="scale-105 object-cover object-[45%_0%] opacity-62 blur-[1.5px] lg:scale-100 lg:object-center lg:opacity-100 lg:blur-none"
          />
        </div>
      </div>
      <main className="relative flex min-h-svh flex-col pt-(--signin-drawer-top) lg:min-h-0 lg:pt-0">
        <div
          data-signin-drawer
          className="flex flex-1 flex-col rounded-t-[28px] bg-[#0B0C0F] px-6 pt-7 pb-3 lg:rounded-none lg:bg-transparent lg:p-0"
        >
          <div className="lg:flex lg:flex-1 lg:items-center lg:justify-center lg:px-6 lg:pt-(--signin-missing-rows)">
            <div className="w-full text-center lg:max-w-[400px]">
              <h1 className="text-primary-token font-(family-name:--font-display) text-[26px] leading-[1.2] font-[500] tracking-tight">
                Log in to LogYourBody
              </h1>
              <div className="mt-1 flex min-h-9 items-center justify-center">
                {errorMessage ? (
                  <p role="alert" className="text-error text-[12px] leading-4">
                    {errorMessage}
                  </p>
                ) : null}
              </div>
              <div data-signin-methods className="mx-auto w-[300px] max-w-full">
                <AppleSignInButton returnTo={returnTo} />
                <div className="flex justify-end pr-4 lg:justify-center lg:pr-0">
                  <Link
                    href="/support"
                    data-auth-cta="trouble"
                    className="hover:text-primary-token focus-visible:ring-focus -mt-1.5 flex h-11 items-start rounded-sm pt-2 text-[12px] leading-4 text-zinc-400 transition-colors focus-visible:ring-2 focus-visible:outline-none lg:mt-0 lg:items-center lg:pt-0"
                  >
                    Trouble signing in?
                  </Link>
                </div>
              </div>
            </div>
          </div>
          <p className="-mx-3 mt-auto text-center text-[11px] leading-4 text-[#7a7a82] lg:pb-8 lg:whitespace-nowrap">
            By continuing you agree to the{' '}
            <Link href="/terms" className="hover:text-primary-token underline underline-offset-2">
              Terms of Service
            </Link>{' '}
            and{' '}
            <Link href="/privacy" className="hover:text-primary-token underline underline-offset-2">
              Privacy Policy
            </Link>
            .
          </p>
        </div>
      </main>
    </div>
  );
}
