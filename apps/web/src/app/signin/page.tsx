import type { Metadata } from 'next';
import Image from 'next/image';
import Link from 'next/link';
import { AppleSignInButton } from '@/components/auth/AppleSignInButton';
import { safeReturnTo } from '@/lib/auth/jovie-oauth';
import { signInErrorMessage } from './sign-in-errors';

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

export default async function SignInPage({ searchParams }: SignInPageProps) {
  const params = (await searchParams) ?? {};
  const errorMessage = signInErrorMessage(params.error);
  const returnToParam = firstValue(params.returnTo);
  const returnTo = returnToParam ? safeReturnTo(returnToParam) : undefined;

  return (
    <div className="lyb-marketing bg-surface-page flex min-h-svh flex-col md:grid md:h-svh md:min-h-[640px] md:grid-cols-2">
      <div className="p-3 md:order-last md:p-5">
        <div className="relative h-[38svh] min-h-[240px] overflow-hidden rounded-3xl md:h-full">
          <Image
            src="/marketing/landing/editorial-training.webp"
            alt="Athlete looking over her shoulder in a sunlit gym"
            fill
            priority
            sizes="(min-width: 768px) 50vw, 100vw"
            className="origin-[42%_12%] scale-[1.45] object-cover md:scale-100 md:object-center"
          />
        </div>
      </div>
      <main className="flex flex-1 flex-col px-6 md:min-h-0">
        <div className="flex flex-1 justify-center pt-8 pb-10 md:items-center md:py-10">
          <div className="w-full max-w-[400px] text-center">
            <h1 className="text-primary-token font-(family-name:--font-display) text-[28px] leading-tight font-medium tracking-tight md:text-[32px]">
              Log in to LogYourBody
            </h1>
            <div className="mt-3 mb-3 flex min-h-10 items-center justify-center">
              {errorMessage ? (
                <p role="alert" className="text-error text-[13px] leading-5">
                  {errorMessage}
                </p>
              ) : null}
            </div>
            <AppleSignInButton returnTo={returnTo} />
            <Link
              href="/support"
              data-auth-cta="trouble"
              className="hover:text-primary-token focus-visible:ring-focus mt-6 inline-block rounded-sm text-[13px] text-zinc-400 transition-colors focus-visible:ring-2 focus-visible:outline-none"
            >
              Trouble signing in?
            </Link>
          </div>
        </div>
        <p className="pb-8 text-center text-[12px] leading-5 text-[#7a7a82]">
          By continuing you agree to the{' '}
          <Link
            href="/terms"
            className="hover:text-primary-token underline-offset-2 hover:underline"
          >
            Terms of Service
          </Link>{' '}
          and{' '}
          <Link
            href="/privacy"
            className="hover:text-primary-token underline-offset-2 hover:underline"
          >
            Privacy Policy
          </Link>
          .
        </p>
      </main>
    </div>
  );
}
