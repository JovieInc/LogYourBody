/** @jest-environment node */

import { NextRequest } from 'next/server';
import { fetchUserInfo } from '@/lib/auth/jovie-oauth';
import { neonUserDirectory } from '@/lib/neon/user-directory-adapter';
import { POST } from '../route';

jest.mock('@/lib/auth/jovie-oauth', () => ({ fetchUserInfo: jest.fn() }));
jest.mock('@/lib/neon/user-directory-adapter', () => ({
  neonUserDirectory: {
    captureAccountAdmission: jest.fn(),
  },
}));

const mockedFetchUserInfo = jest.mocked(fetchUserInfo);
const mockedDirectory = jest.mocked(neonUserDirectory);

const identity = { sub: 'jovie-user-1', phone_number: '+15551112222' };
const admission = {
  subject: identity.sub,
  ownerId: '11111111-1111-4111-8111-111111111111',
};

function request(body?: unknown) {
  return new NextRequest('http://localhost/api/auth/mobile/profile/photo', {
    method: 'POST',
    headers: {
      authorization: 'Bearer access-token',
      ...(body ? { 'content-type': 'application/json' } : {}),
    },
    body: body ? JSON.stringify(body) : undefined,
  });
}

describe('/api/auth/mobile/profile/photo', () => {
  beforeEach(() => {
    jest.clearAllMocks();
    process.env.CLOUDFLARE_ACCOUNT_ID = 'a1b2c3d4e5f607182930aabbccddeeff';
    process.env.CLOUDFLARE_R2_ACCESS_KEY_ID = 'test-r2-access-key';
    process.env.CLOUDFLARE_R2_SECRET_ACCESS_KEY = 'test-r2-secret-key';
    process.env.CLOUDFLARE_R2_BUCKET = 'lyb-progress-photos';
    process.env.CLOUDFLARE_R2_PUBLIC_BASE_URL = 'https://photos.logyourbody.com';
    mockedFetchUserInfo.mockResolvedValue(identity);
    mockedDirectory.captureAccountAdmission.mockResolvedValue(admission);
  });

  it('rejects missing bearer authentication', async () => {
    const response = await POST(new NextRequest('http://localhost/api/auth/mobile/profile/photo'));
    expect(response.status).toBe(401);
  });

  it('returns a signed ticket under the account profile folder', async () => {
    const response = await POST(request({ contentType: 'image/jpeg', byteSize: 2048 }));
    expect(response.status).toBe(200);
    const ticket = await response.json();
    expect(ticket.uploadMethod).toBe('PUT');
    expect(ticket.objectKey).toMatch(
      /^progress-photos\/jovie-user-1\/accounts\/11111111-1111-4111-8111-111111111111\/profile\/\d+\.jpg$/,
    );
    expect(ticket.photoUrl).toBe(
      `https://photos.logyourbody.com/${ticket.objectKey}`,
    );
    expect(new URL(ticket.uploadUrl).host).toBe(
      'a1b2c3d4e5f607182930aabbccddeeff.r2.cloudflarestorage.com',
    );
  });

  it('rejects unsupported content types', async () => {
    const response = await POST(request({ contentType: 'image/gif' }));
    expect(response.status).toBe(400);
    await expect(response.json()).resolves.toEqual({ error: 'invalid_photo_upload' });
  });

  it('fails closed when the account changes during ticket creation', async () => {
    mockedDirectory.captureAccountAdmission
      .mockResolvedValueOnce(admission)
      .mockResolvedValueOnce({ ...admission, ownerId: '22222222-2222-4222-8222-222222222222' });
    const response = await POST(request({ contentType: 'image/jpeg' }));
    expect(response.status).toBe(409);
    await expect(response.json()).resolves.toEqual({ error: 'account_changed' });
  });

  it('reports unavailable storage when R2 is not configured', async () => {
    delete process.env.CLOUDFLARE_R2_BUCKET;
    const response = await POST(request({ contentType: 'image/jpeg' }));
    expect(response.status).toBe(503);
    await expect(response.json()).resolves.toMatchObject({ error: 'photo_store_unavailable' });
  });
});
