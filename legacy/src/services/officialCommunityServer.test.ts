import { beforeEach, describe, expect, it, vi } from 'vitest';
import {
  LEGACY_OFFICIAL_WELCOME_CREATED_AT,
  OFFICIAL_COMMUNITY_ADMIN_USERNAME_ALT,
  OFFICIAL_COMMUNITY_CREATOR_USERNAME,
  OFFICIAL_COMMUNITY_DISPLAY_NAME,
  OFFICIAL_COMMUNITY_OFFICIAL_USERNAME,
  OFFICIAL_COMMUNITY_OWNER_ID,
  OFFICIAL_COMMUNITY_SERVER_ID,
  OFFICIAL_COMMUNITY_WELCOME_CHANNEL_ID,
  OFFICIAL_COMMUNITY_WELCOME_MESSAGE_ID,
  buildOfficialWelcomeMessage,
  clearOfficialServerOptOut,
  createOfficialCommunityServerTemplate,
  hasOptedOutOfficialServer,
  isOfficialCommunityAdmin,
  markOfficialServerOptedOut,
  mergeUserIntoOfficialServer,
  normalizeOfficialWelcomeMessage,
  removeUserFromOfficialServer,
} from './officialCommunityServer';

function setupStorage(seed: Record<string, string> = {}) {
  const store = new Map<string, string>(Object.entries(seed));
  vi.stubGlobal('localStorage', {
    getItem: (k: string) => (store.has(k) ? store.get(k)! : null),
    setItem: (k: string, v: string) => {
      store.set(k, String(v));
    },
    removeItem: (k: string) => {
      store.delete(k);
    },
    clear: () => {
      store.clear();
    },
  });
}

