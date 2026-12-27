/** @jest-environment node */

import {
  createProfilePhotoUploadTicket,
  isOwnedProfilePhotoUrl,
  profilePhotoObjectKey,
} from './r2-progress-photo-store';

const fixtureScope = { subject: 'owner-a', ownerId: '11111111-1111-4111-8111-111111111111' };

const fixtureConfig = {
  accountId: 'a1b2c3d4e5f607182930aabbccddeeff',
  accessKeyId: 'test-r2-access-key',
  secretAccessKey: 'test-r2-secret-key',
  bucket: 'lyb-progress-photos',
  publicBaseUrl: 'https://photos.logyourbody.com',
  apiHost: 'a1b2c3d4e5f607182930aabbccddeeff.r2.cloudflarestorage.com',
};

describe('profile photo object identity', () => {
  const now = new Date('2026-08-17T18:00:00.000Z');

  it('scopes profile photos to the account and a profile folder', () => {
    expect(
      profilePhotoObjectKey({
        userId: 'owner-a',
        ownerId: fixtureScope.ownerId,
        contentType: 'image/jpeg',
        now,
      }),
    ).toBe(
      'progress-photos/owner-a/accounts/11111111-1111-4111-8111-111111111111/profile/1786989600000.jpg',
    );
  });

  it('signs a profile photo PUT and accepts only the owner profile URL', () => {
    const ticket = createProfilePhotoUploadTicket({
      config: fixtureConfig,
      userId: 'owner-a',
      ownerId: fixtureScope.ownerId,
      contentType: 'image/jpeg',
      now,
    });
    expect(ticket.objectKey).toContain('/profile/1786989600000.jpg');
    expect(ticket.photoUrl).toBe(
      'https://photos.logyourbody.com/progress-photos/owner-a/accounts/11111111-1111-4111-8111-111111111111/profile/1786989600000.jpg',
    );
    expect(isOwnedProfilePhotoUrl(fixtureConfig, fixtureScope, ticket.photoUrl)).toBe(true);
    expect(
      isOwnedProfilePhotoUrl(fixtureConfig, fixtureScope, `${ticket.photoUrl}?v=1`),
    ).toBe(false);
    expect(
      isOwnedProfilePhotoUrl(
        fixtureConfig,
        fixtureScope,
        'https://photos.logyourbody.com/progress-photos/owner-a/accounts/22222222-2222-4222-8222-222222222222/profile/1.jpg',
      ),
    ).toBe(false);
    expect(
      isOwnedProfilePhotoUrl(
        fixtureConfig,
        fixtureScope,
        'https://photos.logyourbody.com/progress-photos/owner-a/accounts/11111111-1111-4111-8111-111111111111/metric_1.jpg',
      ),
    ).toBe(false);
    expect(
      isOwnedProfilePhotoUrl(fixtureConfig, fixtureScope, 'https://example.com/profile/1.jpg'),
    ).toBe(false);
  });
});
