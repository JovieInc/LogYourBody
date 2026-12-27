/** @jest-environment node */

import { NextRequest } from 'next/server';
import { fetchUserInfo } from '@/lib/auth/jovie-oauth';
import { neonUserDirectory } from '@/lib/neon/user-directory-adapter';
import { DELETE, GET, PATCH } from '../route';

jest.mock('@/lib/auth/jovie-oauth', () => ({ fetchUserInfo: jest.fn() }));
jest.mock('@/lib/neon/user-directory-adapter', () => ({
  neonUserDirectory: {
    captureAccountAdmission: jest.fn(),
    getUser: jest.fn(),
    updateProfile: jest.fn(),
    deleteUser: jest.fn(),
  },
}));

const mockedFetchUserInfo = jest.mocked(fetchUserInfo);
const mockedDirectory = jest.mocked(neonUserDirectory);

const identity = { sub: 'jovie-user-1', phone_number: '+15551112222' };
const user = {
  subject: identity.sub,
  phoneNumber: identity.phone_number,
  email: null,
  displayName: 'Mobile User',
  avatarUrl: null,
  profileData: { height: 180, height_unit: 'cm' },
  onboardingCompletedAt: new Date('2026-07-14T20:00:00.000Z'),
  legalAcceptedAt: null,
  termsVersion: null,
  privacyVersion: null,
};

function request(method: string, body?: unknown) {
  return new NextRequest('http://localhost/api/auth/mobile/profile', {
    method,
    headers: {
      authorization: 'Bearer access-token',
      ...(body ? { 'content-type': 'application/json' } : {}),
    },
    body: body ? JSON.stringify(body) : undefined,
  });
}

describe('/api/auth/mobile/profile', () => {
  function configureR2() {
    process.env.CLOUDFLARE_ACCOUNT_ID = 'a1b2c3d4e5f607182930aabbccddeeff';
    process.env.CLOUDFLARE_R2_ACCESS_KEY_ID = 'test-r2-access-key';
    process.env.CLOUDFLARE_R2_SECRET_ACCESS_KEY = 'test-r2-secret-key';
    process.env.CLOUDFLARE_R2_BUCKET = 'lyb-progress-photos';
    process.env.CLOUDFLARE_R2_PUBLIC_BASE_URL = 'https://photos.logyourbody.com';
  }

  beforeEach(() => {
    jest.clearAllMocks();
    delete process.env.CLOUDFLARE_ACCOUNT_ID;
    delete process.env.CLOUDFLARE_R2_ACCESS_KEY_ID;
    delete process.env.CLOUDFLARE_R2_SECRET_ACCESS_KEY;
    delete process.env.CLOUDFLARE_R2_BUCKET;
    delete process.env.CLOUDFLARE_R2_PUBLIC_BASE_URL;
    mockedDirectory.captureAccountAdmission.mockResolvedValue({
      subject: identity.sub,
      ownerId: '11111111-1111-4111-8111-111111111111',
    });
  });

  it('rejects missing bearer authentication', async () => {
    const response = await GET(new NextRequest('http://localhost/api/auth/mobile/profile'));
    expect(response.status).toBe(401);
  });

  it('returns the Neon-backed product profile', async () => {
    mockedFetchUserInfo.mockResolvedValue(identity);
    mockedDirectory.getUser.mockResolvedValue(user);

    const response = await GET(request('GET'));
    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toMatchObject({
      profile: {
        id: identity.sub,
        height: 180,
        height_unit: 'cm',
        onboarding_completed: true,
      },
    });
  });

  it('validates and maps onboarding updates before persistence', async () => {
    mockedFetchUserInfo.mockResolvedValue(identity);
    mockedDirectory.updateProfile.mockResolvedValue({
      ...user,
      profileData: {
        full_name: 'Mobile User',
        date_of_birth: '1990-01-01',
        height: 180,
        height_unit: 'cm',
        gender: 'male',
        onboarding_completed: true,
      },
    });

    const response = await PATCH(
      request('PATCH', {
        fullName: 'Mobile User',
        dateOfBirth: '1990-01-01',
        height: 180,
        heightUnit: 'cm',
        gender: 'male',
        onboardingCompleted: true,
        legalAccepted: true,
      }),
    );

    expect(response.status).toBe(200);
    expect(mockedDirectory.updateProfile).toHaveBeenCalledWith(identity.sub, {
      profileData: {
        full_name: 'Mobile User',
        date_of_birth: '1990-01-01',
        height: 180,
        height_unit: 'cm',
        gender: 'male',
        onboarding_completed: true,
      },
      displayName: 'Mobile User',
      onboardingCompleted: true,
      acceptLegal: true,
      termsVersion: '2026-10-14',
      privacyVersion: '2026-10-14',
    });
  });

  it('returns the stored avatar URL', async () => {
    mockedFetchUserInfo.mockResolvedValue(identity);
    mockedDirectory.getUser.mockResolvedValue({
      ...user,
      avatarUrl:
        'https://photos.logyourbody.com/progress-photos/jovie-user-1/accounts/11111111-1111-4111-8111-111111111111/profile/1.jpg',
    });

    const response = await GET(request('GET'));
    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toMatchObject({
      profile: {
        avatar_url:
          'https://photos.logyourbody.com/progress-photos/jovie-user-1/accounts/11111111-1111-4111-8111-111111111111/profile/1.jpg',
      },
    });
  });

  it('accepts an owned profile photo URL and persists it', async () => {
    configureR2();
    mockedFetchUserInfo.mockResolvedValue(identity);
    const avatarUrl =
      'https://photos.logyourbody.com/progress-photos/jovie-user-1/accounts/11111111-1111-4111-8111-111111111111/profile/1.jpg';
    mockedDirectory.updateProfile.mockResolvedValue({ ...user, avatarUrl });

    const response = await PATCH(request('PATCH', { avatarUrl }));

    expect(response.status).toBe(200);
    expect(mockedDirectory.updateProfile).toHaveBeenCalledWith(
      identity.sub,
      expect.objectContaining({ avatarUrl }),
    );
    await expect(response.json()).resolves.toMatchObject({
      profile: { avatar_url: avatarUrl },
    });
  });

  it('rejects an avatar URL outside the account profile folder', async () => {
    configureR2();
    mockedFetchUserInfo.mockResolvedValue(identity);

    const response = await PATCH(
      request('PATCH', { avatarUrl: 'https://example.com/avatar.png' }),
    );

    expect(response.status).toBe(400);
    await expect(response.json()).resolves.toEqual({ error: 'invalid_avatar_url' });
    expect(mockedDirectory.updateProfile).not.toHaveBeenCalled();
  });

  it('deletes the Neon product principal and owned rows', async () => {
    mockedFetchUserInfo.mockResolvedValue(identity);
    const response = await DELETE(request('DELETE'));
    expect(response.status).toBe(204);
    expect(mockedDirectory.deleteUser).toHaveBeenCalledWith({
      subject: identity.sub,
      ownerId: '11111111-1111-4111-8111-111111111111',
    });
  });

  it('fails closed when Neon account deletion fails', async () => {
    mockedFetchUserInfo.mockResolvedValue(identity);
    mockedDirectory.deleteUser.mockRejectedValue(new Error('database unavailable'));

    const response = await DELETE(request('DELETE'));

    expect(response.status).toBe(500);
    await expect(response.json()).resolves.toEqual({ error: 'account_deletion_failed' });
  });
});
