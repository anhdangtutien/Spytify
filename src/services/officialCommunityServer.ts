import { CommunityMessage, CommunityServer } from '../types';
import {
  fetchCloudServerById,
  isSupabaseConfigured,
  pushCloudDirectMessage,
  pushCloudServer,
} from './supabase';

export const OFFICIAL_COMMUNITY_SERVER_ID = 'srv_spytify_official';
export const OFFICIAL_COMMUNITY_OWNER_ID = 'spytify_official_team';
export const OFFICIAL_COMMUNITY_WELCOME_CHANNEL_ID = 'ch_official_welcome';
export const OFFICIAL_COMMUNITY_GENERAL_CHANNEL_ID = 'ch_official_general';
export const OFFICIAL_COMMUNITY_MUSIC_CHANNEL_ID = 'ch_official_music';
export const OFFICIAL_COMMUNITY_VOICE_CHANNEL_ID = 'ch_official_voice';
export const OFFICIAL_COMMUNITY_WELCOME_MESSAGE_ID = 'msg_spytify_official_welcome_v1';
export const OFFICIAL_COMMUNITY_CREATOR_USERNAME = 'anhdangtutien';

const OPTED_OUT_KEY_PREFIX = 'spytify_left_official_server_';
const OFFICIAL_SERVER_CREATED_AT = '2026-01-01T00:00:00.000Z';

function getOptOutKey(userId?: string | null): string | null {
  const clean = (userId || '').trim();
  if (!clean || clean === 'usr_me') return null;
  return `${OPTED_OUT_KEY_PREFIX}${clean}`;
}

export function hasOptedOutOfficialServer(userId?: string | null): boolean {
  const key = getOptOutKey(userId);
  if (!key) return false;
  try {
    if (typeof localStorage === 'undefined') return false;
    return localStorage.getItem(key) === '1';
  } catch {
    return false;
  }
}

export function markOfficialServerOptedOut(userId?: string | null): void {
  const key = getOptOutKey(userId);
  if (!key) return;
  try {
    if (typeof localStorage === 'undefined') return;
    localStorage.setItem(key, '1');
  } catch {}
}

export function clearOfficialServerOptOut(userId?: string | null): void {
  const key = getOptOutKey(userId);
  if (!key) return;
  try {
    if (typeof localStorage === 'undefined') return;
    localStorage.removeItem(key);
  } catch {}
}

function isCreatorUsername(username?: string | null): boolean {
  return (username || '').trim().toLowerCase() === OFFICIAL_COMMUNITY_CREATOR_USERNAME;
}

export function createOfficialCommunityServerTemplate(
  userId?: string | null,
  username?: string | null
): CommunityServer {
  const cleanUserId = (userId || '').trim();
  const isCreator = isCreatorUsername(username);
  const resolvedOwnerId = isCreator && cleanUserId ? cleanUserId : OFFICIAL_COMMUNITY_OWNER_ID;
  return {
    id: OFFICIAL_COMMUNITY_SERVER_ID,
    name: 'Cộng đồng Spytify',
    description:
      'Kênh cộng đồng chính thức của Spytify — nơi gửi lời cảm ơn, giao lưu, chia sẻ nhạc & góp ý tính năng.',
    icon: '🎧',
    badge: isCreator && cleanUserId ? 'OWNER' : 'MEMBER',
    accent_color: '#FF2A55',
    is_verified: true,
    is_official: true,
    is_custom: true,
    owner_id: resolvedOwnerId,
    allow_member_invites: true,
    channels: [
      {
        id: OFFICIAL_COMMUNITY_WELCOME_CHANNEL_ID,
        name: 'chào-mừng',
        type: 'text',
        topic: 'Lời cảm ơn chân thành & giới thiệu Cộng đồng Spytify',
      },
      {
        id: OFFICIAL_COMMUNITY_GENERAL_CHANNEL_ID,
        name: 'trò-chuyện-chung',
        type: 'text',
        topic: 'Trò chuyện, góp ý tính năng và kết bạn cùng cộng đồng Spytify',
      },
      {
        id: OFFICIAL_COMMUNITY_MUSIC_CHANNEL_ID,
        name: 'chia-sẻ-nhạc',
        type: 'text',
        topic: 'Chia sẻ bài hát, album hay hoặc gọi Bot nhạc bằng /p',
      },
      {
        id: OFFICIAL_COMMUNITY_VOICE_CHANNEL_ID,
        name: 'Phòng Nghe Nhạc & Giao Lưu',
        type: 'voice',
        topic: 'Phòng thoại chung của cộng đồng Spytify',
      },
    ],
    member_ids: cleanUserId ? Array.from(new Set([cleanUserId, 'usr_music_bot'])) : ['usr_music_bot'],
    moderator_ids: [],
    kicked_ids: [],
    opted_out_ids: [],
  };
}