describe('official Spytify community server', () => {
  beforeEach(() => {
    setupStorage();
  });

  it('assigns MEMBER to regular users (allowing them to leave) and OWNER to anhdangtutien', () => {
    const memberSrv = createOfficialCommunityServerTemplate('usr_101', 'listener');
    expect(memberSrv.id).toBe(OFFICIAL_COMMUNITY_SERVER_ID);
    expect(memberSrv.is_official).toBe(true);
    expect(memberSrv.is_custom).toBe(true);
    expect(memberSrv.owner_id).toBe(OFFICIAL_COMMUNITY_OWNER_ID);
    expect(memberSrv.owner_id).not.toBe('usr_101');
    expect(memberSrv.badge).toBe('MEMBER');
    expect(memberSrv.member_ids).toContain('usr_101');
    expect(memberSrv.moderator_ids).toEqual([]);

    const creatorSrv = createOfficialCommunityServerTemplate('usr_creator', OFFICIAL_COMMUNITY_CREATOR_USERNAME);
    expect(creatorSrv.badge).toBe('OWNER');
    expect(creatorSrv.owner_id).toBe('usr_creator');
    expect(creatorSrv.moderator_ids).toEqual([]);

    // If another user created the cloud server first, anhdangtutien claims OWNER on merge
    memberSrv.moderator_ids = ['usr_creator'];
    const claimed = mergeUserIntoOfficialServer(memberSrv, 'usr_creator', OFFICIAL_COMMUNITY_CREATOR_USERNAME);
    expect(claimed.changed).toBe(true);
    expect(claimed.server?.owner_id).toBe('usr_creator');
    expect(claimed.server?.badge).toBe('OWNER');
    expect(claimed.server?.moderator_ids).toEqual([]);

    const officialAccountSrv = createOfficialCommunityServerTemplate(
      'usr_9481e0971887170122',
      OFFICIAL_COMMUNITY_OFFICIAL_USERNAME
    );
    expect(officialAccountSrv.badge).toBe('OWNER');
    expect(officialAccountSrv.owner_id).toBe('usr_9481e0971887170122');

    // spytifycorp@gmail.com account (spytifycorp / usr_9481e0971887170122) keeps OWNER badge
    // even when anhdangtutien already holds owner_id on the cloud server
    expect(isOfficialCommunityAdmin('usr_9481e0971887170122', OFFICIAL_COMMUNITY_ADMIN_USERNAME_ALT)).toBe(true);
    const officialMergedWithCreatorOwner = mergeUserIntoOfficialServer(
      claimed.server,
      'usr_9481e0971887170122',
      OFFICIAL_COMMUNITY_ADMIN_USERNAME_ALT
    );
    expect(officialMergedWithCreatorOwner.server?.badge).toBe('OWNER');
    expect(officialMergedWithCreatorOwner.server?.owner_id).toBe('usr_creator');
    expect(officialMergedWithCreatorOwner.server?.member_ids).toContain('usr_9481e0971887170122');
  });

  it('auto-joins new and existing accounts while preserving existing members and custom channels', () => {
    const freshResult = mergeUserIntoOfficialServer(null, 'usr_new_1', 'newbie');
    expect(freshResult.optedOut).toBe(false);
    expect(freshResult.changed).toBe(true);
    expect(freshResult.server?.member_ids).toContain('usr_new_1');

    const existingCloud = createOfficialCommunityServerTemplate('usr_old', 'olduser');
    existingCloud.channels.push({ id: 'ch_extra', name: 'extra-talk', type: 'text' });

    const joinExistingResult = mergeUserIntoOfficialServer(existingCloud, 'usr_second', 'friend');
    expect(joinExistingResult.optedOut).toBe(false);
    expect(joinExistingResult.changed).toBe(true);
    expect(joinExistingResult.server?.member_ids).toEqual(
      expect.arrayContaining(['usr_old', 'usr_second', 'usr_music_bot'])
    );
    expect(joinExistingResult.server?.channels.some((c) => c.id === 'ch_extra')).toBe(true);
  });

  it('respects permanent leave locally and across devices until explicitly cleared', () => {
    const server = createOfficialCommunityServerTemplate('usr_1', 'alice');
    const afterLeave = removeUserFromOfficialServer(server, 'usr_1');
    expect(afterLeave.member_ids).not.toContain('usr_1');
    expect(afterLeave.opted_out_ids).toContain('usr_1');

    // Device 2 pulls cloud record where opted_out_ids includes usr_1 -> must stay opted out
    const syncedOnDevice2 = mergeUserIntoOfficialServer(afterLeave, 'usr_1', 'alice');
    expect(syncedOnDevice2.optedOut).toBe(true);
    expect(syncedOnDevice2.server).toBeNull();
    expect(hasOptedOutOfficialServer('usr_1')).toBe(true);

    // Explicitly clearing opt-out (e.g. re-joining via invite) allows rejoining
    clearOfficialServerOptOut('usr_1');
    expect(hasOptedOutOfficialServer('usr_1')).toBe(false);
    markOfficialServerOptedOut('usr_1');
    expect(mergeUserIntoOfficialServer(null, 'usr_1', 'alice')).toEqual({
      server: null,
      optedOut: true,
      changed: false,
    });
  });

  it('builds a deterministic sincere thank-you welcome message targeted to #chào-mừng for Spytify Administration with a real timestamp', () => {
    expect(OFFICIAL_COMMUNITY_OWNER_ID).toBe('usr_9481e0971887170122');
    const msg = buildOfficialWelcomeMessage();
    expect(msg.id).toBe(OFFICIAL_COMMUNITY_WELCOME_MESSAGE_ID);
    expect(msg.server_id).toBe(OFFICIAL_COMMUNITY_SERVER_ID);
    expect(msg.channel_id).toBe(OFFICIAL_COMMUNITY_WELCOME_CHANNEL_ID);
    expect(msg.user_id).toBe('usr_9481e0971887170122');
    expect(msg.username).toBe('spytify');
    expect(msg.display_name).toBe(OFFICIAL_COMMUNITY_DISPLAY_NAME);
    expect(msg.display_name).toBe('Spytify Administration');
    expect(msg.created_at).not.toBe(LEGACY_OFFICIAL_WELCOME_CREATED_AT);
    expect(Number.isNaN(Date.parse(msg.created_at))).toBe(false);
    expect(msg.content).toContain('Cảm ơn bạn thật nhiều');
    expect(msg.content).toContain('Rời máy chủ');

    const normalizedLegacy = normalizeOfficialWelcomeMessage({
      ...msg,
      user_id: 'spytify_official_team',
      display_name: 'Spytify Official',
      created_at: LEGACY_OFFICIAL_WELCOME_CREATED_AT,
    });
    expect(normalizedLegacy.user_id).toBe('usr_9481e0971887170122');
    expect(normalizedLegacy.display_name).toBe('Spytify Administration');
    expect(normalizedLegacy.created_at).not.toBe(LEGACY_OFFICIAL_WELCOME_CREATED_AT);

    const realIso = '2026-12-10T16:00:00.000Z';
    const normalizedPreserved = normalizeOfficialWelcomeMessage({
      ...msg,
      user_id: 'spytify_official_team',
      display_name: 'Spytify Official',
      created_at: realIso,
    });
    expect(normalizedPreserved.user_id).toBe('usr_9481e0971887170122');
    expect(normalizedPreserved.display_name).toBe('Spytify Administration');
    expect(normalizedPreserved.created_at).toBe(realIso);
  });
});
