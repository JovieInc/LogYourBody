import { render, screen } from '@testing-library/react';
import { AppleSignInButton } from '../AppleSignInButton';

describe('AppleSignInButton', () => {
  it('uses only the Jovie-brokered Apple flow', () => {
    render(<AppleSignInButton />);
    expect(screen.getByRole('link', { name: 'Continue with Apple' })).toHaveAttribute(
      'href',
      '/api/auth/login',
    );
    expect(screen.queryByText(/google|phone|email|password/i)).not.toBeInTheDocument();
  });

  it('encodes a non-root returnTo and omits the root default', () => {
    const { rerender } = render(<AppleSignInButton returnTo="/terms?x=1" />);
    expect(screen.getByRole('link')).toHaveAttribute(
      'href',
      '/api/auth/login?returnTo=%2Fterms%3Fx%3D1',
    );
    rerender(<AppleSignInButton returnTo="/" />);
    expect(screen.getByRole('link')).toHaveAttribute('href', '/api/auth/login');
  });
});
