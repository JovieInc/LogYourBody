const SIGN_IN_ERROR_COPY: Record<string, string> = {
  oauth_callback: 'That sign-in link expired or was opened in another browser. Please try again.',
  oauth_exchange: "We couldn't finish signing you in. Please try again.",
};

const FALLBACK_ERROR_COPY = 'Something went wrong signing you in. Please try again.';

/** Maps a callback error code to fixed copy; the raw query value is never rendered. */
export function signInErrorMessage(code: string | string[] | undefined): string | null {
  const value = Array.isArray(code) ? code[0] : code;
  if (!value) return null;
  return Object.hasOwn(SIGN_IN_ERROR_COPY, value) ? SIGN_IN_ERROR_COPY[value] : FALLBACK_ERROR_COPY;
}