export function buildOfficialWelcomeMessage(): CommunityMessage {
  const content = [
    '🎧 Chào mừng bạn đến với Cộng đồng Spytify!',
    '',
    'Cảm ơn bạn thật nhiều vì đã tải xuống, tin tưởng và sử dụng Spytify để nghe nhạc mỗi ngày ❤️',
    'Mỗi lượt cài đặt, góp ý sửa lỗi hay chia sẻ một bài hát từ bạn đều là động lực rất lớn giúp mình tiếp tục cải thiện ứng dụng tốt hơn từng bản cập nhật.',
    '',
    '📌 Tại đây bạn có thể:',
    '• Ghé #trò-chuyện-chung để giao lưu, báo lỗi hoặc đề xuất tính năng mới',
    '• Ghé #chia-sẻ-nhạc để gửi bài hát/album tâm đắc hoặc mở nhạc cùng nhau qua /p',
    '• Vào Phòng Nghe Nhạc & Giao Lưu nếu muốn nghe nhạc chung theo thời gian thực',
    '',
    '💡 Lưu ý nhỏ: Đây hoàn toàn là một máy chủ Spy Jam bình thường dành cho cộng đồng — nếu bạn thích không gian riêng tư hơn, bạn có thể bấm "Rời máy chủ" bất cứ lúc nào và app sẽ không tự động thêm lại đâu nhé.',
    '',
    '— Thank you so much for using Spytify! Enjoy your music — you can freely leave this server anytime if you prefer. —',
  ].join('\n');

  return {
    id: OFFICIAL_COMMUNITY_WELCOME_MESSAGE_ID,
    server_id: OFFICIAL_COMMUNITY_SERVER_ID,
    channel_id: OFFICIAL_COMMUNITY_WELCOME_CHANNEL_ID,
    user_id: OFFICIAL_COMMUNITY_OWNER_ID,
    username: 'spytify',
    display_name: 'Spytify Team • Official',
    avatar: null,
    content,
    created_at: OFFICIAL_SERVER_CREATED_AT,
  };
}

export function mergeUserIntoOfficialServer(
  existingServer: CommunityServer | null,
  userId: string,
  username?: string | null
): { server: CommunityServer | null; optedOut: boolean; changed: boolean } {
  const cleanUserId = (userId || '').trim();
  if (!cleanUserId) {
    return { server: existingServer, optedOut: false, changed: false };
  }

  if (hasOptedOutOfficialServer(cleanUserId)) {
    return { server: null, optedOut: true, changed: false };
  }

  if (
    existingServer &&
    (existingServer.opted_out_ids?.includes(cleanUserId) ||
      existingServer.kicked_ids?.includes(cleanUserId))
  ) {
    markOfficialServerOptedOut(cleanUserId);
    return { server: null, optedOut: true, changed: false };
  }

  if (!existingServer) {
    return {
      server: createOfficialCommunityServerTemplate(cleanUserId, username),
      optedOut: false,
      changed: true,
    };
  }

  const prevMembers = Array.isArray(existingServer.member_ids) ? existingServer.member_ids : [];
  const prevMods = Array.isArray(existingServer.moderator_ids) ? existingServer.moderator_ids : [];
  const isCreator = isCreatorUsername(username);
  const hadMember = prevMembers.includes(cleanUserId);
  const hadBot = prevMembers.includes('usr_music_bot');
  const nextOwnerId = isCreator ? cleanUserId : existingServer.owner_id || OFFICIAL_COMMUNITY_OWNER_ID;
  const ownerNeedsClaim = isCreator && existingServer.owner_id !== cleanUserId;
  const ownerInMods = isCreator && prevMods.includes(cleanUserId);

  const nextMembers = Array.from(
    new Set([...prevMembers, cleanUserId, 'usr_music_bot'].filter(id => id && id !== 'usr_me'))
  );
  const nextMods = isCreator ? prevMods.filter(id => id !== cleanUserId) : prevMods;
  const changed =
    !hadMember ||
    !hadBot ||
    ownerNeedsClaim ||
    ownerInMods ||
    !existingServer.is_custom ||
    !existingServer.is_official;

  return {
    server: {
      ...existingServer,
      id: OFFICIAL_COMMUNITY_SERVER_ID,
      owner_id: nextOwnerId,
      is_verified: true,
      is_official: true,
      is_custom: true,
      badge: nextOwnerId === cleanUserId ? 'OWNER' : prevMods.includes(cleanUserId) ? 'MOD' : 'MEMBER',
      member_ids: nextMembers,
      moderator_ids: nextMods,
    },
    optedOut: false,
    changed,
  };
}

