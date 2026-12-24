type AppleSignInButtonProps = {
  returnTo?: string;
  className?: string;
};

function AppleMark() {
  return (
    <svg
      aria-hidden="true"
      viewBox="0 0 17 20"
      className="h-[15px] w-[13px] shrink-0"
      fill="currentColor"
    >
      <path d="M14.06 10.63c-.02-2.35 1.92-3.48 2.01-3.54-1.1-1.6-2.8-1.82-3.4-1.85-1.45-.15-2.83.85-3.56.85-.74 0-1.87-.83-3.07-.81-1.58.02-3.04.92-3.85 2.33-1.64 2.85-.42 7.07 1.18 9.38.78 1.13 1.71 2.4 2.93 2.36 1.18-.05 1.62-.76 3.04-.76 1.42 0 1.82.76 3.06.74 1.27-.02 2.07-1.15 2.84-2.29.9-1.31 1.27-2.59 1.29-2.65-.03-.01-2.47-.95-2.47-3.76ZM11.72 3.72c.65-.79 1.09-1.88.97-2.97-.94.04-2.07.63-2.74 1.41-.6.69-1.13 1.8-.99 2.87 1.05.08 2.12-.53 2.76-1.31Z" />
    </svg>
  );
}

/** The single LogYourBody web sign-in entry point: Apple via the Jovie-brokered OAuth flow. */
export function AppleSignInButton({ returnTo, className = '' }: AppleSignInButtonProps) {
  const href =
    returnTo && returnTo !== '/'
      ? `/api/auth/login?returnTo=${encodeURIComponent(returnTo)}`
      : '/api/auth/login';
  return (
    <a
      href={href}
      data-auth-cta="apple"
      className={`group flex h-11 w-full items-center focus-visible:outline-none ${className}`}
    >
      <span className="group-focus-visible:ring-focus group-focus-visible:ring-offset-surface-page flex h-8 w-full items-center justify-center gap-2 rounded-full bg-white px-4 text-[13px] font-medium text-black transition-colors duration-150 group-hover:bg-white/90 group-focus-visible:ring-2 group-focus-visible:ring-offset-2">
        <AppleMark />
        Continue with Apple
      </span>
    </a>
  );
}
