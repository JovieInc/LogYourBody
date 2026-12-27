import { render, screen } from '@testing-library/react';

jest.mock('server-only', () => ({}));
jest.mock('next/image', () => ({
  __esModule: true,
  // eslint-disable-next-line @next/next/no-img-element, jsx-a11y/alt-text
  default: ({ fill: _fill, priority: _priority, ...props }: Record<string, unknown>) => (
    <img {...props} />
  ),
}));

import SignInPage, { metadata } from '../page';

async function renderSignIn(params: Record<string, string | string[]> = {}) {
  render(await SignInPage({ searchParams: Promise.resolve(params) }));
}

// LYB-432 deliberately replaces the LYB-100 "no sign-in page" contract: failed
// OAuth callbacks land here and need a real LogYourBody login page.
describe('/signin page (LYB-432)', () => {
  it('renders the login page with the Apple button and no dead providers', async () => {
    await renderSignIn();
    expect(
      screen.getByRole('heading', { level: 1, name: 'Log in to LogYourBody' }),
    ).toBeInTheDocument();
    expect(screen.getByRole('link', { name: 'Continue with Apple' })).toHaveAttribute(
      'href',
      '/api/auth/login',
    );
    expect(screen.queryByText(/google|continue with email|password/i)).not.toBeInTheDocument();
    expect(screen.queryByRole('alert')).not.toBeInTheDocument();
  });

  it.each([
    [
      'oauth_callback',
      'That sign-in link expired or was opened in another browser. Please try again.',
    ],
    ['oauth_exchange', "We couldn't finish signing you in. Please try again."],
  ])('explains the %s failure in plain words', async (code, copy) => {
    await renderSignIn({ error: code });
    expect(screen.getByRole('alert')).toHaveTextContent(copy);
  });

  it('shows generic copy for unknown codes without echoing the query value', async () => {
    const hostile = '<script>alert(1)</script>Call 555-0100';
    await renderSignIn({ error: hostile });
    expect(screen.getByRole('alert')).toHaveTextContent(
      'Something went wrong signing you in. Please try again.',
    );
    expect(document.body.textContent).not.toContain('555-0100');
    expect(document.body.innerHTML).not.toContain('alert(1)');
  });

  it('treats prototype keys as unknown codes', async () => {
    await renderSignIn({ error: 'constructor' });
    expect(screen.getByRole('alert')).toHaveTextContent(
      'Something went wrong signing you in. Please try again.',
    );
  });

  it('forwards only a safe returnTo to the login route', async () => {
    await renderSignIn({ returnTo: '/support' });
    expect(screen.getByRole('link', { name: 'Continue with Apple' })).toHaveAttribute(
      'href',
      '/api/auth/login?returnTo=%2Fsupport',
    );
  });

  it.each(['https://evil.example/', '//evil.example', '/api/auth/logout'])(
    'drops unsafe returnTo %s',
    async (returnTo) => {
      await renderSignIn({ returnTo });
      expect(screen.getByRole('link', { name: 'Continue with Apple' })).toHaveAttribute(
        'href',
        '/api/auth/login',
      );
    },
  );

  it('links trouble, terms and privacy', async () => {
    await renderSignIn();
    const trouble = screen.getByRole('link', { name: 'Trouble signing in?' });
    expect(trouble).toHaveAttribute('href', '/support');
    expect(trouble).toHaveAttribute('data-auth-cta', 'trouble');
    expect(screen.getByRole('link', { name: 'Terms of Service' })).toHaveAttribute(
      'href',
      '/terms',
    );
    expect(screen.getByRole('link', { name: 'Privacy Policy' })).toHaveAttribute(
      'href',
      '/privacy',
    );
  });

  it('is titled and kept out of search indexes', () => {
    expect(metadata.title).toBe('Log in');
    expect(metadata.robots).toEqual({ index: false, follow: false });
  });
});
