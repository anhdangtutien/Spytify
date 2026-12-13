import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
// @ts-expect-error ESM serverless helper without TypeScript declarations
import * as sec from '../../api/_security.js';
// @ts-expect-error ESM serverless endpoint without TypeScript declarations
import accountHandler, * as accountHelpers from '../../api/account.js';
// @ts-expect-error ESM serverless endpoint without TypeScript declarations
import livekitTokenHandler, * as livekitHelpers from '../../api/livekit-token.js';
// @ts-expect-error ESM serverless endpoint without TypeScript declarations
import communityHandler, * as communityHelpers from '../../api/community.js';
// @ts-expect-error ESM serverless endpoint without TypeScript declarations
import adminConfigHandler, * as adminConfigHelpers from '../../api/admin-config.js';
// @ts-expect-error ESM serverless endpoint without TypeScript declarations
import r2UploadHandler from '../../api/r2-upload.js';
// @ts-expect-error ESM serverless endpoint without TypeScript declarations
import authSessionHandler from '../../api/auth-session.js';
// @ts-expect-error ESM serverless endpoint without TypeScript declarations
import libraryHandler from '../../api/library.js';
// @ts-expect-error ESM serverless endpoint without TypeScript declarations
import supportTicketHandler from '../../api/support-ticket.js';
// @ts-expect-error ESM serverless endpoint without TypeScript declarations
import catalogHandler from '../../api/catalog.js';
// @ts-expect-error ESM serverless endpoint without TypeScript declarations
import ytSearchHandler from '../../api/yt-search.js';
import livekitSource from './livekit.ts?raw';
import remoteConfigSource from './remoteConfigListener.ts?raw';
import { isTrustedReleaseDownloadUrl } from './updater';
import supabaseSource from './supabase.ts?raw';
import tauriWebShimSource from './tauriWebShim.ts?raw';
import authModalSource from '../components/AuthModal.tsx?raw';
import profileViewSource from '../components/ProfileView.tsx?raw';
import communityViewSource from '../components/CommunityView.tsx?raw';
import dbRsSource from '../../src-tauri/src/db.rs?raw';
import hardeningSqlSource from '../../supabase_security_hardening.sql?raw';
import hardeningPhase3SqlSource from '../../supabase_security_hardening_phase3.sql?raw';
import hardeningPhase4SqlSource from '../../supabase_security_hardening_phase4.sql?raw';
import rootSecuritySource from '../../api/_security.js?raw';
import siteSecuritySource from '../../website/api/_security.js?raw';
import rootAccountSource from '../../api/account.js?raw';
import siteAccountSource from '../../website/api/account.js?raw';
import rootCommunitySource from '../../api/community.js?raw';
import siteCommunitySource from '../../website/api/community.js?raw';
import rootAdminConfigSource from '../../api/admin-config.js?raw';
import siteAdminConfigSource from '../../website/api/admin-config.js?raw';
import rootLibrarySource from '../../api/library.js?raw';
import siteLibrarySource from '../../website/api/library.js?raw';
import rootSupportTicketSource from '../../api/support-ticket.js?raw';
import siteSupportTicketSource from '../../website/api/support-ticket.js?raw';
import rootAuthSessionSource from '../../api/auth-session.js?raw';
import siteAuthSessionSource from '../../website/api/auth-session.js?raw';
import rootLivekitTokenSource from '../../api/livekit-token.js?raw';
import siteLivekitTokenSource from '../../website/api/livekit-token.js?raw';
import rootR2Source from '../../api/r2-upload.js?raw';
import siteR2Source from '../../website/api/r2-upload.js?raw';
import rootYtSearchSource from '../../api/yt-search.js?raw';
import siteYtSearchSource from '../../website/api/yt-search.js?raw';
import rootYtStreamSource from '../../api/yt-stream.js?raw';
import siteYtStreamSource from '../../website/api/yt-stream.js?raw';
import rootVercelJson from '../../vercel.json?raw';
import websiteVercelJson from '../../website/vercel.json?raw';

const {
  applyCors,
  buildSupabaseRestHeaders,
  checkRateLimit,
  isAllowedOrigin,
  isAllowedReferer,
  resetRateLimiterForTests,
  signLiveKitJwt,
  signSpytifySessionToken,
  verifySpytifySessionToken,
} = sec;

const { hashPasswordSha256, sanitizePublicProfile, verifyTotpCode } = accountHelpers;

const nodeEnv = (): Record<string, string | undefined> =>
  ((globalThis as any).process?.env ?? {}) as Record<string, string | undefined>;

function createMockRes() {
  const headers: Record<string, string> = {};
  let bodyText = '';
  return {
    statusCode: 200,
    headers,
    setHeader(key: string, value: string) {
      headers[key] = value;
    },
    getHeader(key: string) {
      return headers[key];
    },
    end(chunk?: string) {
      if (chunk) bodyText += String(chunk);
    },
    json() {
      return bodyText ? JSON.parse(bodyText) : null;
    },
  };
}

function decodeBase64Url(segment: string): string {
  const padded = segment.replace(/-/g, '+').replace(/_/g, '/');
  const padLen = (4 - (padded.length % 4)) % 4;
  const bin = atob(padded + '='.repeat(padLen));
  const bytes = Uint8Array.from(bin, (c) => c.charCodeAt(0));
  return new TextDecoder().decode(bytes);
}

async function signHs256Base64Url(secret: string, signingInput: string): Promise<string> {
  const enc = new TextEncoder();
  const key = await globalThis.crypto.subtle.importKey(
    'raw',
    enc.encode(secret),
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['sign']
  );
  const sigBuf = await globalThis.crypto.subtle.sign('HMAC', key, enc.encode(signingInput));
  const sigBytes = new Uint8Array(sigBuf);
  let bin = '';
  for (let i = 0; i < sigBytes.length; i++) {
    bin += String.fromCharCode(sigBytes[i]);
  }
  return btoa(bin).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/g, '');
}

async function computeTestTotp(secretBase32: string, nowMs: number): Promise<string> {
  const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
  const cleaned = secretBase32.toUpperCase().replace(/[^A-Z2-7]/g, '');
  let bits = 0;
  let value = 0;
  const bytes: number[] = [];
  for (const ch of cleaned) {
    value = (value << 5) | alphabet.indexOf(ch);
    bits += 5;
    if (bits >= 8) {
      bytes.push((value >>> (bits - 8)) & 0xff);
      bits -= 8;
    }
  }
  const step = Math.floor(nowMs / 1000 / 30);
  const counter = new Uint8Array(8);
  new DataView(counter.buffer).setBigUint64(0, BigInt(step), false);
  const key = await globalThis.crypto.subtle.importKey(
    'raw',
    new Uint8Array(bytes),
    { name: 'HMAC', hash: 'SHA-1' },
    false,
    ['sign']
  );
  const hmac = new Uint8Array(await globalThis.crypto.subtle.sign('HMAC', key, counter));
  const offset = hmac[hmac.length - 1] & 0x0f;
  const bin =
    ((hmac[offset] & 0x7f) << 24) |
    ((hmac[offset + 1] & 0xff) << 16) |
    ((hmac[offset + 2] & 0xff) << 8) |
    (hmac[offset + 3] & 0xff);
  return String(bin % 1_000_000).padStart(6, '0');
}