export function removeUserFromOfficialServer(
  existingServer: CommunityServer,
  userId: string
): CommunityServer {
  const cleanUserId = (userId || '').trim();
  const prevMembers = Array.isArray(existingServer.member_ids) ? existingServer.member_ids : [];
  const prevMods = Array.isArray(existingServer.moderator_ids) ? existingServer.moderator_ids : [];
  const prevOptedOut = Array.isArray(existingServer.opted_out_ids) ? existingServer.opted_out_ids : [];

  return {
    ...existingServer,
    id: OFFICIAL_COMMUNITY_SERVER_ID,
    is_custom: true,
    is_official: true,
    member_ids: prevMembers.filter(id => id !== cleanUserId && id !== 'usr_me'),
    moderator_ids: prevMods.filter(id => id !== cleanUserId && id !== 'usr_me'),
    opted_out_ids: cleanUserId
      ? Array.from(new Set([...prevOptedOut, cleanUserId]))
      : prevOptedOut,
  };
}

export async function ensureOfficialCommunityServerForUser(
  userId: string,
  username?: string | null
): Promise<CommunityServer | null> {
  const cleanUserId = (userId || '').trim();
  if (!cleanUserId || hasOptedOutOfficialServer(cleanUserId)) {
    return null;
  }

  if (!isSupabaseConfigured()) {
    return createOfficialCommunityServerTemplate(cleanUserId, username);
  }

  try {
    const cloudSrv = (await fetchCloudServerById(OFFICIAL_COMMUNITY_SERVER_ID)) as CommunityServer | null;
    const { server, optedOut, changed } = mergeUserIntoOfficialServer(cloudSrv, cleanUserId, username);
    if (optedOut || !server) {
      return null;
    }

    if (changed) {
      await pushCloudServer(server).catch(() => false);
    }

    const welcomeMsg = buildOfficialWelcomeMessage();
    try {
      await pushCloudDirectMessage({
        id: OFFICIAL_COMMUNITY_WELCOME_MESSAGE_ID,
        room_id: `spytify_srv_chat_${OFFICIAL_COMMUNITY_SERVER_ID}`,
        sender_id: OFFICIAL_COMMUNITY_OWNER_ID,
        receiver_id: OFFICIAL_COMMUNITY_WELCOME_CHANNEL_ID,
        sender_username: welcomeMsg.username,
        sender_display_name: welcomeMsg.display_name,
        sender_avatar: null,
        content: welcomeMsg.content,
        created_at: welcomeMsg.created_at,
        sent_at: welcomeMsg.created_at,
      });
    } catch {}

    return server;
  } catch {
    return createOfficialCommunityServerTemplate(cleanUserId, username);
  }
}

export async function leaveOfficialCommunityServer(
  userId: string,
  fallbackServer: CommunityServer
): Promise<CommunityServer> {
  markOfficialServerOptedOut(userId);
  let latest: CommunityServer = fallbackServer;
  if (isSupabaseConfigured()) {
    try {
      const cloudSrv = (await fetchCloudServerById(OFFICIAL_COMMUNITY_SERVER_ID)) as CommunityServer | null;
      if (cloudSrv) {
        latest = cloudSrv;
      }
    } catch {}
  }
  const updated = removeUserFromOfficialServer(latest, userId);
  if (isSupabaseConfigured()) {
    await pushCloudServer(updated).catch(() => false);
  }
  return updated;
}
