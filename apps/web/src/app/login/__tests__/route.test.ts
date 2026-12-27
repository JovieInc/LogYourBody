/** @jest-environment node */
import { NextRequest } from 'next/server';
import { GET as login } from '../route';
import { GET as signup } from '../../signup/route';

jest.mock('next/navigation', () => ({ redirect: jest.fn() }));
import { redirect } from 'next/navigation';

describe('legacy auth URLs forward to /signin (LYB-432)', () => {
  beforeEach(() => jest.mocked(redirect).mockClear());

  it.each([
    ['login', login],
    ['signup', signup],
  ])('/%s redirects to /signin and keeps the query string', (path, GET) => {
    GET(
      new NextRequest(
        `https://www.logyourbody.com/${path}?returnTo=%2Fsupport&error=oauth_exchange`,
      ),
    );
    expect(redirect).toHaveBeenCalledWith('/signin?returnTo=%2Fsupport&error=oauth_exchange');
  });

  it.each([
    ['login', login],
    ['signup', signup],
  ])('/%s without a query redirects to bare /signin', (path, GET) => {
    GET(new NextRequest(`https://www.logyourbody.com/${path}`));
    expect(redirect).toHaveBeenCalledWith('/signin');
  });
});