describe('Serverless API, Account Security & Password Hygiene', () => {
  const savedEnv: Record<string, string | undefined> = { ...nodeEnv() };

  beforeEach(() => {
    resetRateLimiterForTests();
    vi.restoreAllMocks();
    const env = nodeEnv();
    for (const k of Object.keys(env)) {
      if (!(k in savedEnv)) delete env[k];
    }
    Object.assign(env, savedEnv);
    delete env.LIVEKIT_POOLS_JSON;
    delete env.LIVEKIT_URL;
    delete env.LIVEKIT_API_KEY;
    delete env.LIVEKIT_API_SECRET;
    delete env.LIVEKIT_BACKUP_URL;
    delete env.LIVEKIT_BACKUP_API_KEY;
    delete env.LIVEKIT_BACKUP_API_SECRET;
    delete env.R2_ACCOUNT_ID;
    delete env.R2_ACCESS_KEY_ID;
    delete env.R2_SECRET_ACCESS_KEY;
    delete env.R2_BUCKET;
    delete env.R2_PUBLIC_URL;
    delete env.R2_UPLOAD_SECRET;
    delete env.SPYTIFY_SESSION_SECRET;
    delete env.SUPABASE_SERVICE_ROLE_KEY;
  });

  afterEach(() => {
    const env = nodeEnv();
    for (const k of Object.keys(env)) {
      if (!(k in savedEnv)) delete env[k];
    }
    Object.assign(env, savedEnv);
  });

  it('validates allowed origins strictly and blocks disallowed CORS requests with 403', () => {
    expect(isAllowedOrigin('https://www.spytify.stream')).toBe(true);
    expect(isAllowedOrigin('https://spytify.stream')).toBe(true);
    expect(isAllowedOrigin('http://tauri.localhost')).toBe(true);
    expect(isAllowedOrigin('https://tauri.localhost')).toBe(true);
    expect(isAllowedOrigin('http://localhost:5173')).toBe(true);
    expect(isAllowedOrigin('https://evil-clone.vercel.app')).toBe(false);
    expect(isAllowedOrigin('https://spytify.stream.evil.com')).toBe(false);

    const blockedRes = createMockRes();
    const blocked = applyCors(
      { method: 'POST', headers: { origin: 'https://attacker.example' } },
      blockedRes
    );
    expect(blocked).toEqual({ allowed: false, handled: true });
    expect(blockedRes.statusCode).toBe(403);

    const allowedRes = createMockRes();
    const allowed = applyCors(
      { method: 'OPTIONS', headers: { origin: 'https://www.spytify.stream' } },
      allowedRes
    );
    expect(allowed).toEqual({ allowed: true, handled: true });
    expect(allowedRes.statusCode).toBe(204);
    expect(allowedRes.getHeader('Access-Control-Allow-Origin')).toBe('https://www.spytify.stream');

    expect(isAllowedReferer({ headers: { referer: 'https://www.spytify.stream/app/' } })).toBe(true);
    expect(isAllowedReferer({ headers: { referer: 'https://pirate-site.com/embed' } })).toBe(false);
    expect(isAllowedReferer({ headers: {} })).toBe(true);
  });

  it('enforces sliding-window rate limits with Retry-After and clean reset', () => {
    const req = { headers: { 'cf-connecting-ip': '203.0.113.10' } };

    for (let i = 0; i < 3; i++) {
      const res = createMockRes();
      expect(checkRateLimit(req, res, { bucket: 'test_rl', limit: 3, windowMs: 60_000 })).toBe(true);
      expect(res.getHeader('X-RateLimit-Limit')).toBe('3');
      expect(res.getHeader('X-RateLimit-Remaining')).toBe(String(2 - i));
    }

    const overflowRes = createMockRes();
    expect(checkRateLimit(req, overflowRes, { bucket: 'test_rl', limit: 3, windowMs: 60_000 })).toBe(false);
    expect(overflowRes.statusCode).toBe(429);
    expect(Number(overflowRes.getHeader('Retry-After'))).toBeGreaterThanOrEqual(1);

    resetRateLimiterForTests();
    const afterResetRes = createMockRes();
    expect(checkRateLimit(req, afterResetRes, { bucket: 'test_rl', limit: 3, windowMs: 60_000 })).toBe(true);
  });

  it('signs and verifies HMAC-SHA256 Spytify session tokens and rejects tampering or expiry', () => {
    const token = signSpytifySessionToken({
      userId: 'usr_abc123',
      username: 'anhdangtutien',
      secret: 'super-secret-key',
      ttlSec: 600,
      nowSec: 1_700_000_000,
    });

    expect(token.startsWith('spytify_v1.')).toBe(true);
    const verified = verifySpytifySessionToken(token, 'super-secret-key', 1_700_000_100);
    expect(verified?.sub).toBe('usr_abc123');
    expect(verified?.username).toBe('anhdangtutien');

    const parts = token.split('.');
    const tampered = `${parts[0]}.${parts[1]}.deadbeef`;
    expect(verifySpytifySessionToken(tampered, 'super-secret-key', 1_700_000_100)).toBeNull();
    expect(verifySpytifySessionToken(token, 'super-secret-key', 1_700_000_700)).toBeNull();
  });

  it('signs valid HS256 LiveKit JWTs with 1h TTL and required room grants', async () => {
    const jwt = signLiveKitJwt({
      apiKey: 'API_KEY_TEST',
      apiSecret: 'LIVEKIT_SECRET_TEST',
      identity: 'usr_123',
      name: 'Operative',
      roomName: 'spytify_dm_dm_1',
      nowSec: 1_700_000_000,
    });

    const parts = jwt.split('.');
    expect(parts).toHaveLength(3);
    const header = JSON.parse(decodeBase64Url(parts[0]));
    const payload = JSON.parse(decodeBase64Url(parts[1]));

    expect(header).toEqual({ alg: 'HS256', typ: 'JWT' });
    expect(payload.iss).toBe('API_KEY_TEST');
    expect(payload.sub).toBe('usr_123');
    expect(payload.name).toBe('Operative');
    expect(payload.exp - payload.nbf).toBe(3605);
    expect(payload.video).toEqual({
      room: 'spytify_dm_dm_1',
      roomJoin: true,
      canPublish: true,
      canSubscribe: true,
      canPublishData: true,
    });

    const expectedSig = await signHs256Base64Url('LIVEKIT_SECRET_TEST', `${parts[0]}.${parts[1]}`);
    expect(parts[2]).toBe(expectedSig);
  });

  it('enforces auth, room validation, config checks, and token issuance in api/livekit-token.js', async () => {
    const env = nodeEnv();
    env.SPYTIFY_SESSION_SECRET = 'session-secret-xyz';
    const sessionToken = signSpytifySessionToken({
      userId: 'usr_real_owner',
      username: 'owner',
      secret: 'session-secret-xyz',
    });

    const res401 = createMockRes();
    await livekitTokenHandler(
      {
        method: 'POST',
        headers: { origin: 'https://www.spytify.stream' },
        body: { roomName: 'spytify_dm_room1' },
      },
      res401
    );
    expect(res401.statusCode).toBe(401);

    const res400 = createMockRes();
    await livekitTokenHandler(
      {
        method: 'POST',
        headers: {
          origin: 'https://www.spytify.stream',
          authorization: `Bearer ${sessionToken}`,
        },
        body: { roomName: 'arbitrary_external_room' },
      },
      res400
    );
    expect(res400.statusCode).toBe(400);

    const res503 = createMockRes();
    await livekitTokenHandler(
      {
        method: 'POST',
        headers: {
          origin: 'https://www.spytify.stream',
          authorization: `Bearer ${sessionToken}`,
        },
        body: { roomName: 'spytify_dm_dm_voice_dm_usr_other_usr_real_owner' },
      },
      res503
    );
    expect(res503.statusCode).toBe(503);

    env.LIVEKIT_URL = 'wss://primary.livekit.cloud';
    env.LIVEKIT_API_KEY = 'API_SERVER_KEY';
    env.LIVEKIT_API_SECRET = 'API_SERVER_SECRET';

    // Intruder trying to join someone else's DM voice room is rejected with 403
    const resDm403 = createMockRes();
    await livekitTokenHandler(
      {
        method: 'POST',
        headers: {
          origin: 'https://www.spytify.stream',
          authorization: `Bearer ${sessionToken}`,
        },
        body: {
          roomName: 'spytify_dm_dm_voice_dm_usr_victim1_usr_victim2',
          participantId: 'usr_victim1',
        },
      },
      resDm403
    );
    expect(resDm403.statusCode).toBe(403);

    // Authorized DM participant gets 200 with server-verified identity
    const res200 = createMockRes();
    await livekitTokenHandler(
      {
        method: 'POST',
        headers: {
          origin: 'https://www.spytify.stream',
          authorization: `Bearer ${sessionToken}`,
        },
        body: {
          roomName: 'spytify_dm_dm_voice_dm_usr_other_usr_real_owner',
          participantId: 'usr_spoofed_victim',
          participantName: 'Real User',
        },
      },
      res200
    );
    expect(res200.statusCode).toBe(200);
    const body = res200.json();
    expect(body.ok).toBe(true);
    expect(body.serverUrl).toBe('wss://primary.livekit.cloud');
    expect(body.identity).toBe('usr_real_owner');
    const claims = JSON.parse(decodeBase64Url(body.token.split('.')[1]));
    expect(claims.sub).toBe('usr_real_owner');

    // Private server voice authorization rejects non-members & kicked users and admits members
    const privSrv = {
      id: 'srv_priv1',
      owner_id: 'usr_owner',
      member_ids: ['usr_owner', 'usr_member1'],
      moderator_ids: [],
      kicked_ids: ['usr_banned'],
    };
    const nonMemberCheck = await livekitHelpers.authorizeLiveKitRoomAccess({
      roomName: 'spytify_srv_srv_priv1_ch_vc1',
      userId: 'usr_stranger',
      serverId: 'srv_priv1',
      fetchServerRecord: async () => privSrv,
    });
    expect(nonMemberCheck.ok).toBe(false);

    const kickedCheck = await livekitHelpers.authorizeLiveKitRoomAccess({
      roomName: 'spytify_srv_srv_priv1_ch_vc1',
      userId: 'usr_banned',
      serverId: 'srv_priv1',
      fetchServerRecord: async () => privSrv,
    });
    expect(kickedCheck.ok).toBe(false);

    const memberCheck = await livekitHelpers.authorizeLiveKitRoomAccess({
      roomName: 'spytify_srv_srv_priv1_ch_vc1',
      userId: 'usr_member1',
      serverId: 'srv_priv1',
      fetchServerRecord: async () => privSrv,
    });
    expect(memberCheck.ok).toBe(true);
  });

  it('enforces CORS, caller auth, and user-bound avatar scope in api/r2-upload.js', async () => {
    const env = nodeEnv();
    env.SPYTIFY_SESSION_SECRET = 'r2-session-secret';

    const res403 = createMockRes();
    await r2UploadHandler(
      {
        method: 'POST',
        headers: { origin: 'https://bad-actor.example' },
        body: {},
      },
      res403
    );
    expect(res403.statusCode).toBe(403);

    const res401 = createMockRes();
    await r2UploadHandler(
      {
        method: 'POST',
        headers: { origin: 'https://www.spytify.stream' },
        body: {},
      },
      res401
    );
    expect(res401.statusCode).toBe(401);

    env.R2_ACCOUNT_ID = 'acc123';
    env.R2_ACCESS_KEY_ID = 'key123';
    env.R2_SECRET_ACCESS_KEY = 'secret123';
    env.R2_BUCKET = 'spytify-media';
    env.R2_PUBLIC_URL = 'https://cdn.spytify.stream';

    const fetchMock = vi.fn().mockResolvedValueOnce({
      ok: true,
      status: 200,
      text: async () => '',
    });
    vi.stubGlobal('fetch', fetchMock);

    const sessionToken = signSpytifySessionToken({
      userId: 'usr_verified_42',
      username: 'verified42',
      secret: 'r2-session-secret',
    });

    const res200 = createMockRes();
    await r2UploadHandler(
      {
        method: 'POST',
        headers: {
          origin: 'https://www.spytify.stream',
          authorization: `Bearer ${sessionToken}`,
        },
        body: {
          folder: 'avatars',
          scope: 'usr_someone_else',
          dataUrl: 'data:image/webp;base64,UklGRh4AAABXRUJQVlA4',
        },
      },
      res200
    );
    expect(res200.statusCode).toBe(200);
    const body = res200.json();
    expect(body.ok).toBe(true);
    expect(body.key.startsWith('avatars/usr_verified_42/')).toBe(true);
    expect(body.url.startsWith('https://cdn.spytify.stream/avatars/usr_verified_42/')).toBe(true);
  });

  it('sanitizes public profiles and validates RFC 6238 TOTP codes cleanly', async () => {
    const sanitized = sanitizePublicProfile({
      id: 'usr_1',
      username: 'tester',
      display_name: 'Tester',
      avatar: 'https://cdn.spytify.stream/avatars/usr_1/1.webp',
      password_hash: 'deadbeef',
      salt: 'secret-salt',
      two_factor_secret: 'JBSWY3DPEHPK3PXP',
      password_cipher: 'v1:1234',
      google_id: 'gid_999',
      email: 'private@example.com',
    });

    expect(sanitized).toEqual({
      id: 'usr_1',
      username: 'tester',
      display_name: 'Tester',
      avatar: 'https://cdn.spytify.stream/avatars/usr_1/1.webp',
    });

    const secret = 'JBSWY3DPEHPK3PXP';
    const now = 1_700_000_000_000;
    const expectedCode = await computeTestTotp(secret, now);
    expect(verifyTotpCode(secret, expectedCode, now)).toBe(true);
    expect(verifyTotpCode(secret, '000000', now)).toBe(false);
  });

  it('secures api/account.js operations with auth, service key checks, and non-leaky login', async () => {
    const res503 = createMockRes();
    await accountHandler(
      {
        method: 'POST',
        headers: { origin: 'https://www.spytify.stream' },
        body: { action: 'login', identifier: 'alice', password: 'secret' },
      },
      res503
    );
    expect(res503.statusCode).toBe(503);

    const env = nodeEnv();
    env.SUPABASE_SERVICE_ROLE_KEY = 'srv-role-secret';
    env.SPYTIFY_SESSION_SECRET = 'acct-session-secret';

    const salt = 'salt-uuid-123';
    const hash = hashPasswordSha256('MyStrongPass123!', salt);
    const aliceProfileRow = {
      id: 'usr_alice_1',
      username: 'alice',
      display_name: 'Alice',
      email: 'alice@example.com',
      password_hash: hash,
      salt,
      two_factor_enabled: true,
      two_factor_secret: 'JBSWY3DPEHPK3PXP',
      two_factor_scope: 'both',
    };
    const fetchMock = vi.fn().mockImplementation(async (url: string, opts?: any) => {
      if (opts?.method === 'PATCH') {
        return { ok: true, status: 200, text: async () => '' };
      }
      if (String(url).includes('spytify_profiles')) {
        return { ok: true, status: 200, text: async () => JSON.stringify([aliceProfileRow]) };
      }
      return { ok: true, status: 200, text: async () => '[]' };
    });
    vi.stubGlobal('fetch', fetchMock);

    const loginRes = createMockRes();
    await accountHandler(
      {
        method: 'POST',
        headers: { origin: 'https://www.spytify.stream' },
        body: { action: 'login', identifier: 'alice', password: 'MyStrongPass123!' },
      },
      loginRes
    );
    expect(loginRes.statusCode).toBe(200);
    const loginBody = loginRes.json();
    expect(loginBody.ok).toBe(true);
    // 2FA-enabled users must NOT receive a full spytify_v1 session token before 2FA verification
    expect(loginBody.requires2fa).toBe(true);
    expect(loginBody.token).toBeNull();
    expect(loginBody.twoFactorChallengeToken.startsWith('spytify_2fa_v1.')).toBe(true);
    expect(loginBody.profile.id).toBe('usr_alice_1');
    expect(loginBody.profile.password_hash).toBeUndefined();
    expect(loginBody.profile.salt).toBeUndefined();
    expect(loginBody.profile.two_factor_secret).toBeUndefined();
    expect(loginBody.twoFactorEnabled).toBe(true);

    // Completing verify_2fa with the challengeToken mints the full spytify_v1 session token
    const validAliceTotp = await computeTestTotp('JBSWY3DPEHPK3PXP', Date.now());
    const verRes = createMockRes();
    await accountHandler(
      {
        method: 'POST',
        headers: { origin: 'https://www.spytify.stream' },
        body: {
          action: 'verify_2fa',
          userId: 'usr_alice_1',
          code: validAliceTotp,
          challengeToken: loginBody.twoFactorChallengeToken,
        },
      },
      verRes
    );
    expect(verRes.statusCode).toBe(200);
    expect(verRes.json().valid).toBe(true);
    expect(verRes.json().token.startsWith('spytify_v1.')).toBe(true);

    // Unauthenticated sensitive endpoints reject cleanly with 401
    for (const action of ['get_security_status', 'update_profile', 'reset_password']) {
      const res401 = createMockRes();
      await accountHandler(
        {
          method: 'POST',
          headers: { origin: 'https://www.spytify.stream' },
          body: { action, userId: 'usr_alice_1', newPassword: 'hackedpassword' },
        },
        res401
      );
      expect(res401.statusCode).toBe(401);
    }
  });

  it('keeps api/* mirrored to website/api/* and removes reversible password storage and secret leaks', () => {
    expect(rootSecuritySource).toBe(siteSecuritySource);
    expect(rootAccountSource).toBe(siteAccountSource);
    expect(rootCommunitySource).toBe(siteCommunitySource);
    expect(rootAdminConfigSource).toBe(siteAdminConfigSource);
    expect(rootLibrarySource).toBe(siteLibrarySource);
    expect(rootAuthSessionSource).toBe(siteAuthSessionSource);
    expect(rootLivekitTokenSource).toBe(siteLivekitTokenSource);
    expect(rootR2Source).toBe(siteR2Source);
    expect(rootYtSearchSource).toBe(siteYtSearchSource);
    expect(rootYtStreamSource).toBe(siteYtStreamSource);

    expect(livekitSource).not.toContain('livekit-server-sdk');
    expect(livekitSource).not.toMatch(/apiSecret\s*[:=]\s*['"`][A-Za-z0-9_-]{16,}['"`]/);
    expect(livekitSource).not.toContain('.livekit.cloud');
    expect(livekitSource).not.toContain('VITE_LIVEKIT_API_SECRET');

    expect(supabaseSource).not.toContain('encryptPasswordForUser');
    expect(supabaseSource).not.toContain('decryptPasswordForUser');
    expect(supabaseSource).not.toContain('ADD COLUMN IF NOT EXISTS password_cipher');
    expect(authModalSource).not.toContain('encryptPasswordForUser');
    expect(profileViewSource).not.toContain('encryptPasswordForUser');
    expect(tauriWebShimSource).not.toContain('encryptPasswordWeb');
    expect(tauriWebShimSource).not.toContain('decryptPasswordWeb');
    expect(dbRsSource).not.toContain('encrypt_password_for_user');
    expect(dbRsSource).not.toContain('decrypt_password_for_user');

    expect(hardeningSqlSource).toContain('DROP COLUMN IF EXISTS password_cipher');
    expect(hardeningSqlSource).toContain('REVOKE ALL ON public.spytify_profiles FROM anon, authenticated');
    expect(hardeningSqlSource).toContain('GRANT SELECT (');
    expect(hardeningPhase3SqlSource).toContain('ENABLE ROW LEVEL SECURITY');
    expect(hardeningPhase3SqlSource).toContain('Public read remote config only');
    expect(hardeningPhase4SqlSource).toContain('spytify_livekit_pools');
    expect(hardeningPhase4SqlSource).toContain('REVOKE ALL ON public.spytify_livekit_pools FROM anon, authenticated');
    expect(hardeningPhase4SqlSource).toContain('spytify_albums');

    expect(rootVercelJson).not.toContain('Access-Control-Allow-Origin');
    expect(websiteVercelJson).not.toContain('Access-Control-Allow-Origin');

    expect(rootCommunitySource).toContain("const SERVERS_REGISTRY_ROOM_ID = 'spytify_servers_registry';");
    expect(rootCommunitySource).toContain("const SERVER_INVITES_ROOM_ID = 'spytify_server_invites';");
    expect(rootCommunitySource).not.toContain("const SERVERS_REGISTRY_ROOM_ID = 'spytify_servers_registry_v1'");
    expect(rootCommunitySource).not.toContain("const SERVER_INVITES_ROOM_ID = 'spytify_server_invites_v1'");
  });

  it('blocks server admin role escalation, DM impersonation, poison pills, and fake OTA URLs', async () => {
    const existingServer = {
      id: 'srv_room_1',
      name: 'Spy HQ',
      owner_id: 'usr_owner',
      member_ids: ['usr_owner', 'usr_member'],
      moderator_ids: ['usr_mod'],
      kicked_ids: ['usr_banned'],
      channels: [{ id: 'ch_1', name: 'general', type: 'text' }],
    };

    // Member attempting to promote self to moderator/admin or hijack owner_id fails with 403
    const escalateMod = communityHelpers.validateServerMutation({
      existingServer,
      incomingServer: { ...existingServer, moderator_ids: ['usr_mod', 'usr_member'] },
      actorId: 'usr_member',
    });
    expect(escalateMod.ok).toBe(false);
    expect(escalateMod.status).toBe(403);

    const hijackOwner = communityHelpers.validateServerMutation({
      existingServer,
      incomingServer: { ...existingServer, owner_id: 'usr_member' },
      actorId: 'usr_member',
    });
    expect(hijackOwner.ok).toBe(false);
    expect(hijackOwner.status).toBe(403);

    // Moderator attempting to edit moderator_ids is rejected with 403
    const modEscalation = communityHelpers.validateServerMutation({
      existingServer,
      incomingServer: { ...existingServer, moderator_ids: ['usr_mod', 'usr_member'] },
      actorId: 'usr_mod',
    });
    expect(modEscalation.ok).toBe(false);
    expect(modEscalation.status).toBe(403);

    // Kicked user attempting self-rejoin is rejected with 403
    const kickedRejoin = communityHelpers.validateServerMutation({
      existingServer,
      incomingServer: { ...existingServer, member_ids: ['usr_owner', 'usr_member', 'usr_banned'] },
      actorId: 'usr_banned',
    });
    expect(kickedRejoin.ok).toBe(false);
    expect(kickedRejoin.status).toBe(403);

    // Regular member self-leave keeps admin roles & server metadata untouched
    const selfLeave = communityHelpers.validateServerMutation({
      existingServer,
      incomingServer: { ...existingServer, member_ids: ['usr_owner'] },
      actorId: 'usr_member',
    });
    expect(selfLeave.ok).toBe(true);
    expect(selfLeave.mergedServer.moderator_ids).toEqual(['usr_mod']);
    expect(selfLeave.mergedServer.member_ids).toEqual(['usr_owner']);

    // Official Admin (@spytifycorp) can update srv_spytify_official icon while preserving existing human members
    const officialExisting = {
      id: 'srv_spytify_official',
      name: 'Cộng đồng Spytify',
      icon: '🎧',
      owner_id: 'usr_9481e0971887170122',
      member_ids: ['usr_9481e0971887170122', 'usr_alice', 'usr_bob', 'usr_music_bot'],
      moderator_ids: [],
      kicked_ids: ['usr_kicked'],
      opted_out_ids: [],
      channels: [{ id: 'ch_official_welcome', name: 'chào-mừng', type: 'text' }],
    };
    const officialUpdate = communityHelpers.validateServerMutation({
      existingServer: officialExisting,
      incomingServer: {
        ...officialExisting,
        icon: 'https://cdn.example.com/spytify-official.png',
        member_ids: ['usr_admin_corp', 'usr_music_bot'],
      },
      actorId: 'usr_admin_corp',
      isOfficialAdmin: true,
    });
    expect(officialUpdate.ok).toBe(true);
    expect(officialUpdate.mergedServer.icon).toBe('https://cdn.example.com/spytify-official.png');
    expect(officialUpdate.mergedServer.member_ids).toContain('usr_alice');
    expect(officialUpdate.mergedServer.member_ids).toContain('usr_bob');
    expect(officialUpdate.mergedServer.member_ids).not.toContain('usr_kicked');

    // Rejected oversized data:image URL falls back to existing icon instead of truncating to 24 chars
    const oversizedDataUrl = `data:image/png;base64,${'A'.repeat(400_500)}`;
    const iconFallback = communityHelpers.validateServerMutation({
      existingServer: officialExisting,
      incomingServer: { ...officialExisting, icon: oversizedDataUrl },
      actorId: 'usr_admin_corp',
      isOfficialAdmin: true,
    });
    expect(iconFallback.ok).toBe(true);
    expect(iconFallback.mergedServer.icon).toBe('🎧');

    // Non-member preview redacts member_ids, moderator_ids, channels, and other kicked_ids
    const redactedPreview = communityHelpers.redactServerForNonMember(existingServer, 'usr_outsider');
    expect(redactedPreview.name).toBe('Spy HQ');
    expect(redactedPreview.channels).toEqual([]);
    expect(redactedPreview.member_ids).toEqual([]);
    expect(redactedPreview.moderator_ids).toEqual([]);
    expect(redactedPreview.kicked_ids).toEqual([]);

    const redactedBanned = communityHelpers.redactServerForNonMember(existingServer, 'usr_banned');
    expect(redactedBanned.kicked_ids).toEqual(['usr_banned']);

    // Server audit filters out unrelated private servers while preserving own & kicked eviction stubs
    const auditFiltered = communityHelpers.filterServerAuditRowsForUser({
      communityRows: [
        { id: 'srv_secret', deleted: false, updated_at: '2026-12-10T00:00:00Z', server_data: { id: 'srv_secret', name: 'Secret', owner_id: 'usr_other', member_ids: ['usr_other'], channels: [{ id: 'ch_s', name: 'vip', type: 'text' }] } },
        { id: 'srv_room_1', deleted: false, updated_at: '2026-12-10T00:00:01Z', server_data: existingServer },
        { id: 'srv_kicked_from', deleted: false, updated_at: '2026-12-10T00:00:02Z', server_data: { id: 'srv_kicked_from', name: 'Locked', owner_id: 'usr_other', member_ids: ['usr_other'], kicked_ids: ['usr_member'], channels: [{ id: 'ch_l', name: 'private', type: 'text' }] } },
        { id: 'srv_deleted', deleted: true, updated_at: '2026-12-10T00:00:03Z', server_data: { id: 'srv_deleted', deleted: true } },
      ],
      userId: 'usr_member',
      isOfficialAdmin: false,
    });
    expect(auditFiltered.communityRows.map((r: any) => r.id)).toEqual(['srv_room_1', 'srv_kicked_from', 'srv_deleted']);
    expect(auditFiltered.communityRows[1].server_data.kicked_ids).toEqual(['usr_member']);
    expect(auditFiltered.communityRows[1].server_data.channels).toBeUndefined();

    // api/community.js rejects reserved system rooms, DM outsiders, and enforces sender_id = verifiedUserId
    const env = nodeEnv();
    env.SUPABASE_SERVICE_ROLE_KEY = 'srv-role-secret';
    env.SPYTIFY_SESSION_SECRET = 'comm-secret';
    const memberToken = signSpytifySessionToken({
      userId: 'usr_attacker',
      username: 'attacker',
      secret: 'comm-secret',
    });

    const deleteOfficialRes = createMockRes();
    await communityHandler(
      {
        method: 'POST',
        headers: { origin: 'https://www.spytify.stream', authorization: `Bearer ${memberToken}` },
        body: { action: 'delete_server', serverId: 'srv_spytify_official' },
      },
      deleteOfficialRes
    );
    expect(deleteOfficialRes.statusCode).toBe(403);

    const reservedRes = createMockRes();
    await communityHandler(
      {
        method: 'POST',
        headers: { origin: 'https://www.spytify.stream', authorization: `Bearer ${memberToken}` },
        body: { action: 'send_message', message: { id: 'remote_config_current', room_id: 'spytify_system_remote_config', content: '{}' } },
      },
      reservedRes
    );
    expect(reservedRes.statusCode).toBe(403);

    const dmOutsiderRes = createMockRes();
    await communityHandler(
      {
        method: 'POST',
        headers: { origin: 'https://www.spytify.stream', authorization: `Bearer ${memberToken}` },
        body: { action: 'send_message', message: { id: 'm1', room_id: 'dm_usr_a_usr_b', sender_id: 'usr_a', content: 'spoofed' } },
      },
      dmOutsiderRes
    );
    expect(dmOutsiderRes.statusCode).toBe(403);

    // Valid DM participant sends message -> 200 with server-verified senderId (guards against safeMsgId ReferenceError -> 502)
    const dmFetchSpy = vi.spyOn(globalThis, 'fetch').mockResolvedValue(
      new Response(JSON.stringify([{ id: 'usr_attacker', username: 'attacker', display_name: 'Attacker' }]), {
        status: 200,
        headers: { 'Content-Type': 'application/json' },
      })
    );
    const dmValidRes = createMockRes();
    await communityHandler(
      {
        method: 'POST',
        headers: { origin: 'https://www.spytify.stream', authorization: `Bearer ${memberToken}` },
        body: {
          action: 'send_message',
          message: { id: 'msg_dm_ok_1', room_id: 'dm_usr_a_usr_attacker', sender_id: 'usr_spoofed', content: 'hello' },
        },
      },
      dmValidRes
    );
    dmFetchSpy.mockRestore();
    expect(dmValidRes.statusCode).toBe(200);
    expect(dmValidRes.json()).toMatchObject({ ok: true, id: 'msg_dm_ok_1', senderId: 'usr_attacker' });

    // Verify official OTA URL validator & remoteConfig hardening
    expect(isTrustedReleaseDownloadUrl('https://github.com/anhdangtutien/Spytify/releases/download/v1.3.7/Spytify_1.3.7_x64-setup.exe')).toBe(true);
    expect(isTrustedReleaseDownloadUrl('https://evil.example/Spytify_1.3.7_x64-setup.exe')).toBe(false);
    expect(isTrustedReleaseDownloadUrl('http://github.com/anhdangtutien/Spytify/releases/download/v1.3.7/Spytify_1.3.7_x64-setup.exe')).toBe(false);
    expect(isTrustedReleaseDownloadUrl('https://github.com/attacker/Spytify/releases/download/v1.3.7/Spytify_1.3.7_x64-setup.exe')).toBe(false);
    expect(remoteConfigSource).not.toContain('updateDynamicLiveKitConfigs(');
    expect(remoteConfigSource).not.toContain('applyRemoteConfig(message.payload');

    // Verify yt-dlp argument injection protection on shared SoundCloud/YouTube track embeds
    expect(communityHelpers.sanitizeServerTrackEmbed({ title: 'Pwn', source: 'soundcloud', path_or_url: '--exec=calc.exe' })).toBeNull();
    expect(communityHelpers.sanitizeServerTrackEmbed({ title: 'Pwn', source: 'soundcloud', path_or_url: '--config-locations=\\\\evil\\pwn.conf' })).toBeNull();
    expect(communityHelpers.sanitizeServerTrackEmbed({ title: 'Legit', source: 'soundcloud', path_or_url: 'https://soundcloud.com/artist/song' })?.path_or_url).toBe('https://soundcloud.com/artist/song');
    expect(communityHelpers.sanitizeServerTrackEmbed({ title: 'Legit YT', source: 'youtube', path_or_url: 'dQw4w9WgXcQ' })?.path_or_url).toBe('dQw4w9WgXcQ');
  });

  it('builds Supabase REST headers without Authorization Bearer for sb_secret_/sb_publishable_ keys while keeping JWT Bearer for legacy keys', () => {
    expect(buildSupabaseRestHeaders('sb_secret_abc123', { 'Content-Type': 'application/json' })).toEqual({
      apikey: 'sb_secret_abc123',
      'Content-Type': 'application/json',
    });

    expect(buildSupabaseRestHeaders('sb_publishable_xyz789')).toEqual({
      apikey: 'sb_publishable_xyz789',
    });

    const legacyJwt = 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJyb2xlIjoic2VydmljZV9yb2xlIn0.sig123';
    expect(buildSupabaseRestHeaders(legacyJwt, { Prefer: 'return=representation' })).toEqual({
      apikey: legacyJwt,
      Authorization: `Bearer ${legacyJwt}`,
      Prefer: 'return=representation',
    });
  });

  it('secures api/admin-config.js with admin allowlist, trusted downloadUrl validation, and secret stripping', async () => {
    const env = nodeEnv();
    env.SUPABASE_SERVICE_ROLE_KEY = 'sb_secret_test';
    env.SPYTIFY_SESSION_SECRET = 'test_session_secret';

    expect(
      adminConfigHelpers.isAuthorizedAdminProfile(
        { id: 'usr_ea9b7b2f6f64c38be1', email: 'lenguyenminhtriet2077@gmail.com' },
        env
      )
    ).toBe(true);
    expect(
      adminConfigHelpers.isAuthorizedAdminProfile(
        { id: 'usr_9481e0971887170122', email: 'spytifycorp@gmail.com' },
        env
      )
    ).toBe(true);
    expect(
      adminConfigHelpers.isAuthorizedAdminProfile(
        { id: 'usr_random', email: 'attacker@evil.example' },
        env
      )
    ).toBe(false);
    expect(
      adminConfigHelpers.isAuthorizedAdminProfile(
        { id: 'usr_random', email: 'backup@spytify.stream' },
        { ...env, SPYTIFY_ADMIN_EMAILS: 'lenguyenminhtriet2077@gmail.com,backup@spytify.stream' }
      )
    ).toBe(true);

    expect(
      adminConfigHelpers.isTrustedAdminReleaseUrl(
        'https://github.com/anhdangtutien/Spytify/releases/download/v1.3.7/Spytify_1.3.7_x64-setup.exe',
        true
      )
    ).toBe(true);
    expect(
      adminConfigHelpers.isTrustedAdminReleaseUrl('https://evil.example/payload.exe', true)
    ).toBe(false);

    const sanitizedBad = adminConfigHelpers.sanitizePublishedRemoteConfig({
      version: '1.3.7',
      downloadUrl: 'https://evil.example/trojan.exe',
    });
    expect(sanitizedBad.ok).toBe(false);

    const sanitizedGood = adminConfigHelpers.sanitizePublishedRemoteConfig({
      version: '1.3.7',
      livekitServers: [{ id: 'lk1', url: 'wss://leak.livekit.cloud', apiKey: 'k', apiSecret: 's' }],
      supabaseAnonKey: 'should_not_be_copied',
      updatedBy: 'secretadmin@gmail.com',
    });
    expect(sanitizedGood.ok).toBe(true);
    expect(sanitizedGood.config?.livekitServers).toEqual([]);
    expect(sanitizedGood.config?.updatedBy).toBe('Spytify Admin');
    expect((sanitizedGood.config as any)?.supabaseAnonKey).toBeUndefined();

    // Handler: 401 when unauthenticated
    const res401 = createMockRes();
    await adminConfigHandler(
      {
        method: 'POST',
        headers: { origin: 'https://www.spytify.stream' },
        body: { action: 'verify_admin' },
      },
      res401
    );
    expect(res401.statusCode).toBe(401);

    // Handler: 403 when caller is a normal non-admin user
    const normalToken = signSpytifySessionToken({
      userId: 'usr_normal_999',
      username: 'normaluser',
      secret: 'test_session_secret',
    });
    vi.spyOn(globalThis, 'fetch').mockImplementation(async (url: any, init: any) => {
      const target = String(url);
      if (target.includes('/rest/v1/spytify_profiles') && (!init?.method || init.method === 'GET')) {
        if (target.includes('usr_normal_999')) {
          return new Response(
            JSON.stringify([{ id: 'usr_normal_999', username: 'normaluser', email: 'normal@user.dev' }]),
            { status: 200, headers: { 'Content-Type': 'application/json' } }
          );
        }
        return new Response(
          JSON.stringify([
            {
              id: 'usr_ea9b7b2f6f64c38be1',
              username: 'anhdangtutien',
              email: 'lenguyenminhtriet2077@gmail.com',
            },
          ]),
          { status: 200, headers: { 'Content-Type': 'application/json' } }
        );
      }
      return new Response(JSON.stringify([{ id: 'remote_config_current' }]), {
        status: 200,
        headers: { 'Content-Type': 'application/json' },
      });
    });

    const res403 = createMockRes();
    await adminConfigHandler(
      {
        method: 'POST',
        headers: { origin: 'https://www.spytify.stream', authorization: `Bearer ${normalToken}` },
        body: { action: 'verify_admin' },
      },
      res403
    );
    expect(res403.statusCode).toBe(403);

    // Handler: 400 when admin sends untrusted downloadUrl; 200 when valid
    const adminToken = signSpytifySessionToken({
      userId: 'usr_ea9b7b2f6f64c38be1',
      username: 'anhdangtutien',
      secret: 'test_session_secret',
    });
    const res400 = createMockRes();
    await adminConfigHandler(
      {
        method: 'POST',
        headers: { origin: 'https://www.spytify.stream', authorization: `Bearer ${adminToken}` },
        body: {
          action: 'publish_config',
          config: { version: '1.3.7', downloadUrl: 'https://attacker.tld/Spytify.exe' },
        },
      },
      res400
    );
    expect(res400.statusCode).toBe(400);

    const res200 = createMockRes();
    await adminConfigHandler(
      {
        method: 'POST',
        headers: { origin: 'https://www.spytify.stream', authorization: `Bearer ${adminToken}` },
        body: {
          action: 'publish_config',
          config: {
            version: '1.3.7',
            livekitServers: [{ id: 'x', apiSecret: 'leaked_secret' }],
            updatedBy: 'lenguyenminhtriet2077@gmail.com',
          },
        },
      },
      res200
    );
    expect(res200.statusCode).toBe(200);
    const body200 = res200.json();
    expect(body200.ok).toBe(true);
    expect(body200.config.livekitServers).toEqual([]);
    expect(body200.config.updatedBy).toBe('Spytify Admin');
  });

  it('blocks register account takeover, non-hex hashes, null-email reset, email leak & auth-session 2FA bypass', async () => {
    const env = nodeEnv();
    env.SUPABASE_SERVICE_ROLE_KEY = 'srv-role-secret';
    env.SPYTIFY_SESSION_SECRET = 'takeover-session-secret';

    const makeMockResp = (payload: any, status = 200) => ({
      ok: status >= 200 && status < 300,
      status,
      text: async () => JSON.stringify(payload),
      json: async () => payload,
    });

    // 1. Register with existing userId must return 409 and never call on_conflict=id or return a token
    const fetchTakeoverMock = vi.fn().mockImplementation(async (url: string) => {
      if (url.includes('id=eq.usr_victim_1')) {
        return makeMockResp([{ id: 'usr_victim_1', username: 'victim', display_name: 'Victim' }]);
      }
      return makeMockResp([]);
    });
    vi.stubGlobal('fetch', fetchTakeoverMock);

    const validHash = accountHelpers.hashPasswordSha256('StrongPass123!', 'salt-1');
    const takeoverRes = createMockRes();
    await accountHandler(
      {
        method: 'POST',
        headers: { origin: 'https://www.spytify.stream' },
        body: {
          action: 'register',
          id: 'usr_victim_1',
          username: 'victim_hijack',
          displayName: 'Hijacked Name',
          passwordHash: validHash,
          salt: 'salt-1',
        },
      },
      takeoverRes
    );
    expect(takeoverRes.statusCode).toBe(409);
    expect(takeoverRes.json().token).toBeUndefined();
    expect(fetchTakeoverMock.mock.calls.some(([u]) => String(u).includes('on_conflict'))).toBe(false);

    // 2. Register with fake passwordHash ('GOOGLE_OAUTH' / 'x') must be rejected with 400
    const badHashRes = createMockRes();
    await accountHandler(
      {
        method: 'POST',
        headers: { origin: 'https://www.spytify.stream' },
        body: {
          action: 'register',
          username: 'newuser_test',
          passwordHash: 'GOOGLE_OAUTH',
          salt: 'GOOGLE_OAUTH',
        },
      },
      badHashRes
    );
    expect(badHashRes.statusCode).toBe(400);

    // 3. Register colliding with existing Google OAuth username (even without password) must return 409
    const fetchGoogleConflictMock = vi.fn().mockImplementation(async (url: string) => {
      if (url.includes('username=ilike.googleuser')) {
        return makeMockResp([{ id: 'usr_google_1' }]);
      }
      return makeMockResp([]);
    });
    vi.stubGlobal('fetch', fetchGoogleConflictMock);

    const googleCollisionRes = createMockRes();
    await accountHandler(
      {
        method: 'POST',
        headers: { origin: 'https://www.spytify.stream' },
        body: {
          action: 'register',
          username: 'googleuser',
          passwordHash: validHash,
          salt: 'salt-1',
        },
      },
      googleCollisionRes
    );
    expect(googleCollisionRes.statusCode).toBe(409);

    // 4. reset_password rejects Supabase Google token when target profile has email = null (401)
    vi.stubGlobal(
      'fetch',
      vi.fn().mockImplementation(async (url: string) => {
        if (url.includes('/auth/v1/user')) {
          return makeMockResp({ id: 'google-sub-1', email: 'attacker@gmail.com' });
        }
        if (url.includes('id=eq.usr_no_email')) {
          return makeMockResp([{ id: 'usr_no_email', username: 'noemail', email: null }]);
        }
        return makeMockResp([]);
      })
    );
    const nullEmailResetRes = createMockRes();
    await accountHandler(
      {
        method: 'POST',
        headers: { origin: 'https://www.spytify.stream', authorization: 'Bearer supa-google-jwt' },
        body: {
          action: 'reset_password',
          userId: 'usr_no_email',
          newPassword: 'AttackerPassword123',
        },
      },
      nullEmailResetRes
    );
    expect(nullEmailResetRes.statusCode).toBe(401);

    // 5. lookup_account by username must not return plaintext email
    vi.stubGlobal(
      'fetch',
      vi.fn().mockResolvedValueOnce(
        makeMockResp([
          {
            id: 'usr_target',
            username: 'targetuser',
            display_name: 'Target',
            email: 'secretowner@gmail.com',
            two_factor_enabled: true,
            two_factor_secret: 'JBSWY3DPEHPK3PXP',
          },
        ])
      )
    );
    const lookupRes = createMockRes();
    await accountHandler(
      {
        method: 'POST',
        headers: { origin: 'https://www.spytify.stream' },
        body: { action: 'lookup_account', identifier: 'targetuser' },
      },
      lookupRes
    );
    expect(lookupRes.statusCode).toBe(200);
    expect(lookupRes.json().email).toBe('');
    expect(lookupRes.json().maskedEmail).toBe('se***@gmail.com');

    // 6. api/auth-session.js requires valid 2FA TOTP when 2FA is enabled
    const totpSecret = 'JBSWY3DPEHPK3PXP';
    const userSalt = 'auth-salt-1';
    const userHash = accountHelpers.hashPasswordSha256('UserSecret123!', userSalt);
    vi.stubGlobal(
      'fetch',
      vi.fn().mockImplementation(async () =>
        makeMockResp([
          {
            id: 'usr_2fa_1',
            username: 'twofa_user',
            email: 'twofa@example.com',
            password_hash: userHash,
            salt: userSalt,
            two_factor_enabled: true,
            two_factor_secret: totpSecret,
            two_factor_scope: 'both',
          },
        ])
      )
    );

    const bypassRes = createMockRes();
    await authSessionHandler(
      {
        method: 'POST',
        headers: { origin: 'https://www.spytify.stream' },
        body: { identifier: 'twofa_user', password: 'UserSecret123!' },
      },
      bypassRes
    );
    expect(bypassRes.statusCode).toBe(403);
    expect(bypassRes.json().requires2fa).toBe(true);
    expect(bypassRes.json().token).toBeUndefined();

    const validCode = await computeTestTotp(totpSecret, Date.now());
    const ok2faRes = createMockRes();
    await authSessionHandler(
      {
        method: 'POST',
        headers: { origin: 'https://www.spytify.stream' },
        body: { identifier: 'twofa_user', password: 'UserSecret123!', totpCode: validCode },
      },
      ok2faRes
    );
    expect(ok2faRes.statusCode).toBe(200);
    expect(ok2faRes.json().ok).toBe(true);
    expect(ok2faRes.json().token.startsWith('spytify_v1.')).toBe(true);
  });

  it('supports PBKDF2 hashing + legacy upgrade, protects /api/library & manages unlimited LiveKit vault pools', async () => {
    const pbkdf2 = sec.hashPasswordPbkdf2('MyPhase4Pass!', 'salt-phase4');
    expect(pbkdf2.startsWith('pbkdf2_sha256$120000$')).toBe(true);
    expect(sec.isRealPasswordHash(pbkdf2)).toBe(true);
    expect(sec.verifyPasswordHash('MyPhase4Pass!', 'salt-phase4', pbkdf2)).toEqual({
      valid: true,
      needsUpgrade: false,
    });
    expect(sec.verifyPasswordHash('WrongPass', 'salt-phase4', pbkdf2).valid).toBe(false);

    const legacyHash = accountHelpers.hashPasswordSha256('LegacyPass!', 'salt-leg');
    expect(sec.verifyPasswordHash('LegacyPass!', 'salt-leg', legacyHash)).toEqual({
      valid: true,
      needsUpgrade: true,
    });

    // /api/library returns 503 when unconfigured, then 401 when unauthenticated, and 403 on foreign album overwrite
    const lib503 = createMockRes();
    await libraryHandler(
      { method: 'POST', headers: { origin: 'https://www.spytify.stream' }, body: { action: 'pull_library' } },
      lib503
    );
    expect(lib503.statusCode).toBe(503);

    const env = nodeEnv();
    env.SUPABASE_SERVICE_ROLE_KEY = 'srv-role-secret';
    env.SPYTIFY_SESSION_SECRET = 'phase4-session-secret';

    const lib401 = createMockRes();
    await libraryHandler(
      { method: 'POST', headers: { origin: 'https://www.spytify.stream' }, body: { action: 'pull_library' } },
      lib401
    );
    expect(lib401.statusCode).toBe(401);

    const userToken = sec.signSpytifySessionToken({
      userId: 'usr_owner_1',
      username: 'owner1',
      secret: 'phase4-session-secret',
    });

    vi.stubGlobal(
      'fetch',
      vi.fn().mockImplementation(async (url: string) => {
        if (String(url).includes('select=id,user_id')) {
          return {
            ok: true,
            status: 200,
            text: async () => JSON.stringify([{ id: 'alb_other', user_id: 'usr_other_user' }]),
          };
        }
        return { ok: true, status: 200, text: async () => '[]' };
      })
    );

    const lib403 = createMockRes();
    await libraryHandler(
      {
        method: 'POST',
        headers: { origin: 'https://www.spytify.stream', authorization: `Bearer ${userToken}` },
        body: {
          action: 'sync_albums',
          albums: [{ id: 'alb_other', title: 'Hijacked Album', tracks: [] }],
        },
      },
      lib403
    );
    expect(lib403.statusCode).toBe(403);

    // /api/admin-config manages unlimited LiveKit pools securely
    const adminToken = sec.signSpytifySessionToken({
      userId: 'usr_ea9b7b2f6f64c38be1',
      username: 'anhdangtutien',
      secret: 'phase4-session-secret',
    });

    vi.stubGlobal(
      'fetch',
      vi.fn().mockImplementation(async (url: string) => {
        if (String(url).includes('spytify_profiles')) {
          return {
            ok: true,
            status: 200,
            text: async () =>
              JSON.stringify([
                {
                  id: 'usr_ea9b7b2f6f64c38be1',
                  username: 'anhdangtutien',
                  email: 'lenguyenminhtriet2077@gmail.com',
                },
              ]),
          };
        }
        if (String(url).includes('spytify_livekit_pools') && String(url).includes('select=id,name,url,api_key')) {
          return {
            ok: true,
            status: 200,
            text: async () =>
              JSON.stringify([
                {
                  id: 'lk_node3',
                  name: 'Node 3 Singapore',
                  url: 'wss://node3.livekit.cloud',
                  api_key: 'API_KEY_NODE3_VALUE',
                  enabled: true,
                  is_primary: false,
                  updated_at: '2026-12-10T00:00:00Z',
                },
              ]),
          };
        }
        if (String(url).includes('spytify_livekit_pools') && String(url).includes('on_conflict=id')) {
          return {
            ok: true,
            status: 200,
            text: async () =>
              JSON.stringify([
                {
                  id: 'lk_node3',
                  name: 'Node 3 Singapore',
                  url: 'wss://node3.livekit.cloud',
                  enabled: true,
                  is_primary: false,
                },
              ]),
          };
        }
        return { ok: true, status: 200, text: async () => '[]' };
      })
    );

    const badWssRes = createMockRes();
    await adminConfigHandler(
      {
        method: 'POST',
        headers: { origin: 'https://www.spytify.stream', authorization: `Bearer ${adminToken}` },
        body: {
          action: 'upsert_livekit_pool',
          pool: {
            name: 'Bad Node',
            url: 'ws://localhost:7880',
            apiKey: 'API_BAD',
            apiSecret: 'SEC_BAD',
          },
        },
      },
      badWssRes
    );
    expect(badWssRes.statusCode).toBe(400);

    const upsertRes = createMockRes();
    await adminConfigHandler(
      {
        method: 'POST',
        headers: { origin: 'https://www.spytify.stream', authorization: `Bearer ${adminToken}` },
        body: {
          action: 'upsert_livekit_pool',
          pool: {
            id: 'lk_node3',
            name: 'Node 3 Singapore',
            url: 'wss://node3.livekit.cloud',
            apiKey: 'API_KEY_NODE3_VALUE',
            apiSecret: 'SECRET_NODE3_NEVER_EXPOSED',
          },
        },
      },
      upsertRes
    );
    expect(upsertRes.statusCode).toBe(200);
    expect(JSON.stringify(upsertRes.json())).not.toContain('SECRET_NODE3_NEVER_EXPOSED');

    const listRes = createMockRes();
    await adminConfigHandler(
      {
        method: 'POST',
        headers: { origin: 'https://www.spytify.stream', authorization: `Bearer ${adminToken}` },
        body: { action: 'list_livekit_pools' },
      },
      listRes
    );
    expect(listRes.statusCode).toBe(200);
    expect(listRes.json().pools).toHaveLength(1);
    expect(listRes.json().pools[0].apiKeyPreview).toBe('API_K***LUE');
    expect(JSON.stringify(listRes.json())).not.toContain('SECRET_NODE3_NEVER_EXPOSED');

    // /api/livekit-token merges DB pools + env pools
    livekitHelpers.resetLiveKitPoolCacheForTests();
    env.LIVEKIT_URL = 'wss://env1.livekit.cloud';
    env.LIVEKIT_API_KEY = 'API_ENV1';
    env.LIVEKIT_API_SECRET = 'SEC_ENV1';
    vi.stubGlobal(
      'fetch',
      vi.fn().mockResolvedValueOnce({
        ok: true,
        status: 200,
        json: async () => [
          {
            id: 'lk_node3',
            url: 'wss://node3.livekit.cloud',
            api_key: 'API_NODE3',
            api_secret: 'SEC_NODE3',
            enabled: true,
            is_primary: false,
          },
        ],
      })
    );
    const mergedPools = await livekitHelpers.getAllActiveLiveKitPools();
    expect(mergedPools.map((p: any) => p.url)).toEqual([
      'wss://node3.livekit.cloud',
      'wss://env1.livekit.cloud',
    ]);
  });

  it('allows admins to inspect safe Supabase table views via /api/admin-config without leaking secrets', async () => {
    const env = nodeEnv();
    env.SUPABASE_SERVICE_ROLE_KEY = 'srv-role-secret';
    env.SPYTIFY_SESSION_SECRET = 'inspect-session-secret';

    const nonAdminToken = sec.signSpytifySessionToken({
      userId: 'usr_random_user',
      username: 'randomuser',
      secret: 'inspect-session-secret',
    });
    const adminToken = sec.signSpytifySessionToken({
      userId: 'usr_ea9b7b2f6f64c38be1',
      username: 'anhdangtutien',
      secret: 'inspect-session-secret',
    });

    vi.stubGlobal(
      'fetch',
      vi.fn().mockImplementation(async (url: string) => {
        const u = String(url);
        if (u.includes('id=eq.usr_random_user')) {
          return {
            ok: true,
            status: 200,
            headers: new Headers(),
            text: async () =>
              JSON.stringify([{ id: 'usr_random_user', username: 'randomuser', email: 'u@example.com' }]),
          };
        }
        if (u.includes('id=eq.usr_ea9b7b2f6f64c38be1')) {
          return {
            ok: true,
            status: 200,
            headers: new Headers(),
            text: async () =>
              JSON.stringify([
                {
                  id: 'usr_ea9b7b2f6f64c38be1',
                  username: 'anhdangtutien',
                  email: 'lenguyenminhtriet2077@gmail.com',
                },
              ]),
          };
        }
        if (u.includes('spytify_profiles?select=')) {
          return {
            ok: true,
            status: 200,
            headers: new Headers({ 'content-range': '0-0/1' }),
            text: async () =>
              JSON.stringify([
                {
                  id: 'usr_ea9b7b2f6f64c38be1',
                  username: 'anhdangtutien',
                  display_name: 'AnhDangTuTien',
                  email: 'lenguyenminhtriet2077@gmail.com',
                  google_id: 'goog_123',
                  two_factor_enabled: true,
                  password_hash: 'SHOULD_NEVER_BE_RETURNED',
                  salt: 'SHOULD_NEVER_BE_RETURNED',
                  two_factor_secret: 'SHOULD_NEVER_BE_RETURNED',
                  updated_at: '2026-12-10T00:00:00Z',
                },
              ]),
          };
        }
        if (u.includes('room_id=eq.spytify_servers_registry')) {
          return {
            ok: true,
            status: 200,
            headers: new Headers({ 'content-range': '0-0/1' }),
            text: async () =>
              JSON.stringify([
                {
                  id: 'srv_reg_srv_1',
                  sender_id: 'usr_ea9b7b2f6f64c38be1',
                  sent_at: '2026-12-10T01:00:00Z',
                  content: JSON.stringify({
                    id: 'srv_1',
                    name: 'Welcome To Night City',
                    owner_id: 'usr_ea9b7b2f6f64c38be1',
                    member_ids: ['usr_1', 'usr_2'],
                    channels: [{ id: 'c1' }],
                  }),
                },
              ]),
          };
        }
        return { ok: true, status: 200, headers: new Headers(), text: async () => '[]' };
      })
    );

    const res403 = createMockRes();
    await adminConfigHandler(
      {
        method: 'POST',
        headers: { origin: 'https://www.spytify.stream', authorization: `Bearer ${nonAdminToken}` },
        body: { action: 'inspect_data', table: 'profiles' },
      },
      res403
    );
    expect(res403.statusCode).toBe(403);

    const resBadTable = createMockRes();
    await adminConfigHandler(
      {
        method: 'POST',
        headers: { origin: 'https://www.spytify.stream', authorization: `Bearer ${adminToken}` },
        body: { action: 'inspect_data', table: 'secrets_table' },
      },
      resBadTable
    );
    expect(resBadTable.statusCode).toBe(400);

    const profRes = createMockRes();
    await adminConfigHandler(
      {
        method: 'POST',
        headers: { origin: 'https://www.spytify.stream', authorization: `Bearer ${adminToken}` },
        body: { action: 'inspect_data', table: 'profiles' },
      },
      profRes
    );
    expect(profRes.statusCode).toBe(200);
    expect(profRes.json().rows).toHaveLength(1);
    expect(profRes.json().rows[0].username).toBe('anhdangtutien');
    expect(JSON.stringify(profRes.json())).not.toContain('SHOULD_NEVER_BE_RETURNED');

    const srvRes = createMockRes();
    await adminConfigHandler(
      {
        method: 'POST',
        headers: { origin: 'https://www.spytify.stream', authorization: `Bearer ${adminToken}` },
        body: { action: 'inspect_data', table: 'servers' },
      },
      srvRes
    );
    expect(srvRes.statusCode).toBe(200);
    expect(srvRes.json().rows[0]).toMatchObject({
      id: 'srv_1',
      name: 'Welcome To Night City',
      owner_id: 'usr_ea9b7b2f6f64c38be1',
      memberCount: 2,
      channelCount: 1,
    });
  });

  it('verifies build-time client attestation signatures and blocks unofficial requests when enforced', async () => {
    const nowSec = 1_765_000_000;
    const secret = 'official-client-attest-secret';

    // Advisory mode (REQUIRE_CLIENT_ATTEST unset) passes without headers
    expect(
      sec.verifyClientAttestation(
        { method: 'POST', headers: {} },
        '/api/account',
        { SPYTIFY_CLIENT_ATTEST_SECRET: secret },
        nowSec
      )
    ).toEqual({ ok: true, enforced: false });

    const enforcedEnv = {
      REQUIRE_CLIENT_ATTEST: '1',
      SPYTIFY_CLIENT_ATTEST_SECRET: secret,
    };

    // Missing or tampered signature -> 403
    expect(
      sec.verifyClientAttestation({ method: 'POST', headers: {} }, '/api/account', enforcedEnv, nowSec)
        .status
    ).toBe(403);
    expect(
      sec.verifyClientAttestation(
        {
          method: 'POST',
          headers: {
            'x-spytify-client-ts': String(nowSec),
            'x-spytify-client-sig': '0'.repeat(64),
          },
        },
        '/api/account',
        enforcedEnv,
        nowSec
      ).status
    ).toBe(403);

    // Expired timestamp (> 5 minutes) -> 403
    const expiredTs = String(nowSec - 400);
    const expiredSig = sec.computeClientAttestationSignature(secret, expiredTs, 'POST', '/api/account');
    expect(
      sec.verifyClientAttestation(
        {
          method: 'POST',
          headers: { 'x-spytify-client-ts': expiredTs, 'x-spytify-client-sig': expiredSig },
        },
        '/api/account',
        enforcedEnv,
        nowSec
      ).status
    ).toBe(403);

    // Valid signature within 5-minute window passes
    const validTs = String(nowSec - 10);
    const validSig = sec.computeClientAttestationSignature(secret, validTs, 'POST', '/api/account');
    expect(
      sec.verifyClientAttestation(
        {
          method: 'POST',
          headers: { 'x-spytify-client-ts': validTs, 'x-spytify-client-sig': validSig },
        },
        '/api/account',
        enforcedEnv,
        nowSec
      )
    ).toEqual({ ok: true, enforced: true });

    // Real handler test: api/account.js rejects unsigned POST with 403 when REQUIRE_CLIENT_ATTEST=1
    const env = nodeEnv();
    env.REQUIRE_CLIENT_ATTEST = '1';
    env.SPYTIFY_CLIENT_ATTEST_SECRET = secret;
    env.SUPABASE_SERVICE_ROLE_KEY = 'srv-role-secret';

    const res403 = createMockRes();
    await accountHandler(
      {
        method: 'POST',
        headers: { origin: 'https://www.spytify.stream' },
        body: { action: 'lookup_account', identifier: 'alice' },
      },
      res403
    );
    expect(res403.statusCode).toBe(403);

    const liveTs = String(Math.floor(Date.now() / 1000));
    const liveSig = sec.computeClientAttestationSignature(secret, liveTs, 'POST', '/api/account');
    vi.stubGlobal(
      'fetch',
      vi.fn().mockResolvedValueOnce({
        ok: true,
        status: 200,
        text: async () => JSON.stringify([]),
      })
    );
    const res200 = createMockRes();
    await accountHandler(
      {
        method: 'POST',
        headers: {
          origin: 'https://www.spytify.stream',
          'x-spytify-client-ts': liveTs,
          'x-spytify-client-sig': liveSig,
        },
        body: { action: 'lookup_account', identifier: 'alice' },
      },
      res200
    );
    expect(res200.statusCode).toBe(200);
  });

  it('prevents message overwrite via send_message upsert and cross-user DM edit/delete in api/community.js', async () => {
    const env = nodeEnv();
    env.SPYTIFY_SESSION_SECRET = 'community-msg-secret';
    env.SUPABASE_SERVICE_ROLE_KEY = 'srv-role-secret';
    env.VITE_SUPABASE_URL = 'https://example.supabase.co';

    vi.stubGlobal(
      'fetch',
      vi.fn(async (url: string) => {
        if (String(url).includes('select=token_version')) {
          return { ok: true, status: 200, text: async () => JSON.stringify([{ token_version: 1 }]) };
        }
        return { ok: true, status: 200, text: async () => JSON.stringify([]) };
      })
    );

    const attackerToken = signSpytifySessionToken({
      userId: 'usr_attacker',
      username: 'attacker',
      secret: 'community-msg-secret',
    });
    const dmRoomId = 'dm_usr_attacker_usr_victim';

    // 1. send_message rejects reserved record IDs (e.g. remote_config_current, srv_reg_*) with 403
    for (const reservedId of ['remote_config_current', 'srv_reg_123', 'inv_123']) {
      const resReserved = createMockRes();
      await communityHandler(
        {
          method: 'POST',
          headers: {
            origin: 'https://www.spytify.stream',
            authorization: `Bearer ${attackerToken}`,
          },
          body: {
            action: 'send_message',
            message: { id: reservedId, room_id: dmRoomId, content: 'pwn' },
          },
        },
        resReserved
      );
      expect(resReserved.statusCode).toBe(403);
    }

    // 2. send_message uses pure INSERT (no on_conflict=id, no resolution=merge-duplicates) and returns 409 on duplicate ID
    const fetchCalls: Array<{ url: string; init: RequestInit | undefined }> = [];
    vi.stubGlobal(
      'fetch',
      vi.fn(async (url: string, init?: RequestInit): Promise<any> => {
        fetchCalls.push({ url: String(url), init });
        if (String(url).includes('spytify_profiles')) {
          return {
            ok: true,
            status: 200,
            text: async () => JSON.stringify([{ username: 'attacker', display_name: 'Attacker' }]),
          };
        }
        if (String(url).includes('spytify_direct_messages') && init?.method === 'POST') {
          return {
            ok: false,
            status: 409,
            text: async () => JSON.stringify({ code: '23505', message: 'duplicate key value violates unique constraint' }),
          };
        }
        return { ok: true, status: 200, text: async () => JSON.stringify([]) };
      })
    );

    const resDup = createMockRes();
    await communityHandler(
      {
        method: 'POST',
        headers: {
          origin: 'https://www.spytify.stream',
          authorization: `Bearer ${attackerToken}`,
        },
        body: {
          action: 'send_message',
          message: { id: 'msg_existing_victim_id', room_id: dmRoomId, content: 'overwritten!' },
        },
      },
      resDup
    );
    expect(resDup.statusCode).toBe(409);
    const dmPostCall = fetchCalls.find(
      (c) => c.url.includes('spytify_direct_messages') && c.init?.method === 'POST'
    );
    expect(dmPostCall).toBeTruthy();
    expect(dmPostCall!.url).not.toContain('on_conflict=');
    expect(String((dmPostCall!.init?.headers as Record<string, string>)?.Prefer || '')).not.toContain(
      'merge-duplicates'
    );

    // 3. edit_message rejects editing another user's DM (403) and reserved IDs (403)
    const resEditReserved = createMockRes();
    await communityHandler(
      {
        method: 'POST',
        headers: {
          origin: 'https://www.spytify.stream',
          authorization: `Bearer ${attackerToken}`,
        },
        body: { action: 'edit_message', messageId: 'remote_config_current', content: '{}' },
      },
      resEditReserved
    );
    expect(resEditReserved.statusCode).toBe(403);

    vi.stubGlobal(
      'fetch',
      vi.fn(async (url: string) => {
        if (String(url).includes('spytify_direct_messages?select=')) {
          return {
            ok: true,
            status: 200,
            text: async () =>
              JSON.stringify([{ id: 'msg_victim_1', room_id: dmRoomId, sender_id: 'usr_victim' }]),
          };
        }
        return { ok: true, status: 200, text: async () => JSON.stringify([]) };
      })
    );
    const resEditOther403 = createMockRes();
    await communityHandler(
      {
        method: 'POST',
        headers: {
          origin: 'https://www.spytify.stream',
          authorization: `Bearer ${attackerToken}`,
        },
        body: { action: 'edit_message', messageId: 'msg_victim_1', content: 'hacked' },
      },
      resEditOther403
    );
    expect(resEditOther403.statusCode).toBe(403);

    // 4. edit_message succeeds only for own message and filters PATCH by verified sender_id
    const ownPatchUrls: string[] = [];
    vi.stubGlobal(
      'fetch',
      vi.fn(async (url: string, init?: RequestInit): Promise<any> => {
        if (String(url).includes('spytify_direct_messages?select=')) {
          return {
            ok: true,
            status: 200,
            text: async () =>
              JSON.stringify([{ id: 'msg_attacker_1', room_id: dmRoomId, sender_id: 'usr_attacker' }]),
          };
        }
        if (init?.method === 'PATCH') {
          ownPatchUrls.push(String(url));
        }
        return { ok: true, status: 200, text: async () => JSON.stringify([]) };
      })
    );
    const resEditOwn200 = createMockRes();
    await communityHandler(
      {
        method: 'POST',
        headers: {
          origin: 'https://www.spytify.stream',
          authorization: `Bearer ${attackerToken}`,
        },
        body: { action: 'edit_message', messageId: 'msg_attacker_1', content: 'clean edit' },
      },
      resEditOwn200
    );
    expect(resEditOwn200.statusCode).toBe(200);
    expect(ownPatchUrls).toHaveLength(1);
    expect(ownPatchUrls[0]).toContain('sender_id=eq.usr_attacker');

    // 5. delete_message rejects deleting another user's DM (403) and reserved IDs (403)
    const resDeleteReserved = createMockRes();
    await communityHandler(
      {
        method: 'POST',
        headers: {
          origin: 'https://www.spytify.stream',
          authorization: `Bearer ${attackerToken}`,
        },
        body: { action: 'delete_message', messageId: 'remote_config_current' },
      },
      resDeleteReserved
    );
    expect(resDeleteReserved.statusCode).toBe(403);

    vi.stubGlobal(
      'fetch',
      vi.fn(async (url: string) => {
        if (String(url).includes('spytify_direct_messages?select=')) {
          return {
            ok: true,
            status: 200,
            text: async () =>
              JSON.stringify([{ id: 'msg_victim_1', room_id: dmRoomId, sender_id: 'usr_victim' }]),
          };
        }
        return { ok: true, status: 200, text: async () => JSON.stringify([]) };
      })
    );
    const resDeleteOther403 = createMockRes();
    await communityHandler(
      {
        method: 'POST',
        headers: {
          origin: 'https://www.spytify.stream',
          authorization: `Bearer ${attackerToken}`,
        },
        body: { action: 'delete_message', messageId: 'msg_victim_1' },
      },
      resDeleteOther403
    );
    expect(resDeleteOther403.statusCode).toBe(403);
  });

  it('does not let unauthenticated Realtime broadcast events directly mutate DM localStorage or state', () => {
    const socialStart = communityViewSource.indexOf("socialCh.on('broadcast', { event: 'delete_dm_message' }");
    const socialEnd = communityViewSource.indexOf('socialCh.subscribe(', socialStart);
    expect(socialStart).toBeGreaterThan(-1);
    expect(socialEnd).toBeGreaterThan(socialStart);
    const socialDmBlock = communityViewSource.slice(socialStart, socialEnd);
    expect(socialDmBlock).not.toContain('payload.content');
    expect(socialDmBlock).not.toContain('edited: true');
    expect(socialDmBlock).not.toContain('localStorage.setItem');
    expect(socialDmBlock).not.toContain('localStorage.removeItem');
    expect(socialDmBlock).toContain('resyncActiveDmFromCloudRef');

    const dmChannelStart = communityViewSource.indexOf("dmChannel.on('broadcast', { event: 'delete_dm_message' }");
    const dmChannelEnd = communityViewSource.indexOf("dmChannel.on('broadcast', { event: 'new_dm_message' }", dmChannelStart);
    expect(dmChannelStart).toBeGreaterThan(-1);
    expect(dmChannelEnd).toBeGreaterThan(dmChannelStart);
    const dmChannelMutBlock = communityViewSource.slice(dmChannelStart, dmChannelEnd);
    expect(dmChannelMutBlock).not.toContain('payload.content');
    expect(dmChannelMutBlock).not.toContain('edited: true');
    expect(dmChannelMutBlock).not.toContain('localStorage.setItem');
    expect(dmChannelMutBlock).toContain('scheduleDmCloudSync');
  });

  it('allows authenticated owner 2FA proof and Email OTP recovery in reset_password and secures ProfileView change-password modal', async () => {
    const env = nodeEnv();
    env.SPYTIFY_SESSION_SECRET = 'pw-reset-session-secret';
    env.SUPABASE_SERVICE_ROLE_KEY = 'srv-role-secret';
    env.VITE_SUPABASE_URL = 'https://example.supabase.co';

    const totpSecret = 'JBSWY3DPEHPK3PXP';
    const validTotp = await computeTestTotp(totpSecret, Date.now());
    const ownerSession = signSpytifySessionToken({
      userId: 'usr_owner_1',
      username: 'owner1',
      secret: 'pw-reset-session-secret',
    });

    const profileLoginScope = {
      id: 'usr_owner_1',
      username: 'owner1',
      email: 'owner1@example.com',
      two_factor_enabled: true,
      two_factor_secret: totpSecret,
      two_factor_scope: 'login',
    };

    // 1. Unauthenticated reset_password with totpCode still fails when two_factor_scope === 'login' (401)
    vi.stubGlobal(
      'fetch',
      vi.fn(async (url: string) => {
        if (String(url).includes('spytify_profiles?')) {
          return { ok: true, status: 200, text: async () => JSON.stringify([profileLoginScope]) };
        }
        return { ok: true, status: 200, text: async () => JSON.stringify([]) };
      })
    );
    const resUnauth401 = createMockRes();
    await accountHandler(
      {
        method: 'POST',
        headers: { origin: 'https://www.spytify.stream' },
        body: {
          action: 'reset_password',
          userId: 'usr_owner_1',
          totpCode: validTotp,
          newPassword: 'NewStrongPassword1!',
        },
      },
      resUnauth401
    );
    expect(resUnauth401.statusCode).toBe(401);

    // 2. Authenticated owner session + valid totpCode succeeds (200) even when two_factor_scope === 'login'
    let patchedPwd = false;
    vi.stubGlobal(
      'fetch',
      vi.fn(async (url: string, init?: RequestInit): Promise<any> => {
        if (init?.method === 'PATCH' && String(url).includes('spytify_profiles?id=eq.usr_owner_1')) {
          patchedPwd = true;
          return { ok: true, status: 200, text: async () => JSON.stringify([]) };
        }
        if (String(url).includes('spytify_profiles?')) {
          return { ok: true, status: 200, text: async () => JSON.stringify([profileLoginScope]) };
        }
        return { ok: true, status: 200, text: async () => JSON.stringify([]) };
      })
    );
    const resOwner200 = createMockRes();
    await accountHandler(
      {
        method: 'POST',
        headers: {
          origin: 'https://www.spytify.stream',
          authorization: `Bearer ${ownerSession}`,
        },
        body: {
          action: 'reset_password',
          userId: 'usr_owner_1',
          totpCode: validTotp,
          newPassword: 'NewStrongPassword1!',
        },
      },
      resOwner200
    );
    expect(resOwner200.statusCode).toBe(200);
    expect(patchedPwd).toBe(true);

    // 3. Valid Supabase Email OTP bearer token matching profile.email succeeds (200)
    env.VITE_SUPABASE_ANON_KEY = 'anon-key-test';
    let otpPatched = false;
    vi.stubGlobal(
      'fetch',
      vi.fn(async (url: string, init?: RequestInit): Promise<any> => {
        if (String(url).includes('/auth/v1/user')) {
          const userPayload = {
            id: 'sb_uid_1',
            email: 'owner1@example.com',
            app_metadata: { provider: 'email' },
            identities: [{ provider: 'email' }],
          };
          return {
            ok: true,
            status: 200,
            json: async () => userPayload,
            text: async () => JSON.stringify(userPayload),
          };
        }
        if (init?.method === 'PATCH' && String(url).includes('spytify_profiles?id=eq.usr_owner_1')) {
          otpPatched = true;
          return { ok: true, status: 200, text: async () => JSON.stringify([]) };
        }
        if (String(url).includes('spytify_profiles?')) {
          return { ok: true, status: 200, text: async () => JSON.stringify([profileLoginScope]) };
        }
        return { ok: true, status: 200, text: async () => JSON.stringify([]) };
      })
    );
    const resOtp200 = createMockRes();
    await accountHandler(
      {
        method: 'POST',
        headers: {
          origin: 'https://www.spytify.stream',
          authorization: 'Bearer supabase-email-otp-access-token',
        },
        body: {
          action: 'reset_password',
          userId: 'usr_owner_1',
          newPassword: 'NewStrongPassword2!',
        },
      },
      resOtp200
    );
    expect(resOtp200.statusCode).toBe(200);
    expect(otpPatched).toBe(true);

    // 4. Static regression check on ProfileView.tsx change-password flow
    expect(profileViewSource).not.toContain('google_linked');
    expect(profileViewSource).toContain('signInWithOtp');
    expect(profileViewSource).toContain('verifyOtp');
    expect(profileViewSource).toContain('PASSWORD_RESET_OTP_ACTIVE_KEY');
    expect(profileViewSource).toContain('otpAccessToken: verifiedOtpAccessToken');
    expect(profileViewSource).toContain('totpCode: verifiedTotpCode');
    expect(profileViewSource).toContain('if (!cloudOk)');
  });

  it('falls back to service_role/default anon key on /auth/v1/user when SUPABASE_ANON_KEY is stale and returns fresh token on reset_password', async () => {
    const env = nodeEnv();
    env.SPYTIFY_SESSION_SECRET = 'otp-fallback-session-secret';
    env.SUPABASE_SERVICE_ROLE_KEY = 'srv-role-secret';
    env.SUPABASE_ANON_KEY = 'stale-revoked-anon-key';
    env.VITE_SUPABASE_URL = 'https://example.supabase.co';

    const authHeadersSeen: string[] = [];
    vi.stubGlobal(
      'fetch',
      vi.fn(async (url: string, init?: RequestInit): Promise<any> => {
        if (String(url).includes('/auth/v1/user')) {
          const headers = (init?.headers || {}) as Record<string, string>;
          authHeadersSeen.push(headers.apikey || '');
          if (headers.apikey === 'stale-revoked-anon-key') {
            return {
              ok: false,
              status: 401,
              json: async () => ({ message: 'Invalid API key' }),
              text: async () => '{"message":"Invalid API key"}',
            };
          }
          const userPayload = { id: 'sb_uid_2', email: 'owner1@example.com' };
          return {
            ok: true,
            status: 200,
            json: async () => userPayload,
            text: async () => JSON.stringify(userPayload),
          };
        }
        if (init?.method === 'PATCH' && String(url).includes('spytify_profiles?id=eq.usr_owner_1')) {
          return { ok: true, status: 200, text: async () => JSON.stringify([]) };
        }
        if (String(url).includes('spytify_profiles?')) {
          return {
            ok: true,
            status: 200,
            text: async () =>
              JSON.stringify([{ id: 'usr_owner_1', username: 'owner1', email: 'owner1@example.com' }]),
          };
        }
        return { ok: true, status: 200, text: async () => JSON.stringify([]) };
      })
    );

    const resOtpFallback = createMockRes();
    await accountHandler(
      {
        method: 'POST',
        headers: {
          origin: 'https://www.spytify.stream',
          authorization: 'Bearer supabase-email-otp-fallback-token',
        },
        body: {
          action: 'reset_password',
          userId: 'usr_owner_1',
          newPassword: 'NewStrongPassword3!',
        },
      },
      resOtpFallback
    );

    expect(authHeadersSeen).toContain('stale-revoked-anon-key');
    expect(authHeadersSeen).toContain('srv-role-secret');
    expect(resOtpFallback.statusCode).toBe(200);
    expect(resOtpFallback.json().ok).toBe(true);
    expect(String(resOtpFallback.json().token || '')).toMatch(/^spytify_v1\./);
  });

  it('validates, escapes, archives, and emails bug report tickets via /api/support-ticket and protects ticket records in /api/community', async () => {
    expect(rootSupportTicketSource).toBe(siteSupportTicketSource);

    const env = nodeEnv();
    env.SUPABASE_SERVICE_ROLE_KEY = 'srv-role-secret';
    env.VITE_SUPABASE_URL = 'https://example.supabase.co';
    env.SPYTIFY_SESSION_SECRET = 'ticket-test-secret';

    // 1. Invalid email/title/description rejected with 400
    const res400 = createMockRes();
    await supportTicketHandler(
      {
        method: 'POST',
        headers: { origin: 'https://www.spytify.stream' },
        body: { email: 'not-an-email', title: 'ab', description: 'short' },
      },
      res400
    );
    expect(res400.statusCode).toBe(400);

    // 2. Graceful archive to Supabase when RESEND_API_KEY is unset (200 ok, saved: true, emailSent: false)
    delete env.RESEND_API_KEY;
    let archivedRecord: any = null;
    vi.stubGlobal(
      'fetch',
      vi.fn(async (url: string, init?: RequestInit): Promise<any> => {
        if (String(url).includes('spytify_direct_messages')) {
          archivedRecord = JSON.parse(String(init?.body || '{}'));
          return { ok: true, status: 201, text: async () => '' };
        }
        return { ok: true, status: 200, text: async () => '[]' };
      })
    );
    const resArchive = createMockRes();
    await supportTicketHandler(
      {
        method: 'POST',
        headers: { origin: 'https://www.spytify.stream' },
        body: {
          email: 'reporter@example.com',
          category: 'bug',
          title: 'Cannot open feedback link',
          description: 'Clicking the bug report button should open the built-in ticket modal cleanly.',
          appVersion: '1.4.0',
          username: 'tester',
        },
      },
      resArchive
    );
    expect(resArchive.statusCode).toBe(200);
    expect(resArchive.json()).toMatchObject({
      ok: true,
      saved: true,
      emailSent: false,
      supportEmail: 'spytifycorp@gmail.com',
    });
    expect(archivedRecord?.room_id).toBe('spytify_support_tickets');
    expect(archivedRecord?.id).toMatch(/^tkt_/);

    // 3. Sends email via Resend with Reply-To = user email, safe PNG attachments, and HTML-escaped fields when RESEND_API_KEY is configured
    env.RESEND_API_KEY = 're_test_key_123';
    let resendPayload: any = null;
    let archivedWithAttachment: any = null;
    const samplePngBase64 = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+a8bQAAAAASUVORK5CYII=';
    const samplePngDataUrl = `data:image/png;base64,${samplePngBase64}`;
    vi.stubGlobal(
      'fetch',
      vi.fn(async (url: string, init?: RequestInit): Promise<any> => {
        if (String(url) === 'https://api.resend.com/emails') {
          resendPayload = JSON.parse(String(init?.body || '{}'));
          return { ok: true, status: 200, text: async () => '{"id":"email_123"}' };
        }
        if (String(url).includes('spytify_direct_messages')) {
          archivedWithAttachment = JSON.parse(String(init?.body || '{}'));
          return { ok: true, status: 201, text: async () => '' };
        }
        return { ok: true, status: 200, text: async () => '[]' };
      })
    );
    const resResend = createMockRes();
    await supportTicketHandler(
      {
        method: 'POST',
        headers: { origin: 'https://www.spytify.stream' },
        body: {
          email: 'reporter2@example.com',
          category: 'security',
          title: 'XSS <script>alert(1)</script> probe',
          description: 'Detailed description containing <b>html</b> payload for escaping check.',
          attachments: [{ name: 'bug-proof.png', mimeType: 'image/png', dataUrl: samplePngDataUrl }],
          appVersion: '1.4.0',
          username: 'tester2',
        },
      },
      resResend
    );
    expect(resResend.statusCode).toBe(200);
    expect(resResend.json()).toMatchObject({
      ok: true,
      saved: true,
      emailSent: true,
      supportEmail: 'spytifycorp@gmail.com',
    });
    expect(resendPayload?.to).toEqual(['spytifycorp@gmail.com']);
    expect(resendPayload?.reply_to).toBe('reporter2@example.com');
    expect(resendPayload?.html).toContain('&lt;script&gt;alert(1)&lt;/script&gt;');
    expect(resendPayload?.html).not.toContain('<script>alert(1)</script>');
    expect(resendPayload?.attachments).toEqual([
      { filename: 'bug-proof.png', content: samplePngBase64, content_type: 'image/png' },
    ]);
    expect(String(archivedWithAttachment?.content || '')).toContain('bug-proof.png');
    expect(String(archivedWithAttachment?.content || '')).not.toContain('data:image/png');

    // Reject SVG or > 3 attachments cleanly with 400
    const resSvg400 = createMockRes();
    await supportTicketHandler(
      {
        method: 'POST',
        headers: { origin: 'https://www.spytify.stream', 'x-forwarded-for': '203.0.113.10' },
        body: {
          email: 'reporter2@example.com',
          category: 'bug',
          title: 'Invalid image type test',
          description: 'Trying to upload an SVG attachment should be blocked safely.',
          attachments: [{ name: 'evil.svg', mimeType: 'image/svg+xml', dataUrl: 'data:image/svg+xml;base64,PHN2Zz4=' }],
        },
      },
      resSvg400
    );
    expect(resSvg400.statusCode).toBe(400);

    const resTooMany400 = createMockRes();
    await supportTicketHandler(
      {
        method: 'POST',
        headers: { origin: 'https://www.spytify.stream', 'x-forwarded-for': '203.0.113.11' },
        body: {
          email: 'reporter2@example.com',
          category: 'bug',
          title: 'Too many images test',
          description: 'Trying to upload more than three images should be blocked safely.',
          attachments: Array.from({ length: 4 }, (_, i) => ({
            name: `img-${i}.png`,
            mimeType: 'image/png',
            dataUrl: samplePngDataUrl,
          })),
        },
      },
      resTooMany400
    );
    expect(resTooMany400.statusCode).toBe(400);

    // 4. Community API blocks accessing spytify_support_tickets or editing tkt_* records
    const callerToken = signSpytifySessionToken({
      userId: 'usr_attacker',
      username: 'attacker',
      secret: 'ticket-test-secret',
    });
    const resRoom403 = createMockRes();
    await communityHandler(
      {
        method: 'POST',
        headers: { origin: 'https://www.spytify.stream', authorization: `Bearer ${callerToken}` },
        body: { action: 'fetch_messages', roomId: 'spytify_support_tickets' },
      },
      resRoom403
    );
    expect(resRoom403.statusCode).toBe(403);

    const resTktEdit403 = createMockRes();
    await communityHandler(
      {
        method: 'POST',
        headers: { origin: 'https://www.spytify.stream', authorization: `Bearer ${callerToken}` },
        body: { action: 'edit_message', messageId: 'tkt_123456_abcdef', content: 'tampered' },
      },
      resTktEdit403
    );
    expect(resTktEdit403.statusCode).toBe(403);
  });

  it('revokes prior sessions via token_version, supports Upstash distributed rate limiting, hardens yt-search & protects Realtime calls/servers', async () => {
    // 1. All modified backend files are identically mirrored to website/api/
    expect(rootSecuritySource).toBe(siteSecuritySource);
    expect(rootAccountSource).toBe(siteAccountSource);
    expect(rootAuthSessionSource).toBe(siteAuthSessionSource);
    expect(rootYtSearchSource).toBe(siteYtSearchSource);
    expect(rootYtStreamSource).toBe(siteYtStreamSource);

    const env = nodeEnv();
    env.SPYTIFY_SESSION_SECRET = 'phase5-session-secret';
    env.SUPABASE_SERVICE_ROLE_KEY = 'srv-role-secret';
    env.VITE_SUPABASE_URL = 'https://example.supabase.co';

    const oldTokenV1 = signSpytifySessionToken({
      userId: 'usr_revoked_test',
      username: 'alice',
      tokenVersion: 1,
      secret: 'phase5-session-secret',
    });

    // Server DB currently has token_version = 2 -> old ver=1 token is rejected with 401
    vi.stubGlobal(
      'fetch',
      vi.fn(async (url: string): Promise<any> => {
        if (String(url).includes('select=token_version')) {
          return { ok: true, status: 200, text: async () => JSON.stringify([{ token_version: 2 }]) };
        }
        return { ok: true, status: 200, text: async () => '[]' };
      })
    );
    const resRevoked401 = createMockRes();
    await accountHandler(
      {
        method: 'POST',
        headers: { origin: 'https://www.spytify.stream', authorization: `Bearer ${oldTokenV1}` },
        body: { action: 'get_security_status', userId: 'usr_revoked_test' },
      },
      resRevoked401
    );
    expect(resRevoked401.statusCode).toBe(401);

    // 2. logout_all_devices increments token_version from 2 -> 3 and returns fresh ver=3 token
    sec.resetRateLimiterForTests();
    let bumpedPayload: any = null;
    vi.stubGlobal(
      'fetch',
      vi.fn(async (url: string, init?: RequestInit): Promise<any> => {
        if (String(url).includes('select=token_version')) {
          return { ok: true, status: 200, text: async () => JSON.stringify([{ token_version: 2 }]) };
        }
        if (init?.method === 'PATCH' && String(url).includes('spytify_profiles?id=eq.usr_revoked_test')) {
          bumpedPayload = JSON.parse(String(init?.body || '{}'));
          return { ok: true, status: 200, text: async () => '[]' };
        }
        if (String(url).includes('spytify_profiles?')) {
          return {
            ok: true,
            status: 200,
            text: async () => JSON.stringify([{ id: 'usr_revoked_test', username: 'alice', token_version: 2 }]),
          };
        }
        return { ok: true, status: 200, text: async () => '[]' };
      })
    );
    const validTokenV2 = signSpytifySessionToken({
      userId: 'usr_revoked_test',
      username: 'alice',
      tokenVersion: 2,
      secret: 'phase5-session-secret',
    });
    const resLogoutAll = createMockRes();
    await accountHandler(
      {
        method: 'POST',
        headers: { origin: 'https://www.spytify.stream', authorization: `Bearer ${validTokenV2}` },
        body: { action: 'logout_all_devices', userId: 'usr_revoked_test' },
      },
      resLogoutAll
    );
    expect(resLogoutAll.statusCode).toBe(200);
    expect(bumpedPayload?.token_version).toBe(3);
    expect(resLogoutAll.json().tokenVersion).toBe(3);
    const decodedFresh = sec.verifySpytifySessionToken(resLogoutAll.json().token, 'phase5-session-secret');
    expect(decodedFresh?.ver).toBe(3);

    // 3. Distributed rate limiter enforces Upstash pipeline limits with 429 and falls back when unset
    env.UPSTASH_REDIS_REST_URL = 'https://redis.upstash.io';
    env.UPSTASH_REDIS_REST_TOKEN = 'upstash-token-test';
    vi.stubGlobal(
      'fetch',
      vi.fn(async (url: string): Promise<any> => {
        if (String(url).includes('/pipeline')) {
          return {
            ok: true,
            status: 200,
            text: async () => JSON.stringify([{ result: 11 }, { result: 45000 }]),
          };
        }
        return { ok: true, status: 200, text: async () => '' };
      })
    );
    const rlRes429 = createMockRes();
    const rlAllowed = await sec.checkDistributedRateLimit(
      { headers: { 'x-forwarded-for': '203.0.113.9' } },
      rlRes429,
      { bucket: 'acct_login', limit: 10, windowMs: 60_000 }
    );
    expect(rlAllowed).toBe(false);
    expect(rlRes429.statusCode).toBe(429);
    delete env.UPSTASH_REDIS_REST_URL;
    delete env.UPSTASH_REDIS_REST_TOKEN;

    // 4. api/yt-search.js enforces Referer & REQUIRE_YT_AUTH=1
    const ytHotlink403 = createMockRes();
    await ytSearchHandler(
      {
        method: 'GET',
        url: '/api/yt-search?q=lofi',
        headers: { referer: 'https://evil-scraper.example/embed' },
      },
      ytHotlink403
    );
    expect(ytHotlink403.statusCode).toBe(403);

    env.REQUIRE_YT_AUTH = '1';
    const ytAuth401 = createMockRes();
    await ytSearchHandler(
      {
        method: 'GET',
        url: '/api/yt-search?q=lofi',
        headers: { origin: 'https://www.spytify.stream' },
      },
      ytAuth401
    );
    expect(ytAuth401.statusCode).toBe(401);
    delete env.REQUIRE_YT_AUTH;

    // 5. CommunityView disables unauthenticated broadcast takeover and routes server_updated/member_kicked through DB check
    expect(communityViewSource).toContain('verifyAndApplyServerStateFromCloudRef');
    const takeoverIdx = communityViewSource.indexOf("socialCh.on('broadcast', { event: 'voice_session_takeover' }");
    expect(takeoverIdx).toBeGreaterThan(-1);
    const takeoverSnippet = communityViewSource.slice(takeoverIdx, takeoverIdx + 240);
    expect(takeoverSnippet).not.toContain('handleLeaveVoiceCallRef');
  });

  it('reserves @spytify exclusively for spytifycorp@gmail.com and computes its deterministic official ID', () => {
    expect(accountHelpers.generateDeterministicUserId('spytifycorp@gmail.com')).toBe(
      'usr_9481e0971887170122'
    );
    expect(accountHelpers.isReservedUsernameForEmail('spytify', 'spytifycorp@gmail.com')).toBe(false);
    expect(accountHelpers.isReservedUsernameForEmail('spytify', 'impostor@gmail.com')).toBe(true);
    expect(accountHelpers.isReservedUsernameForEmail('admin', 'spytifycorp@gmail.com')).toBe(true);
  });

  it('enforces permissions on api/community.js pin_message and preserves message content via applyPinToEncodedContent', async () => {
    const pinnedPlain = communityHelpers.applyPinToEncodedContent(
      'Server announcement',
      true,
      'usr_owner',
      '2026-12-10T16:40:00.000Z'
    );
    expect(pinnedPlain).toContain('spytify-msg-v2:');
    const unpinnedPlain = communityHelpers.applyPinToEncodedContent(pinnedPlain, false, null, null);
    expect(unpinnedPlain).toBe('Server announcement');

    const env = nodeEnv();
    env.SPYTIFY_SESSION_SECRET = 'pin-test-session-secret';
    env.SUPABASE_SERVICE_ROLE_KEY = 'srv-role-secret';
    env.VITE_SUPABASE_URL = 'https://example.supabase.co';

    const memberToken = sec.signSpytifySessionToken({
      userId: 'usr_member',
      username: 'member_user',
      secret: env.SPYTIFY_SESSION_SECRET,
    });
    const ownerToken = sec.signSpytifySessionToken({
      userId: 'usr_owner',
      username: 'owner_user',
      secret: env.SPYTIFY_SESSION_SECRET,
    });
    const outsiderToken = sec.signSpytifySessionToken({
      userId: 'usr_outsider',
      username: 'outsider_user',
      secret: env.SPYTIFY_SESSION_SECRET,
    });
    const officialAdminToken = sec.signSpytifySessionToken({
      userId: 'usr_9481e0971887170122',
      username: 'spytifycorp',
      secret: env.SPYTIFY_SESSION_SECRET,
    });

    vi.stubGlobal(
      'fetch',
      vi.fn(async (url: string) => {
        const u = String(url);
        if (u.includes('spytify_community_messages?select=') && u.includes('msg_srv_1')) {
          return {
            ok: true,
            status: 200,
            text: async () =>
              JSON.stringify([{ id: 'msg_srv_1', server_id: 'srv_1', sender_id: 'usr_member', content: 'Hello server' }]),
          };
        }
        if (u.includes('spytify_direct_messages?select=') && u.includes('msg_srv_1')) {
          return { ok: true, status: 200, text: async () => JSON.stringify([]) };
        }
        if (u.includes('spytify_direct_messages?select=') && u.includes('msg_dm_1')) {
          return {
            ok: true,
            status: 200,
            text: async () =>
              JSON.stringify([
                { id: 'msg_dm_1', room_id: 'dm_usr_member_usr_owner', sender_id: 'usr_owner', content: 'DM note' },
              ]),
          };
        }
        if (u.includes('spytify_community_messages?select=') && u.includes('msg_dm_1')) {
          return { ok: true, status: 200, text: async () => JSON.stringify([]) };
        }
        if (u.includes('spytify_community_messages?select=') && u.includes('msg_spytify_official_welcome_v1')) {
          return { ok: true, status: 200, text: async () => JSON.stringify([]) };
        }
        if (u.includes('spytify_direct_messages?select=') && u.includes('msg_spytify_official_welcome_v1')) {
          return {
            ok: true,
            status: 200,
            text: async () =>
              JSON.stringify([
                {
                  id: 'msg_spytify_official_welcome_v1',
                  room_id: 'spytify_srv_chat_srv_spytify_official',
                  sender_id: 'usr_9481e0971887170122',
                  content: 'Welcome to Spytify',
                },
              ]),
          };
        }
        if (u.includes('spytify_community_servers') && u.includes('id=eq.srv_1')) {
          return {
            ok: true,
            status: 200,
            text: async () =>
              JSON.stringify([
                {
                  server_data: {
                    id: 'srv_1',
                    name: 'Test Server',
                    owner_id: 'usr_owner',
                    moderator_ids: [],
                    member_ids: ['usr_owner', 'usr_member'],
                  },
                },
              ]),
          };
        }
        return { ok: true, status: 200, text: async () => JSON.stringify([]) };
      })
    );

    const resSrvMember403 = createMockRes();
    await communityHandler(
      {
        method: 'POST',
        headers: { origin: 'https://www.spytify.stream', authorization: `Bearer ${memberToken}` },
        body: { action: 'pin_message', messageId: 'msg_srv_1', pinned: true },
      },
      resSrvMember403
    );
    expect(resSrvMember403.statusCode).toBe(403);

    const resSrvOwner200 = createMockRes();
    await communityHandler(
      {
        method: 'POST',
        headers: { origin: 'https://www.spytify.stream', authorization: `Bearer ${ownerToken}` },
        body: { action: 'pin_message', messageId: 'msg_srv_1', pinned: true },
      },
      resSrvOwner200
    );
    expect(resSrvOwner200.statusCode).toBe(200);
    expect(resSrvOwner200.json()?.pinned).toBe(true);

    const resDmOutsider403 = createMockRes();
    await communityHandler(
      {
        method: 'POST',
        headers: { origin: 'https://www.spytify.stream', authorization: `Bearer ${outsiderToken}` },
        body: { action: 'pin_message', messageId: 'msg_dm_1', pinned: true },
      },
      resDmOutsider403
    );
    expect(resDmOutsider403.statusCode).toBe(403);

    const resDmMember200 = createMockRes();
    await communityHandler(
      {
        method: 'POST',
        headers: { origin: 'https://www.spytify.stream', authorization: `Bearer ${memberToken}` },
        body: { action: 'pin_message', messageId: 'msg_dm_1', pinned: true },
      },
      resDmMember200
    );
    expect(resDmMember200.statusCode).toBe(200);
    expect(resDmMember200.json()?.pinned).toBe(true);

    const resOfficialAdmin200 = createMockRes();
    await communityHandler(
      {
        method: 'POST',
        headers: { origin: 'https://www.spytify.stream', authorization: `Bearer ${officialAdminToken}` },
        body: { action: 'pin_message', messageId: 'msg_spytify_official_welcome_v1', pinned: true },
      },
      resOfficialAdmin200
    );
    expect(resOfficialAdmin200.statusCode).toBe(200);
    expect(resOfficialAdmin200.json()?.pinned).toBe(true);
  });

  it('binds official/admin privileges to immutable user IDs instead of claimable usernames or emails', () => {
    expect(accountHelpers.isReservedUsernameForEmail('anhdangtutien', 'other@example.com')).toBe(true);
    expect(accountHelpers.isReservedUsernameForEmail('spytifycorp', 'other@example.com')).toBe(true);
    expect(accountHelpers.isProtectedAdminEmail('lenguyenminhtriet2077@gmail.com')).toBe(true);
    expect(accountHelpers.isProtectedAdminEmail('attacker@example.com')).toBe(false);

    const officialAdmins = communityHelpers.getOfficialAdminUserIds({});
    expect(officialAdmins.has('usr_9481e0971887170122')).toBe(true);
    expect(officialAdmins.has('anhdangtutien')).toBe(false);
    expect(officialAdmins.has('spytifycorp')).toBe(false);

    const profile = { id: 'usr_random_attacker', email: 'lenguyenminhtriet2077@gmail.com' };
    expect(
      adminConfigHelpers.isAuthorizedAdminProfile(profile, {}, {
        authType: 'spytify_session',
        userId: 'usr_random_attacker',
      })
    ).toBe(false);
    expect(
      adminConfigHelpers.isAuthorizedAdminProfile(profile, {}, {
        authType: 'supabase',
        email: profile.email,
        emailVerified: false,
      })
    ).toBe(false);
    expect(
      adminConfigHelpers.isAuthorizedAdminProfile(profile, {}, {
        authType: 'supabase',
        email: profile.email,
        emailVerified: true,
      })
    ).toBe(true);
    expect(
      adminConfigHelpers.isAuthorizedAdminProfile(
        { id: 'usr_ea9b7b2f6f64c38be1', email: 'random@example.com' },
        {},
        { authType: 'spytify_session', userId: 'usr_ea9b7b2f6f64c38be1' }
      )
    ).toBe(true);
  });

  it('only lets server managers purge server history and rejects future purge thresholds', async () => {
    const env = nodeEnv();
    env.SPYTIFY_SESSION_SECRET = 'purge-session-secret';
    env.SUPABASE_SERVICE_ROLE_KEY = 'srv-role-secret';
    env.VITE_SUPABASE_URL = 'https://example.supabase.co';

    const memberToken = signSpytifySessionToken({
      userId: 'usr_member',
      username: 'member_user',
      secret: 'purge-session-secret',
    });
    const ownerToken = signSpytifySessionToken({
      userId: 'usr_owner',
      username: 'owner_user',
      secret: 'purge-session-secret',
    });

    vi.stubGlobal(
      'fetch',
      vi.fn(async (url: string): Promise<any> => {
        if (String(url).includes('spytify_community_servers') && String(url).includes('id=eq.srv_purge')) {
          return {
            ok: true,
            status: 200,
            text: async () =>
              JSON.stringify([
                {
                  id: 'srv_purge',
                  owner_id: 'usr_owner',
                  deleted: false,
                  server_data: {
                    id: 'srv_purge',
                    owner_id: 'usr_owner',
                    member_ids: ['usr_owner', 'usr_member'],
                    moderator_ids: [],
                    kicked_ids: [],
                  },
                },
              ]),
          };
        }
        return { ok: true, status: 200, text: async () => JSON.stringify([]) };
      })
    );

    const pastIso = new Date(Date.now() - 86_400_000).toISOString();
    const memberPurge = createMockRes();
    await communityHandler(
      {
        method: 'POST',
        headers: { origin: 'https://www.spytify.stream', authorization: `Bearer ${memberToken}` },
        body: { action: 'purge_expired_messages', serverId: 'srv_purge', thresholdIso: pastIso },
      },
      memberPurge
    );
    expect(memberPurge.statusCode).toBe(403);

    const futurePurge = createMockRes();
    await communityHandler(
      {
        method: 'POST',
        headers: { origin: 'https://www.spytify.stream', authorization: `Bearer ${ownerToken}` },
        body: {
          action: 'purge_expired_messages',
          serverId: 'srv_purge',
          thresholdIso: new Date(Date.now() + 365 * 86_400_000).toISOString(),
        },
      },
      futurePurge
    );
    expect(futurePurge.statusCode).toBe(400);

    const ownerPurge = createMockRes();
    await communityHandler(
      {
        method: 'POST',
        headers: { origin: 'https://www.spytify.stream', authorization: `Bearer ${ownerToken}` },
        body: { action: 'purge_expired_messages', serverId: 'srv_purge', thresholdIso: pastIso },
      },
      ownerPurge
    );
    expect(ownerPurge.statusCode).toBe(200);
  });

  it('blocks catalog admin-only mutations for regular callers', async () => {
    const env = nodeEnv();
    env.SUPABASE_SERVICE_ROLE_KEY = 'catalog-rbac-service-role';
    env.SPYTIFY_SESSION_SECRET = 'catalog-rbac-session-secret';

    const regularToken = signSpytifySessionToken({
      userId: 'usr_catalog_regular_1',
      username: 'catalogregular',
      secret: 'catalog-rbac-session-secret',
    });

    vi.stubGlobal(
      'fetch',
      vi.fn().mockImplementation(async (url: string) => {
        if (String(url).includes('select=token_version')) {
          return { ok: true, status: 200, text: async () => JSON.stringify([{ token_version: 1 }]) };
        }
        if (String(url).includes('spytify_profiles')) {
          return {
            ok: true,
            status: 200,
            text: async () =>
              JSON.stringify([
                {
                  id: 'usr_catalog_regular_1',
                  username: 'catalogregular',
                  email: 'catalog-regular@example.com',
                },
              ]),
          };
        }
        return { ok: true, status: 200, text: async () => '[]' };
      })
    );

    const attempts: Array<{ action: string; body: Record<string, unknown>; expected: number }> = [
      { action: 'review_track', body: { trackId: 'trk_regular_1', decision: 'published' }, expected: 403 },
      {
        action: 'review_artist_profile',
        body: { artistId: 'art_regular_1', decision: 'approved' },
        expected: 403,
      },
      { action: 'delete_artist_profile', body: { artistId: 'art_regular_1' }, expected: 403 },
      { action: 'delete_album', body: { albumId: 'alb_regular_1' }, expected: 403 },
    ];

    for (const attempt of attempts) {
      const res = createMockRes();
      await catalogHandler(
        {
          method: 'POST',
          headers: { origin: 'https://www.spytify.stream', authorization: `Bearer ${regularToken}` },
          body: { action: attempt.action, ...attempt.body },
        },
        res
      );
      expect(res.statusCode, attempt.action).toBe(attempt.expected);
      expect(res.json()?.ok).toBe(false);
    }
  });
});
