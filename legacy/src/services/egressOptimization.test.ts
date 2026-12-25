import { beforeEach, describe, expect, it, vi } from 'vitest';
import { CHAT_IMAGE_PRESET } from '../utils/profileImage';
import { SUPABASE_SCHEMA_SQL } from './supabase';
import { resetR2AvailabilityForTests, uploadFileToR2, uploadImageToR2 } from './r2Storage';
// @ts-expect-error ESM serverless module without TypeScript declarations
import { parseFilePayload, parseImageDataUrl, sanitizeR2Scope, signR2PutRequest } from '../../api/r2-upload.js';
import r2ApiSource from '../../api/r2-upload.js?raw';
import websiteR2ApiSource from '../../website/api/r2-upload.js?raw';
import rootVercelJson from '../../vercel.json?raw';
import websiteVercelJson from '../../website/vercel.json?raw';
import supabaseSource from './supabase.ts?raw';
import communityViewSource from '../components/CommunityView.tsx?raw';
import appSource from '../App.tsx?raw';

describe('Supabase Egress & Cloudflare R2 optimizations', () => {
  beforeEach(() => {
    resetR2AvailabilityForTests();
    vi.restoreAllMocks();
  });

  it('tightens chat image compression budget while keeping 1280px max width', () => {
    expect(CHAT_IMAGE_PRESET.maxWidth).toBe(1280);
    expect(CHAT_IMAGE_PRESET.maxHeight).toBe(1280);
    expect(CHAT_IMAGE_PRESET.maxBytes).toBeLessThanOrEqual(100 * 1024);
  });

  it('provisions public CDN-cached spytify-chat-images Storage bucket in schema SQL', () => {
    expect(SUPABASE_SCHEMA_SQL).toContain("VALUES ('spytify-chat-images', 'spytify-chat-images', true, 524288)");
    expect(SUPABASE_SCHEMA_SQL).toContain('CREATE POLICY "Spytify chat images read"');
    expect(SUPABASE_SCHEMA_SQL).toContain('CREATE POLICY "Spytify chat images upload"');
  });

  it('excludes heavy avatar and banner blobs from fetchAllCloudProfiles and selects updated_at', () => {
    const start = supabaseSource.indexOf('export async function fetchAllCloudProfiles');
    const end = supabaseSource.indexOf('export async function fetchCloudProfileMediaByIds');
    expect(start).toBeGreaterThan(-1);
    expect(end).toBeGreaterThan(start);

    const body = supabaseSource.slice(start, end);
    expect(body).toContain("select('id, username, display_name, banner_color, bio, thought, updated_at')");
    expect(body).not.toContain(', avatar');
    expect(body).not.toContain(', banner,');
  });

  it('queries spytify_community_messages before legacy spytify_direct_messages for server chat', () => {
    const fnStart = supabaseSource.indexOf('export async function fetchCloudDirectMessages(');
    const fnEnd = supabaseSource.indexOf('export async function fetchCloudDmPartners(');
    expect(fnStart).toBeGreaterThan(-1);
    expect(fnEnd).toBeGreaterThan(fnStart);

    const block = supabaseSource.slice(fnStart, fnEnd);
    const serverCheckIdx = block.indexOf('const serverId = getServerIdFromChatRoom(roomId);');
    const communityIdx = block.indexOf(".from('spytify_community_messages')");
    const earlyReturnIdx = block.indexOf('if (!communityError && communityRows.length > 0)');
    expect(serverCheckIdx).toBeGreaterThan(-1);
    expect(communityIdx).toBeGreaterThan(serverCheckIdx);
    expect(earlyReturnIdx).toBeGreaterThan(communityIdx);
  });

  it('queries spytify_community_servers before conditionally falling back to legacy registry rows', () => {
    const fnStart = supabaseSource.indexOf('export async function fetchCloudServerMembershipAudit(');
    const fnEnd = supabaseSource.indexOf('export async function fetchCloudServersForUser(');
    expect(fnStart).toBeGreaterThan(-1);
    expect(fnEnd).toBeGreaterThan(fnStart);

    const block = supabaseSource.slice(fnStart, fnEnd);
    expect(block).toContain('const shouldQueryLegacy =');
    const communityIdx = block.indexOf(".from('spytify_community_servers')");
    const legacyGateIdx = block.indexOf('if (shouldQueryLegacy)');
    expect(communityIdx).toBeGreaterThan(-1);
    expect(legacyGateIdx).toBeGreaterThan(communityIdx);
  });

  it('provides lightweight fetchCloudMemberMusicLists without pulling profiles or history', () => {
    const fnStart = supabaseSource.indexOf('export async function fetchCloudMemberMusicLists(');
    const fnEnd = supabaseSource.indexOf('export const MAX_CHAT_MESSAGES_LIMIT');
    expect(fnStart).toBeGreaterThan(-1);
    expect(fnEnd).toBeGreaterThan(fnStart);

    const block = supabaseSource.slice(fnStart, fnEnd);
    expect(block).toContain(".from('spytify_albums')");
    expect(block).toContain(".from('spytify_favorites')");
    expect(block).not.toContain('spytify_profiles');
    expect(block).not.toContain('spytify_history');
  });

  it('uses Storage upload, lightweight member lists, incremental media sync, and stripped global broadcasts in CommunityView', () => {
    expect(communityViewSource).toContain('fetchCloudMemberMusicLists(memberId)');
    expect(communityViewSource).toContain('fetchCloudProfileMediaByIds(');
    expect(communityViewSource).toContain('uploadChatImage(');
    expect(communityViewSource).toContain("canvas.toDataURL('image/webp', 0.82)");
    expect(communityViewSource).toContain('shouldSendSupabaseHeartbeat = now - lastSupabaseHeartbeatAt >= 45000');
    expect(communityViewSource).toContain('const STALE_TIMEOUT_MS = 120_000;');
    expect(communityViewSource).toContain('image_url: stripDataUriForBroadcast(broadcastMsg.image_url)');
    expect(communityViewSource).toContain('image_url: stripDataUriForBroadcast(broadcastDmMsg.image_url)');
    expect(communityViewSource).toContain('fromUserAvatar: stripDataUriForBroadcast(currentUser.avatar)');
  });

  it('sends lightweight 50s background heartbeats without full presence payloads in App.tsx', () => {
    const hbStart = appSource.indexOf('bgHeartbeat = setInterval(() => {');
    expect(hbStart).toBeGreaterThan(-1);
    const hbSlice = appSource.slice(hbStart, hbStart + 350);
    expect(hbSlice).toContain('50_000');
    expect(hbSlice).toContain("event: 'user_presence_heartbeat'");
    expect(hbSlice).not.toContain("event: 'user_presence'");
  });

  it('sanitizes R2 scopes and validates image data URLs strictly', () => {
    expect(sanitizeR2Scope('../../etc/passwd')).toBe('etc/passwd');
    expect(sanitizeR2Scope('///user 123//room..name///')).toBe('user_123/room..name');
    expect(sanitizeR2Scope('')).toBe('general');

    const valid = parseImageDataUrl('data:image/webp;base64,UklGRh4AAABXRUJQVlA4');
    expect('error' in valid).toBe(false);
    if (!('error' in valid)) {
      expect(valid.mimeType).toBe('image/webp');
      expect(valid.ext).toBe('webp');
      expect(valid.buffer.length).toBeGreaterThan(0);
    }

    const badMime = parseImageDataUrl('data:text/html;base64,PHNjcmlwdD4=');
    expect(badMime).toEqual({ error: 'Unsupported image data URL format', status: 400 });

    const oversizedBase64 = 'A'.repeat(2_200_000);
    const oversized = parseImageDataUrl(`data:image/png;base64,${oversizedBase64}`);
    expect(oversized).toEqual({ error: 'Image exceeds 1.5 MiB limit', status: 413 });
  });

  it('generates valid AWS4-HMAC-SHA256 signatures and Cache-Control headers for R2 PUT uploads', () => {
    const signed = signR2PutRequest({
      accountId: 'acc123',
      accessKeyId: 'key123',
      secretAccessKey: 'secret456',
      bucket: 'spytify-media',
      objectKey: 'avatars/user_1/avatar.webp',
      bodyBuffer: new TextEncoder().encode('hello-r2'),
      contentType: 'image/webp',
      now: new Date('2026-12-09T12:00:00.000Z'),
    });

    expect(signed.url).toBe('https://acc123.r2.cloudflarestorage.com/spytify-media/avatars/user_1/avatar.webp');
    expect(signed.headers['x-amz-date']).toBe('20261209T120000Z');
    expect(signed.headers['x-amz-content-sha256']).toHaveLength(64);
    expect(signed.headers['Cache-Control']).toBe('public, max-age=31536000, immutable');
    expect(signed.headers.Authorization).toMatch(
      /^AWS4-HMAC-SHA256 Credential=key123\/20261209\/auto\/s3\/aws4_request, SignedHeaders=cache-control;content-type;host;x-amz-content-sha256;x-amz-date, Signature=[0-9a-f]{64}$/
    );
  });

  it('keeps api/r2-upload.js mirrored to website/api/r2-upload.js and POST enabled in Vercel CORS configs', () => {
    expect(r2ApiSource).toBe(websiteR2ApiSource);
    const rootParsed = JSON.parse(rootVercelJson);
    const websiteParsed = JSON.parse(websiteVercelJson);
    const rootMethods = rootParsed.headers[0].headers.find((h: any) => h.key === 'Access-Control-Allow-Methods')?.value;
    const siteMethods = websiteParsed.headers[0].headers.find((h: any) => h.key === 'Access-Control-Allow-Methods')?.value;
    expect(rootMethods).toContain('POST');
    expect(siteMethods).toContain('POST');
  });

  it('returns public R2 URL on 200 and falls back gracefully with cooldown on 503', async () => {
    const fetchMock = vi.fn().mockResolvedValueOnce({
      ok: true,
      status: 200,
      json: async () => ({ ok: true, url: 'https://cdn.spytify.stream/chat/srv/room/1.webp' }),
    });
    vi.stubGlobal('fetch', fetchMock);

    const url = await uploadImageToR2('chat', 'srv/room', 'data:image/webp;base64,UklGRh4=');
    expect(url).toBe('https://cdn.spytify.stream/chat/srv/room/1.webp');
    expect(fetchMock).toHaveBeenCalledTimes(1);

    const unconfiguredMock = vi.fn().mockResolvedValue({
      ok: false,
      status: 503,
      json: async () => ({ ok: false, configured: false }),
    });
    vi.stubGlobal('fetch', unconfiguredMock);

    const firstMiss = await uploadImageToR2('avatars', 'usr_1', 'data:image/webp;base64,UklGRh4=');
    const secondMiss = await uploadImageToR2('banners', 'usr_1', 'data:image/webp;base64,UklGRh4=');
    expect(firstMiss).toBeNull();
    expect(secondMiss).toBeNull();
    // Second call skips fetch immediately during cooldown
    expect(unconfiguredMock).toHaveBeenCalledTimes(1);
  });

  it('wires uploadImageToR2 into chat, avatars, banners, servers, and bot avatars in supabase.ts', () => {
    expect(supabaseSource).toMatch(/uploadImageToR2\(\s*'chat'/);
    expect(supabaseSource).toContain("uploadImageToR2('avatars', userId, compressedAvatar)");
    expect(supabaseSource).toContain("uploadImageToR2('banners', userId, compressedBanner)");
    expect(supabaseSource).toContain("uploadImageToR2('servers', server.id, resolvedIcon)");
    expect(supabaseSource).toMatch(/uploadImageToR2\(\s*'bots'/);
    expect(supabaseSource).toContain('uploadFileToR2(`${serverId}/${channelId}`, file)');
    expect(supabaseSource).toContain('export async function downloadChatFile(storagePath: string, publicUrl?: string)');
  });

  it('validates file attachment payloads, signs Content-Disposition, and supports uploadFileToR2 with 503 fallback', async () => {
    const parsedFile = parseFilePayload({
      dataBase64: 'SGVsbG8gUmVwb3J0',
      fileName: '../../secret "notes".pdf',
      mimeType: 'application/pdf',
    });
    expect('error' in parsedFile).toBe(false);
    if (!('error' in parsedFile)) {
      expect(parsedFile.ext).toBe('pdf');
      expect(parsedFile.mimeType).toBe('application/pdf');
      expect(parsedFile.contentDisposition).toBe('attachment; filename="secret _notes_.pdf"');
    }

    const oversizedFile = parseFilePayload({
      dataBase64: 'A'.repeat(2_200_000),
      fileName: 'big.zip',
      mimeType: 'application/zip',
    });
    expect(oversizedFile).toEqual({ error: 'File exceeds 1.5 MiB limit', status: 413 });

    const signedWithDisposition = signR2PutRequest({
      accountId: 'acc123',
      accessKeyId: 'key123',
      secretAccessKey: 'secret456',
      bucket: 'spytify-media',
      objectKey: 'files/srv/ch/report.pdf',
      bodyBuffer: new TextEncoder().encode('pdf-bytes'),
      contentType: 'application/pdf',
      contentDisposition: 'attachment; filename="report.pdf"',
      now: new Date('2026-12-09T12:00:00.000Z'),
    });
    expect(signedWithDisposition.headers['Content-Disposition']).toBe('attachment; filename="report.pdf"');
    expect(signedWithDisposition.headers.Authorization).toContain(
      'SignedHeaders=cache-control;content-disposition;content-type;host;x-amz-content-sha256;x-amz-date'
    );

    const fetchMock = vi.fn().mockResolvedValueOnce({
      ok: true,
      status: 200,
      json: async () => ({
        ok: true,
        key: 'files/srv/ch/1-notes.txt',
        url: 'https://cdn.spytify.stream/files/srv/ch/1-notes.txt',
      }),
    });
    vi.stubGlobal('fetch', fetchMock);
    const mockFile = new File(['hello world'], 'notes.txt', { type: 'text/plain' });
    const uploaded = await uploadFileToR2('srv/ch', mockFile);
    expect(uploaded).toEqual({
      url: 'https://cdn.spytify.stream/files/srv/ch/1-notes.txt',
      key: 'files/srv/ch/1-notes.txt',
    });

    vi.stubGlobal(
      'fetch',
      vi.fn().mockResolvedValue({
        ok: false,
        status: 503,
        json: async () => ({ ok: false }),
      })
    );
    const fallback = await uploadFileToR2('srv/ch', mockFile);
    expect(fallback).toBeNull();
  });
});
