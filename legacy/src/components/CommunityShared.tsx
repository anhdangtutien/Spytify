// Shared module-level types, constants and helpers extracted from CommunityView.tsx.
import React, { Suspense, lazy, useState, useEffect, useLayoutEffect, useRef, useMemo, useCallback } from 'react';
import { createPortal } from 'react-dom';
import { invoke } from '@tauri-apps/api/core';
import { listen } from '@tauri-apps/api/event';
import { 
  Radio, MessageSquare, Headphones, Users, Disc, Play, Pause, Send, Clock, 
  Music, Plus, Hash, Volume2, Activity, Share2,
  Mic, MicOff, Phone, PhoneCall, PhoneOff, VolumeX, Signal, Shield,
  X, Sparkles, Palette, Check, Settings, Sliders, Volume1, RotateCcw, CheckCircle2,
  MoreVertical, UserPlus, UserCheck, Heart, UserMinus, Trash2, Copy, Crown,
  Search, ShieldAlert, AlertCircle, Edit3, EyeOff, Lock, LogIn,
  Monitor, MonitorOff, Image as ImageIcon, Paperclip, Maximize2, Minimize2, LayoutGrid, Download, Tag, FileText,
  ListMusic, SkipForward, Square, AlertTriangle, LogOut,
  Video, VideoOff, ChevronDown, ChevronUp, ChevronRight, Bell, BellOff, Move, Menu,
  Sun, Moon, Globe, Laptop, Home, FolderPlus, Tv, Upload, Crop, User as UserIcon, CornerUpLeft, Smile, Pin, Pencil, History, RefreshCw
} from 'lucide-react';
import { Track, User, UserAlbum, CommunityServer, CommunityChannel, CommunityMessage, CommunityFileAttachment, MessageEditHistoryEntry, MessageReplyRef, SharedAlbumEmbed, StageSession, VoiceParticipant, CommunityUserProfile, CommunityServerTag, SearchResult, RequestBotTrack } from '../types';
import {
  sanitizeRealtimeCommunityMessage,
  sanitizeCloudServer,
} from '../utils/communitySanitizer';
import {
  getSupabaseClient,
  cloudSyncPush,
  fetchCloudMemberMusicLists,
  MAX_CHAT_MESSAGES_LIMIT,
  fetchCloudDirectMessagesAuthoritative,
  fetchCloudDmPartners,
  fetchIncomingCloudDirectMessages,
  pushCloudDirectMessage,
  uploadChatFile,
  uploadChatImage,
  downloadChatFile,
  MAX_CHAT_FILE_SIZE,
  fetchAllCloudProfiles,
  fetchCloudProfilesByIds,
  fetchCloudProfileMediaByIds,
  fetchCloudProfileUpdatesSince,
  fetchCloudFollowGraph,
  pushCloudFollow,
  removeCloudFollow,
  CloudFollowEdge,
  pushCloudServer,
  deleteCloudServer,
  getDeletedServerIds,
  recordDeletedServerId,
  isServerDeleted,
  fetchCloudServerById,
  fetchCloudServersForUser,
  fetchCloudServerMembershipAudit,
  pushCloudServerInvite,
  removeCloudServerInvite,
  fetchCloudServerInvites,
  deleteCloudChannelMessages,
  purgeCloudExpiredMessages,
  purgeCloudExpiredDirectMessages,
  pushCloudDmAutoDelete,
  fetchCloudDmAutoDelete,
  deleteCloudDirectMessage,
  deleteCloudServerMessage,
  editCloudDirectMessage,
  editCloudServerMessage,
  pinCloudMessage,
  clearCloudDirectMessages,
  isSupabaseConfigured,
  CloudServerInvite,
} from '../services/supabase';
import {
  CloudReadState,
  cloudFetchReadState,
  cloudPushReadState,
  createEmptyReadState,
  findAdvancedReadTargets,
  loadLocalReadState,
  maxIsoTimestamp,
  mergeReadStates,
  saveLocalReadState,
  shouldCountIncomingDmAsUnread,
} from '../services/readStateSync';
import {
  OFFICIAL_COMMUNITY_OWNER_ID,
  OFFICIAL_COMMUNITY_SERVER_ID,
  OFFICIAL_COMMUNITY_WELCOME_MESSAGE_ID,
  isOfficialCommunityAdmin,
  hasOptedOutOfficialServer,
  markOfficialServerOptedOut,
  clearOfficialServerOptOut,
  createOfficialCommunityServerTemplate,
  buildOfficialWelcomeMessage,
  normalizeOfficialWelcomeMessage,
  ensureOfficialCommunityServerForUser,
  leaveOfficialCommunityServer,
} from '../services/officialCommunityServer';
import { LanguageCode, getTranslation, pickLang } from '../locales/i18n';
import { getContrastTextColor, getReadableAccentColor, formatCleanNotificationText, toPerceptualVolume, toPerceptualPlayerPercent, deduplicateTracks } from '../utils/trackUtils';
import { resolveUnblockedAudioVideoId } from '../services/sevenCloudsResolver';
import { SpyJamIcon } from './Icons';
import { livekitVoice } from '../services/livekit';
import { MarqueeText } from './MarqueeText';
import { WatchPartyStage, WatchPartyState, WatchPartyTickPayload } from './WatchPartyStage';
import { startIncomingRingtone, stopIncomingRingtone } from '../utils/ringtone';
import {
  IncomingVoiceInviteItem,
  getVoiceInviteKey,
  isDmVoiceInvite,
  pruneExpiredVoiceInvites,
  removeVoiceInviteFromQueue,
  upsertVoiceInviteQueue,
} from '../utils/voiceInviteQueue';
import { ImageCropModal } from './ImageCropModal';
import { FeatureNoticeModal, FeatureNoticeState } from './FeatureNoticeModal';
import { VoiceInviteDeck } from './VoiceInviteDeck';
import { PrivateCallStage } from './PrivateCallStage';
import {
  ActiveDmRejoinBanner,
  DM_CALL_RECONNECT_GRACE_SECONDS,
  DM_CALL_RING_TIMEOUT_SECONDS,
  getDmCallTimeoutSeconds,
  isGraceBannerActive,
  resolveDmCallWaitMode,
  shouldPlayOutgoingRingtone,
} from '../utils/dmCallLifecycle';
import {
  encodeDmCallLogContent,
  formatDmCallLogText,
  parseDmCallLogContent,
} from '../utils/dmCallLogMessage';
import { ProfileImageKind, normalizeChatImage, normalizeAvatarImage, compressProfileImageDataUrl, extractPastedImageFile, dataUrlToBlob, getImageExtensionFromUrl } from '../utils/profileImage';
import { uploadImageToR2 } from '../services/r2Storage';
import {
  DEFAULT_MIC_SENSITIVITY,
  buildMicConstraints,
  buildScreenShareVideoConstraints,
  clampMicSensitivity,
  computeMicLevelFromTimeDomain,
  evaluateNoiseGate,
} from '../utils/voiceAudioSettings';
import {
  SlashCommandItem,
  BOT_SLASH_COMMANDS,
  filterSlashCommands,
  matchSlashBotMention,
  matchPlayAlbumQuery,
} from './community/slashCommands';
import {
  MessageReactionsBar,
  ReplyQuotePreview,
  ReplyComposerBanner,
} from './community/MessageReactionsBar';
import { AlbumShareCard, AlbumSharePickerPopover } from './community/AlbumShareCard';
import { encodeMessageEnvelope, toggleReactionMap } from '../services/messageEnvelope';
import { DM_P2P_FALLBACK_TIMEOUT_MS, shouldPreferP2PForDmCall } from '../services/dmCallTransport';


export const BotCustomizerModal = lazy(() =>
  import('./community/BotCustomizerModal').then(m => ({ default: m.BotCustomizerModal }))
);
export const CreateServerModal = lazy(() =>
  import('./community/CreateServerModal').then(m => ({ default: m.CreateServerModal }))
);
export type { SlashCommandItem };
export { BOT_SLASH_COMMANDS };

export const isTauriRuntime = () =>
  typeof window !== 'undefined' &&
  ('__TAURI__' in window || '__TAURI_INTERNALS__' in window) &&
  !Boolean((window as any).__TAURI_WEB_SHIM__);

export interface MiniSpyJamSession {
  connected: boolean;
  serverId: string | null;
  serverName: string;
  channelId: string | null;
  channelName: string;
  isDmCall: boolean;
  isMuted: boolean;
  isDeafened: boolean;
  watchPartyOpen: boolean;
  watchPartyTitle: string | null;
  watchPartyIsPlaying: boolean;
}

export interface MiniSpyJamActions {
  toggleMute: () => void;
  toggleDeafen: () => void;
  toggleWatchPartyPlayPause: () => void;
  returnToVoiceRoom: () => void;
  leaveVoice: () => void;
}

export interface CommunityViewProps {
  currentUser: User | null;
  albums?: UserAlbum[];
  currentTrack: Track | null;
  isPlaying: boolean;
  onPlayTrack: (track: Track, customQueue?: Track[], customContextLabel?: string) => void;
  onPauseTrack?: () => void;
  onOpenAuth?: () => void;
  onUpdateBio?: (bio: string) => void;
  onUpdateThought?: (thought: string) => void;
  onUpdateDisplayName?: (displayName: string) => void;
  onUpdateAvatar?: (avatar: string) => void;
  onUpdateBanner?: (banner: string | null, bannerColor?: string | null, localFullResBanner?: string | null) => void;
  onCloudProfileUpdate?: (profile: {
    avatar?: string | null;
    bio?: string | null;
    thought?: string | null;
    display_name?: string | null;
    banner?: string | null;
    banner_color?: string | null;
  }) => void;
  accentColor?: string;
  language?: LanguageCode;
  themeMode?: 'dark' | 'light';
  onActiveServerChange?: (server: CommunityServer | null) => void;
  onIncomingVoiceCall?: () => void;
  screenShareFps: 30 | 60;
  onScreenShareFpsChange: (fps: 30 | 60) => void;
  isStandaloneDiscordMode?: boolean;
  onLogout?: () => void;
  onToggleTheme?: () => void;
  onLanguageChange?: (lang: LanguageCode) => void;
  onOpenProfileSettings?: () => void;
  onOpenRemote?: () => void;
  onAddToAlbum?: (track: Track) => void;
  onSaveSharedAlbum?: (album: SharedAlbumEmbed) => void;
  isDesktopHostOnline?: boolean;
  onBackgroundActivityChange?: (active: boolean) => void;
  onUnreadCountChange?: (count: number) => void;
  /** Fires once the initial server config, channel messages and member data finished loading. */
  onInitialDataReady?: () => void;
  externalAcceptedInvite?: any | null;
  onConsumeExternalInvite?: () => void;
  externalDismissInviteNonce?: number;
  externalDismissInviteKey?: string;
  isCommunityVisible?: boolean;
  onVoiceSessionChange?: (session: MiniSpyJamSession | null) => void;
  voiceActionsRef?: React.MutableRefObject<MiniSpyJamActions | null>;
  onBackgroundSocialAlert?: (alert: {
    kind: 'voice_invite' | 'voice_cancel' | 'dm' | 'mention' | 'follow';
    invite?: any;
    title?: string;
    body?: string;
    avatar?: string | null;
  }) => void;
}

// Default DJ stage track (Cyberpunk Synthwave Radio 24/7)
export const DEFAULT_DJ_TRACK: Track = {
  id: 'yt_after_dark',
  title: 'After Dark (Cyberpunk Radio 24/7)',
  artist: 'Mr.Kitty',
  album: 'Cyberpunk Synthwave 24/7',
  duration_secs: 259,
  path_or_url: 'sVx1mJDeUj8',
  source: 'youtube',
  cover_art: 'https://images.unsplash.com/photo-1508700115892-45ecd05ae2ad?w=500&auto=format&fit=crop&q=60',
};

// Available Resident DJ Bots for 24/7 Radio Voice Channels
export const DJ_BOT_OPTIONS = [
  {
    id: 'usr_host',
    name: 'DJ CyberHawk',
    genre: 'Cyberpunk & Synthwave Radio 24/7',
    liveStreamId: '4xDzrJKXOOY',
    liveStreamTitle: '🔴 Synthwave Radio 24/7 (Lofi Girl)',
    backupStreams: [
      { id: '5yx6BWlEVcY', title: '🔴 ChillSynth FM 24/7 (Synthwave Radio)' },
      { id: '8GW6sLrK40k', title: '🔴 Resonance Retro Synth Radio' },
      { id: 'MV_3Dpw-BRY', title: '🔴 Kavinsky Nightcall Electro Radio' },
      { id: 'mky64VkgkME', title: '🔴 Memory Reboot Cyber Radio' },
    ],
    trackName: '🔴 Synthwave Radio 24/7 (Lofi Girl)',
    track: {
      id: 'yt_live_synthwave',
      title: 'Synthwave Radio 24/7 (Beats to Chill/Game to)',
      artist: 'Lofi Girl / CyberHawk',
      album: 'Synthwave 24/7 Live Radio',
      duration_secs: 0,
      path_or_url: '4xDzrJKXOOY',
      source: 'youtube' as const,
      cover_art: 'https://images.unsplash.com/photo-1508700115892-45ecd05ae2ad?w=500&auto=format&fit=crop&q=60',
    },
    playlist: [
      DEFAULT_DJ_TRACK,
      {
        id: 'yt_resonance_cyber',
        title: 'Resonance',
        artist: 'HOME',
        album: 'Odyssey',
        duration_secs: 212,
        path_or_url: '8GW6sLrK40k',
        source: 'youtube' as const,
        cover_art: 'https://images.unsplash.com/photo-1518709268805-4e9042af9f23?w=500&auto=format&fit=crop&q=60',
      },
      {
        id: 'yt_nightcall',
        title: 'Nightcall',
        artist: 'Kavinsky',
        album: 'OutRun',
        duration_secs: 256,
        path_or_url: 'MV_3Dpw-BRY',
        source: 'youtube' as const,
        cover_art: 'https://images.unsplash.com/photo-1508700115892-45ecd05ae2ad?w=500&auto=format&fit=crop&q=60',
      },
      {
        id: 'yt_memory_reboot',
        title: 'Memory Reboot',
        artist: 'VØJ, Narvent',
        album: 'Memory Reboot',
        duration_secs: 184,
        path_or_url: 'mky64VkgkME',
        source: 'youtube' as const,
        cover_art: 'https://images.unsplash.com/photo-1511671782779-c97d3d27a1d4?w=500&auto=format&fit=crop&q=60',
      },
    ],
  },
  {
    id: 'usr_agent_01',
    name: 'NeonSamurai',
    genre: 'Phonk & Dark Bass Radio 24/7',
    liveStreamId: 'o4JHOGFnl18',
    liveStreamTitle: '🔴 Phonk Radio 24/7 (Warrior & Drift Phonk)',
    backupStreams: [
      { id: 'WbVpY4mR5Yw', title: '🔴 Drift Phonk Live 24/7 (Aggressive Bass)' },
      { id: 'PTZgxW_3LIQ', title: '🔴 Dxrk Phonk Radio Live' },
      { id: '8GW6sLrK40k', title: '🔴 Resonance Dark Bass Wave' },
      { id: 'w-sQRS-Um9k', title: '🔴 Metamorphosis Phonk Live' },
    ],
    trackName: '🔴 Phonk Radio 24/7 (Warrior & Drift Phonk)',
    track: {
      id: 'yt_live_phonk',
      title: 'Phonk Radio 24/7 (Warrior & Drift Phonk)',
      artist: 'Warrior Phonk / NeonSamurai',
      album: 'Phonk 24/7 Live Radio',
      duration_secs: 0,
      path_or_url: 'o4JHOGFnl18',
      source: 'youtube' as const,
      cover_art: 'https://images.unsplash.com/photo-1518709268805-4e9042af9f23?w=500&auto=format&fit=crop&q=60',
    },
    playlist: [
      {
        id: 'yt_resonance',
        title: 'Resonance (Phonk Radio 24/7)',
        artist: 'HOME',
        album: 'Odyssey',
        duration_secs: 212,
        path_or_url: '8GW6sLrK40k',
        source: 'youtube' as const,
        cover_art: 'https://images.unsplash.com/photo-1518709268805-4e9042af9f23?w=500&auto=format&fit=crop&q=60',
      },
      {
        id: 'yt_metamorphosis',
        title: 'Metamorphosis',
        artist: 'INTERWORLD',
        album: 'Metamorphosis',
        duration_secs: 142,
        path_or_url: 'w-sQRS-Um9k',
        source: 'youtube' as const,
        cover_art: 'https://images.unsplash.com/photo-1508700115892-45ecd05ae2ad?w=500&auto=format&fit=crop&q=60',
      },
      {
        id: 'yt_rave_dxrk',
        title: 'RAVE',
        artist: 'Dxrk ダーク',
        album: 'RAVE',
        duration_secs: 169,
        path_or_url: 'PTZgxW_3LIQ',
        source: 'youtube' as const,
        cover_art: 'https://images.unsplash.com/photo-1518709268805-4e9042af9f23?w=500&auto=format&fit=crop&q=60',
      },
      {
        id: 'yt_murder_in_my_mind',
        title: 'Murder In My Mind',
        artist: 'Kordhell',
        album: 'Murder In My Mind',
        duration_secs: 145,
        path_or_url: 'w-sQRS-Um9k',
        source: 'youtube' as const,
        cover_art: 'https://images.unsplash.com/photo-1508700115892-45ecd05ae2ad?w=500&auto=format&fit=crop&q=60',
      },
    ],
  },
  {
    id: 'usr_luna_lofi',
    name: 'Luna Lofi',
    genre: 'Lofi Girl Chill Radio 24/7',
    liveStreamId: 'jfKfPfyJRdk',
    liveStreamTitle: '🔴 Lofi Girl Radio 24/7 (Beats to Relax/Study to)',
    backupStreams: [
      { id: '5qap5aO4i9A', title: '🔴 Lofi Girl Radio 24/7 (Beats to Sleep/Chill to)' },
      { id: 'rFZHOHl-L8A', title: '🔴 Lofi Hip Hop Chillhop Radio' },
      { id: 'N_7nL37m33s', title: '🔴 WYS Snowman Lofi Chill Session' },
      { id: '9_gkpYORQLU', title: '🔴 Jinsang Solitude Lofi Beats' },
    ],
    trackName: '🔴 Lofi Girl Radio 24/7 (Beats to Relax/Study to)',
    track: {
      id: 'yt_live_lofigirl',
      title: 'Lofi Hip Hop Radio 24/7 (Beats to Relax/Study to)',
      artist: 'Lofi Girl / Luna Lofi',
      album: 'Lofi Girl 24/7 Live Radio',
      duration_secs: 0,
      path_or_url: 'rFZHOHl-L8A',
      source: 'youtube' as const,
      cover_art: 'https://images.unsplash.com/photo-1514525253161-7a46d19cd819?w=500&auto=format&fit=crop&q=60',
    },
    playlist: [
      {
        id: 'yt_snowman',
        title: 'Snowman (Lofi Chill Radio 24/7)',
        artist: 'WYS',
        album: '1 Am. Study Session',
        duration_secs: 184,
        path_or_url: 'N_7nL37m33s',
        source: 'youtube' as const,
        cover_art: 'https://images.unsplash.com/photo-1514525253161-7a46d19cd819?w=500&auto=format&fit=crop&q=60',
      },
      {
        id: 'yt_lofi_sleep',
        title: 'Affection',
        artist: 'Jinsang',
        album: 'Solitude',
        duration_secs: 135,
        path_or_url: '9_gkpYORQLU',
        source: 'youtube' as const,
        cover_art: 'https://images.unsplash.com/photo-1514525253161-7a46d19cd819?w=500&auto=format&fit=crop&q=60',
      },
      {
        id: 'yt_lofi_again',
        title: 'Again',
        artist: 'Wun Two',
        album: 'Penthouse',
        duration_secs: 128,
        path_or_url: '3L-L_e71618',
        source: 'youtube' as const,
        cover_art: 'https://images.unsplash.com/photo-1514525253161-7a46d19cd819?w=500&auto=format&fit=crop&q=60',
      },
      {
        id: 'yt_lofi_eternal',
        title: 'Eternal Youth',
        artist: 'RUDE',
        album: 'Eternal Youth',
        duration_secs: 204,
        path_or_url: '1fK3A090rGg',
        source: 'youtube' as const,
        cover_art: 'https://images.unsplash.com/photo-1514525253161-7a46d19cd819?w=500&auto=format&fit=crop&q=60',
      },
    ],
  },
  {
    id: 'custom',
    name: 'Custom Station',
    genre: 'Custom Stream / Video 24/7',
    liveStreamId: 'jfKfPfyJRdk',
    liveStreamTitle: 'Luồng YouTube 24/7 (Lofi Chill)',
    backupStreams: [
      { id: '5yx6BWlEVcY', title: '🔴 ChillSynth FM 24/7' },
      { id: '5qap5aO4i9A', title: '🔴 Lofi Girl Sleep Beats 24/7' },
    ],
    trackName: 'Custom Station Bot',
    track: {
      id: 'yt_custom_station',
      title: 'Custom Station Stream',
      artist: 'Custom Station Bot',
      album: 'Custom 24/7 Station',
      duration_secs: 0,
      path_or_url: 'jfKfPfyJRdk',
      source: 'youtube' as const,
      cover_art: 'https://images.unsplash.com/photo-1511671782779-c97d3d27a1d4?w=500&auto=format&fit=crop&q=60',
    },
    playlist: [],
  },
];

// Các thẻ (tag) sở thích mặc định cho máy chủ (khi chủ server chưa tạo tag riêng)
export const DEFAULT_SERVER_TAGS: CommunityServerTag[] = [
  { id: 'tag_music', name: '🎵 Yêu Âm Nhạc', color: '#00E5FF' },
  { id: 'tag_chill', name: '☕ Chill / Lofi', color: '#10b981' },
  { id: 'tag_gamer', name: '🎮 Gamer', color: '#8b5cf6' },
  { id: 'tag_phonk', name: '🔥 Phonk Master', color: '#ef4444' },
  { id: 'tag_synthwave', name: '⚡ Cyberpunk', color: '#f59e0b' },
  { id: 'tag_nightowl', name: '🌙 Cú Đêm', color: '#a855f7' },
  { id: 'tag_audiophile', name: '🎧 Audiophile', color: '#ec4899' },
  { id: 'tag_beatmaker', name: '🎹 Beatmaker', color: '#3b82f6' },
];

// Danh sách tag đặc trưng được đánh dấu riêng cho từng DJ bot phát nhạc
export const DJ_BOT_TAGS: Record<string, CommunityServerTag[]> = {
  usr_host: [
    { id: 'bot_tag_radio', name: '📻 24/7 Radio', color: '#00E5FF' },
    { id: 'bot_tag_synth', name: '⚡ Synthwave', color: '#f59e0b' },
    { id: 'bot_tag_resident', name: '🎧 Resident DJ', color: '#a855f7' },
  ],
  usr_agent_01: [
    { id: 'bot_tag_radio', name: '📻 24/7 Radio', color: '#00E5FF' },
    { id: 'bot_tag_phonk', name: '🔥 Phonk Bass', color: '#ef4444' },
    { id: 'bot_tag_drift', name: '🏎️ Drift Beats', color: '#f97316' },
  ],
  usr_luna_lofi: [
    { id: 'bot_tag_radio', name: '📻 24/7 Radio', color: '#00E5FF' },
    { id: 'bot_tag_lofi', name: '☕ Lofi Chill', color: '#10b981' },
    { id: 'bot_tag_study', name: '📚 Relax & Study', color: '#06b6d4' },
  ],
  usr_music_bot: [
    { id: 'bot_tag_ondemand', name: '🎵 On-Demand DJ', color: '#10b981' },
    { id: 'bot_tag_queue', name: '📑 Music Queue', color: '#00E5FF' },
    { id: 'bot_tag_commands', name: '⚡ /p /pa /sk /st', color: '#a855f7' },
  ],
  custom: [
    { id: 'bot_tag_custom', name: '🎙️ Custom Station', color: '#f59e0b' },
    { id: 'bot_tag_youtube', name: '▶️ YouTube Stream', color: '#ef4444' },
    { id: 'bot_tag_loop', name: '🔁 24/7 Loop/Live', color: '#00E5FF' },
  ],
};

export const getServerTags = (server: CommunityServer): CommunityServerTag[] => {
  const custom = server.tags || [];
  const map = new Map<string, CommunityServerTag>();
  // Luôn đảm bảo có các tag mặc định
  DEFAULT_SERVER_TAGS.forEach(t => map.set(t.id, t));
  // Sau đó ghi đè hoặc bổ sung tag tùy chỉnh của máy chủ
  custom.forEach(t => map.set(t.id, t));
  return Array.from(map.values());
};

export const getCleanMemberUsername = (
  member: { id: string; name?: string; username?: string; userProfile?: any },
  registeredUsersList: CommunityUserProfile[] = [],
  currentLoggedInUser: any = null
): string => {
  const raw = member.username || member.userProfile?.username;
  if (raw && !/^[0-9a-f\-]{12,}$/i.test(raw) && raw !== 'me' && raw !== 'usr_me') {
    return raw.startsWith('@') ? raw.slice(1) : raw;
  }
  const registered = registeredUsersList.find(u => u.id === member.id);
  if (registered?.username && !/^[0-9a-f\-]{12,}$/i.test(registered.username)) {
    return registered.username;
  }
  const candidateName = member.name || member.userProfile?.display_name || '';
  const sanitized = candidateName.toLowerCase().replace(/[^a-z0-9_]/g, '');
  if (sanitized && sanitized.length >= 2) {
    return sanitized;
  }
  if (currentLoggedInUser?.username && (member.id === 'usr_me' || member.id === currentLoggedInUser.id)) {
    return currentLoggedInUser.username;
  }
  return member.id.replace(/^usr_/, '');
};

// Chỉ 4 bot gốc của hệ thống mới được phép follow / có mối quan hệ bạn bè
export const CAN_FOLLOW_BOT_IDS = new Set(['usr_host', 'usr_agent_01', 'usr_luna_lofi', 'usr_music_bot']);

export const getMemberTags = (
  userId: string,
  server: CommunityServer,
  currentUserId?: string,
  myParticipantId?: string,
  userNameOrDisplay?: string,
  realtimePresences?: Record<string, any>
): CommunityServerTag[] => {
  if (DJ_BOT_TAGS[userId]) {
    return DJ_BOT_TAGS[userId];
  }
  const allTags = getServerTags(server);
  const isMe =
    userId === 'usr_me' ||
    Boolean(currentUserId && userId === currentUserId) ||
    Boolean(myParticipantId && userId === myParticipantId);

  const memberTags = server.member_tags || {};
  let tagIds: string[] = [];
  let hasServerTagData = false;

  if (isMe) {
    const candidateKeys = [currentUserId, myParticipantId, 'usr_me', userId].filter(Boolean) as string[];
    for (const k of candidateKeys) {
      if (Array.isArray(memberTags[k])) {
        tagIds = memberTags[k];
        hasServerTagData = true;
        break;
      }
    }
  } else {
    // Với người khác, chỉ lấy tag của đúng userId đó, tuyệt đối không lấy usr_me của máy mình
    if (Array.isArray(memberTags[userId])) {
      tagIds = memberTags[userId];
      hasServerTagData = true;
    } else if (userNameOrDisplay && Array.isArray(memberTags[userNameOrDisplay])) {
      tagIds = memberTags[userNameOrDisplay];
      hasServerTagData = true;
    }
  }

  if (!hasServerTagData) {
    const rtTags = realtimePresences?.[userId]?.tags || realtimePresences?.[userId]?.tag_ids;
    if (Array.isArray(rtTags)) {
      return allTags.filter(t => rtTags.includes(t.id));
    }
  }

  return allTags.filter(t => tagIds.includes(t.id));
};

export const HoverMarquee: React.FC<{ text: string; className?: string; title?: string }> = ({ text, className = '', title }) => {
  const containerRef = useRef<HTMLDivElement>(null);
  const textRef = useRef<HTMLSpanElement>(null);
  const [isHovered, setIsHovered] = useState(false);
  const [overflows, setOverflows] = useState(false);

  useEffect(() => {
    if (containerRef.current && textRef.current) {
      setOverflows(textRef.current.scrollWidth > containerRef.current.clientWidth);
    }
  }, [text]);

  const handleMouseEnter = () => {
    if (containerRef.current && textRef.current) {
      setOverflows(textRef.current.scrollWidth > containerRef.current.clientWidth);
    }
    setIsHovered(true);
  };

  const handleMouseLeave = () => {
    setIsHovered(false);
  };

  const scrollDistance = (textRef.current?.scrollWidth || 0) - (containerRef.current?.clientWidth || 0);

  return (
    <div
      ref={containerRef}
      onMouseEnter={handleMouseEnter}
      onMouseLeave={handleMouseLeave}
      title={title || text}
      className={`relative overflow-hidden whitespace-nowrap ${className}`}
    >
      <span
        ref={textRef}
        className="inline-block transition-transform ease-linear"
        style={{
          transform: isHovered && overflows && scrollDistance > 0 ? `translateX(-${scrollDistance}px)` : 'translateX(0px)',
          transitionDuration: overflows && scrollDistance > 0 ? `${Math.max(1.5, scrollDistance / 35)}s` : '0.3s',
        }}
      >
        {text}
      </span>
    </div>
  );
};

// Helper trích xuất video ID 11 ký tự từ link YouTube hoặc chuỗi ID (hỗ trợ watch, live, embed, shorts, youtu.be)
export const extractYouTubeId = (urlOrQuery: string): string | null => {
  if (!urlOrQuery) return null;
  const trimmed = urlOrQuery.trim();
  const regExp = /(?:youtu\.be\/|youtube\.com\/(?:embed\/|v\/|watch\?v=|watch\?.+&v=|live\/|shorts\/))([\w-]{11})/;
  const match = trimmed.match(regExp);
  if (match && match[1]) return match[1];
  if (/^[a-zA-Z0-9_-]{11}$/.test(trimmed)) return trimmed;
  try {
    const urlObj = new URL(trimmed.startsWith('http') ? trimmed : `https://${trimmed}`);
    const v = urlObj.searchParams.get('v');
    if (v && /^[a-zA-Z0-9_-]{11}$/.test(v)) return v;
    const pathParts = urlObj.pathname.split('/').filter(Boolean);
    const lastPart = pathParts[pathParts.length - 1];
    if (lastPart && /^[a-zA-Z0-9_-]{11}$/.test(lastPart)) return lastPart;
  } catch {}
  return null;
};

export const formatChatFileSize = (size: number) =>
  size >= 1024 * 1024
    ? `${(size / (1024 * 1024)).toFixed(2)} MB`
    : `${(size / 1024).toFixed(1)} KB`;

// Registered Operatives in Spytify Network
export const INITIAL_USERS: CommunityUserProfile[] = [
  {
    id: 'usr_host',
    username: 'cyberhawk',
    display_name: 'DJ CyberHawk',
    avatar: null,
    role: 'DJ / HOST',
    status: 'online',
    bio: 'Resident DJ tại Cyber Lounge 2077. Chuyên dòng nhạc Synthwave, Cyberpunk Beats & Lofi chill.',
    listening: 'After Dark - Mr.Kitty',
    listeningTrack: DEFAULT_DJ_TRACK,
    isHost: true,
    followsCurrentUser: false,
    joinedAt: '2024-01-15',
  },
  {
    id: 'usr_agent_01',
    username: 'neonsamurai',
    display_name: 'NeonSamurai',
    avatar: null,
    role: 'PRODUCER',
    status: 'online',
    bio: 'Cyberpunk Sound Designer & Beatsmith. Đam mê Synth & Phonk bass bùng nổ.',
    listening: '🔴 Phonk Radio 24/7 (Warrior & Drift Phonk)',
    listeningTrack: {
      id: 'yt_live_phonk',
      title: 'Phonk Radio 24/7 (Warrior & Drift Phonk)',
      artist: 'Warrior Phonk / NeonSamurai',
      album: 'Phonk 24/7 Live Radio',
      duration_secs: 0,
      path_or_url: 'o4JHOGFnl18',
      source: 'youtube',
      cover_art: 'https://images.unsplash.com/photo-1518709268805-4e9042af9f23?w=500&auto=format&fit=crop&q=60',
    },
    isHost: false,
    followsCurrentUser: false,
    joinedAt: '2024-03-20',
  },
  {
    id: 'usr_luna_lofi',
    username: 'lunalofi',
    display_name: 'Luna Lofi',
    avatar: null,
    role: 'CHILL HOST',
    status: 'online',
    bio: 'Thưởng thức trà chiều, mưa rơi và những giai điệu Lofi êm đềm.',
    listening: '🔴 Lofi Girl Radio 24/7 (Beats to Relax/Study to)',
    listeningTrack: {
      id: 'yt_live_lofigirl',
      title: 'Lofi Hip Hop Radio 24/7 (Beats to Relax/Study to)',
      artist: 'Lofi Girl / Luna Lofi',
      album: 'Lofi Girl 24/7 Live Radio',
      duration_secs: 0,
      path_or_url: 'rFZHOHl-L8A',
      source: 'youtube',
      cover_art: 'https://images.unsplash.com/photo-1514525253161-7a46d19cd819?w=500&auto=format&fit=crop&q=60',
    },
    isHost: false,
    followsCurrentUser: false,
    joinedAt: '2024-05-10',
  },
  {
    id: 'usr_music_bot',
    username: 'rythm',
    display_name: 'Rythm',
    avatar: 'https://images.unsplash.com/photo-1511671782779-c97d3d27a1d4?w=500&auto=format&fit=crop&q=60',
    role: 'ON-DEMAND DJ',
    status: 'online',
    bio: 'Bot phát nhạc theo yêu cầu. Dùng @Rythm /p [link hoặc tên bài hát], /pa (phát album), /st (dừng), /sk (skip), /q (hàng đợi).',
    listening: null,
    listeningTrack: null,
    isHost: false,
    followsCurrentUser: false,
    joinedAt: '2024-06-01',
  },
  {
    id: 'usr_ghost_op',
    username: 'ghostop',
    display_name: 'GhostOperative',
    avatar: null,
    role: 'AGENT',
    status: 'offline',
    bio: 'Thành viên yêu âm nhạc Spytify. Âm nhạc là chìa khóa mở mọi cánh cửa.',
    listening: null,
    listeningTrack: null,
    isHost: false,
    followsCurrentUser: false,
    joinedAt: '2024-07-02',
  },
];

// Gentle Discord-style connection and disconnection sounds
export function playAudioChime(type: 'join' | 'leave') {
  try {
    const ctx = new (window.AudioContext || (window as any).webkitAudioContext)();
    if (ctx.state === 'suspended') void ctx.resume();
    const master = ctx.createGain();
    master.gain.value = type === 'join' ? 0.28 : 0.22;
    master.connect(ctx.destination);

    const osc = ctx.createOscillator();
    const gain = ctx.createGain();
    osc.type = 'triangle';
    osc.connect(gain);
    gain.connect(master);

    const harmonic = ctx.createOscillator();
    const harmonicGain = ctx.createGain();
    harmonic.type = 'sine';
    harmonic.connect(harmonicGain);
    harmonicGain.connect(master);

    if (type === 'join') {
      osc.frequency.setValueAtTime(440, ctx.currentTime);
      osc.frequency.exponentialRampToValueAtTime(880, ctx.currentTime + 0.14);
      harmonic.frequency.setValueAtTime(880, ctx.currentTime);
      harmonic.frequency.exponentialRampToValueAtTime(1760, ctx.currentTime + 0.14);
      harmonicGain.gain.setValueAtTime(0.35, ctx.currentTime);
      harmonicGain.gain.exponentialRampToValueAtTime(0.001, ctx.currentTime + 0.2);
      gain.gain.setValueAtTime(0.8, ctx.currentTime);
      gain.gain.exponentialRampToValueAtTime(0.001, ctx.currentTime + 0.24);
    } else {
      osc.frequency.setValueAtTime(660, ctx.currentTime);
      osc.frequency.exponentialRampToValueAtTime(330, ctx.currentTime + 0.14);
      harmonic.frequency.setValueAtTime(1320, ctx.currentTime);
      harmonic.frequency.exponentialRampToValueAtTime(660, ctx.currentTime + 0.14);
      harmonicGain.gain.setValueAtTime(0.3, ctx.currentTime);
      harmonicGain.gain.exponentialRampToValueAtTime(0.001, ctx.currentTime + 0.2);
      gain.gain.setValueAtTime(0.75, ctx.currentTime);
      gain.gain.exponentialRampToValueAtTime(0.001, ctx.currentTime + 0.24);
    }
    osc.start();
    harmonic.start();
    osc.stop(ctx.currentTime + 0.3);
    harmonic.stop(ctx.currentTime + 0.3);
    window.setTimeout(() => ctx.close().catch(() => {}), 500);
  } catch {}
}

// Fallback placeholder when user has not created any custom server yet
export const EMPTY_SERVER_FALLBACK: CommunityServer = {
  id: 'srv_none',
  name: 'Chưa có máy chủ',
  description: 'Nhấn dấu (+) ở thanh bên trái để tự tạo máy chủ của bạn.',
  icon: '🎧',
  badge: '',
  accent_color: '#00E5FF',
  channels: [
    { id: 'ch_none_gen', name: 'general-chat', type: 'text', topic: 'Kênh trò chuyện chung' },
    { id: 'ch_none_voice', name: 'Phòng Thoại Voice', type: 'voice', topic: 'Phòng đàm thoại thời gian thực' },
  ],
  is_custom: false,
  owner_id: '',
  member_ids: [],
  moderator_ids: [],
};

// Server Template Presets for Custom Server Creator
export const SERVER_PRESETS = [
  {
    key: 'cyber',
    label: 'Cyber Lounge',
    icon: '⚡',
    color: '#00E5FF',
    desc: 'Trạm phát Synthwave, Cyberpunk Beats & Giác đấu ban đêm.',
    defaultChannels: [
      { name: 'general-chat', type: 'text' as const },
      { name: 'Phòng Thoại Voice', type: 'voice' as const },
    ]
  },
  {
    key: 'lofi',
    label: 'Lofi Chill Hub',
    icon: '☕',
    color: '#00FF66',
    desc: 'Không gian thư thái, học tập, đọc sách và tập trung cao độ.',
    defaultChannels: [
      { name: 'chill-chat', type: 'text' as const },
      { name: 'Phòng Học Tập & Chill', type: 'voice' as const },
    ]
  },
  {
    key: 'club',
    label: 'Bar & Nightclub',
    icon: '🍸',
    color: '#E040FB',
    desc: 'Quầy Bar sôi động, EDM, Deep House, Bassline tiệc tùng.',
    defaultChannels: [
      { name: 'quay-bar-talk', type: 'text' as const },
      { name: 'VIP Lounge Voice Call', type: 'voice' as const },
    ]
  },
  {
    key: 'custom',
    label: 'Tự do sáng tạo',
    icon: '🎧',
    color: '#FF2A55',
    desc: 'Tự đặt tên, biểu tượng và màu neon theo cá tính riêng của bạn.',
    defaultChannels: [
      { name: 'general-talk', type: 'text' as const },
      { name: 'Voice Call Room', type: 'voice' as const },
    ]
  }
];

export const sanitizeModeratorIds = (
  mods: unknown,
  ownerId?: string | null,
  kickedIds?: unknown,
  currentUserId?: string | null
): string[] => {
  if (!Array.isArray(mods)) return [];
  const kickedSet = new Set<string>(Array.isArray(kickedIds) ? kickedIds.filter(Boolean) : []);
  return Array.from(
    new Set(
      mods.filter(
        (id): id is string =>
          typeof id === 'string' &&
          Boolean(id) &&
          id !== ownerId &&
          !kickedSet.has(id) &&
          (!currentUserId || id !== 'usr_me')
      )
    )
  );
};

export const resolveServerRoleFlags = (srv: CommunityServer, userId?: string | null, username?: string | null) => {
  if (!srv || srv.id === 'srv_none') {
    return { isOwner: false, isMod: false, canManage: false, badge: 'MEMBER' as const };
  }
  const isOfficialAdmin =
    srv.id === OFFICIAL_COMMUNITY_SERVER_ID &&
    isOfficialCommunityAdmin(userId, username);
  const isOwner = userId
    ? srv.owner_id === userId || isOfficialAdmin
    : (!srv.owner_id || srv.owner_id === 'usr_me');
  const mods = Array.isArray(srv.moderator_ids) ? srv.moderator_ids : [];
  const isMod = Boolean(
    !isOwner &&
    (userId ? mods.includes(userId) : mods.includes('usr_me'))
  );
  const badge: 'OWNER' | 'MOD' | 'MEMBER' = isOwner ? 'OWNER' : isMod ? 'MOD' : 'MEMBER';
  return { isOwner, isMod, canManage: isOwner || isMod, badge };
};

export const saveServerOrderIds = (userId: string | undefined | null, list: CommunityServer[]) => {
  if (!userId) return;
  try {
    localStorage.setItem(
      `spytify_server_order_${userId}`,
      JSON.stringify(list.filter(s => s.id !== 'srv_none').map(s => s.id))
    );
  } catch {}
};

export const applySavedServerOrder = (userId: string | undefined | null, list: CommunityServer[]): CommunityServer[] => {
  if (!userId || list.length <= 1) return list;
  try {
    const raw = localStorage.getItem(`spytify_server_order_${userId}`);
    if (!raw) return list;
    const savedIds: string[] = JSON.parse(raw);
    if (!Array.isArray(savedIds) || savedIds.length === 0) return list;
    const rank = new Map<string, number>();
    savedIds.forEach((id, idx) => rank.set(id, idx));
    return [...list].sort((a, b) => {
      const ra = rank.has(a.id) ? rank.get(a.id)! : Number.MAX_SAFE_INTEGER;
      const rb = rank.has(b.id) ? rank.get(b.id)! : Number.MAX_SAFE_INTEGER;
      return ra - rb;
    });
  } catch {
    return list;
  }
};

export const dedupeServersById = (list: CommunityServer[]): CommunityServer[] => {
  const map = new Map<string, CommunityServer>();
  for (const s of list) {
    if (!s?.id || s.id === 'srv_none') continue;
    map.set(s.id, s);
  }
  return Array.from(map.values());
};

export const loadUserServersFromStorage = (userId?: string | null): CommunityServer[] => {
  if (!userId) {
    try {
      // Xóa key chung cũ để khi đăng xuất không còn lưu trạng thái server
      localStorage.removeItem('spytify_user_servers');
    } catch {}
    return [];
  }
  try {
    const userKey = `spytify_user_servers_${userId}`;
    let saved = localStorage.getItem(userKey);
    const legacySaved = localStorage.getItem('spytify_user_servers');
    if (!saved && legacySaved) {
      saved = legacySaved;
      localStorage.removeItem('spytify_user_servers');
    } else if (legacySaved) {
      localStorage.removeItem('spytify_user_servers');
    }
    const deletedIds = getDeletedServerIds(userId);
    const optedOutOfficial = hasOptedOutOfficialServer(userId);
    let cleaned: CommunityServer[] = [];

    if (saved) {
      const migratedFlag = localStorage.getItem('spytify_custom_srv_zero_members_v1');
      const parsed: CommunityServer[] = JSON.parse(saved);
      cleaned = parsed
        .filter(s => !deletedIds.has(s.id))
        .filter(s => !(optedOutOfficial && s.id === OFFICIAL_COMMUNITY_SERVER_ID))
        .filter(s => s.id === OFFICIAL_COMMUNITY_SERVER_ID || s.id.startsWith('srv_custom_') || s.is_custom)
        .filter(s => {
          const resolvedOwner = !s.owner_id || s.owner_id === 'usr_me' ? userId : s.owner_id;
          if (resolvedOwner !== userId && Array.isArray(s.kicked_ids) && s.kicked_ids.includes(userId)) {
            return false;
          }
          if (s.id === OFFICIAL_COMMUNITY_SERVER_ID && Array.isArray(s.opted_out_ids) && s.opted_out_ids.includes(userId)) {
            return false;
          }
          const isOwnedByMe = resolvedOwner === userId;
          const isMemberOrMod =
            (Array.isArray(s.member_ids) && s.member_ids.includes(userId)) ||
            (Array.isArray(s.moderator_ids) && s.moderator_ids.includes(userId));
          return isOwnedByMe || isMemberOrMod;
        })
        .map(s => {
          const isOldDefaultMembers =
            !migratedFlag &&
            Array.isArray(s.member_ids) &&
            s.member_ids.length === 3 &&
            s.member_ids.includes('usr_me') &&
            s.member_ids.includes('usr_host') &&
            s.member_ids.includes('usr_agent_01');
          const resolvedOwnerId = !s.owner_id || s.owner_id === 'usr_me' ? userId : s.owner_id;
          const sanitizedMods = sanitizeModeratorIds(s.moderator_ids, resolvedOwnerId, s.kicked_ids, userId);
          const rawMembers = isOldDefaultMembers
            ? [userId]
            : (s.member_ids || [userId]).filter(id => id && id !== 'usr_me');
          const memberSet = new Set(rawMembers);
          memberSet.add(userId);
          const draft: CommunityServer = {
            ...s,
            is_custom: true,
            owner_id: resolvedOwnerId,
            channels: s.channels.filter(c => c.type !== 'stage'),
            member_ids: Array.from(memberSet),
            moderator_ids: sanitizedMods,
          };
          const { badge } = resolveServerRoleFlags(draft, userId);
          return {
            ...draft,
            badge,
          };
        });
      if (!migratedFlag) {
        localStorage.setItem('spytify_custom_srv_zero_members_v1', '1');
      }
    }

    if (
      !optedOutOfficial &&
      !deletedIds.has(OFFICIAL_COMMUNITY_SERVER_ID) &&
      !cleaned.some(s => s.id === OFFICIAL_COMMUNITY_SERVER_ID)
    ) {
      cleaned.push(createOfficialCommunityServerTemplate(userId));
    }

    const ordered = applySavedServerOrder(userId, dedupeServersById(cleaned));
    localStorage.setItem(userKey, JSON.stringify(ordered));
    return ordered;
  } catch {}
  return [];
};

export const AVATAR_CACHE_MAX_ENTRIES = 120;
const AVATAR_CACHE_MAX_VALUE_LEN = 400_000;

// Hydrated from localStorage; bounded so a long session cannot grow it forever.
export const AVATAR_PERSISTENT_CACHE = new Map<string, string>();
try {
  const stored = localStorage.getItem('spytify_avatar_cache');
  if (stored) {
    const parsed = JSON.parse(stored) as Record<string, unknown>;
    Object.entries(parsed).forEach(([k, v]) => {
      if (typeof v === 'string' && v.trim() && v.length <= AVATAR_CACHE_MAX_VALUE_LEN) {
        AVATAR_PERSISTENT_CACHE.set(k.toLowerCase(), v);
      }
    });
    while (AVATAR_PERSISTENT_CACHE.size > AVATAR_CACHE_MAX_ENTRIES) {
      const oldest = AVATAR_PERSISTENT_CACHE.keys().next().value;
      if (oldest === undefined) break;
      AVATAR_PERSISTENT_CACHE.delete(oldest);
    }
  }
} catch {}

export const saveAvatarToPersistentCache = (key?: string | null, avatar?: string | null) => {
  if (!key || !avatar || typeof avatar !== 'string' || !avatar.trim()) return;
  if (avatar.length > AVATAR_CACHE_MAX_VALUE_LEN) return;
  const normKey = key.toLowerCase();
  if (AVATAR_PERSISTENT_CACHE.get(normKey) === avatar) return;
  // Touch the entry so it becomes the most recently used one.
  AVATAR_PERSISTENT_CACHE.delete(normKey);
  AVATAR_PERSISTENT_CACHE.set(normKey, avatar);
  while (AVATAR_PERSISTENT_CACHE.size > AVATAR_CACHE_MAX_ENTRIES) {
    const oldest = AVATAR_PERSISTENT_CACHE.keys().next().value;
    if (oldest === undefined) break;
    AVATAR_PERSISTENT_CACHE.delete(oldest);
  }
  try {
    const obj: Record<string, string> = {};
    AVATAR_PERSISTENT_CACHE.forEach((v, k) => {
      obj[k] = v;
    });
    localStorage.setItem('spytify_avatar_cache', JSON.stringify(obj));
  } catch {}
};

export const PROFILE_MEDIA_VERSIONS_KEY = 'spytify_profile_media_versions_v1';
export const PROFILE_MEDIA_SESSION_CHECKED = new Set<string>();

export const loadProfileMediaVersions = (): Record<string, string> => {
  try {
    const raw = localStorage.getItem(PROFILE_MEDIA_VERSIONS_KEY);
    if (!raw) return {};
    const parsed = JSON.parse(raw);
    return parsed && typeof parsed === 'object' ? parsed : {};
  } catch {
    return {};
  }
};

export const saveProfileMediaVersions = (versions: Record<string, string>) => {
  try {
    const entries = Object.entries(versions).slice(-500);
    localStorage.setItem(PROFILE_MEDIA_VERSIONS_KEY, JSON.stringify(Object.fromEntries(entries)));
  } catch {}
};

export const PROFILE_BANNER_COLORS = [
  '#27252a',
  '#1f2937',
  '#312e81',
  '#4c1d95',
  '#831843',
  '#7f1d1d',
  '#14532d',
  '#0f172a',
];

export const ServerIconImage: React.FC<{
  src: string;
  name?: string | null;
}> = ({ src, name }) => {
  const [attempt, setAttempt] = React.useState(0);
  const [failed, setFailed] = React.useState(false);

  React.useEffect(() => {
    setAttempt(0);
    setFailed(false);
  }, [src]);

  if (failed) {
    return (
      <span className="w-full h-full flex items-center justify-center font-bold">
        {(name || 'S').charAt(0).toUpperCase()}
      </span>
    );
  }

  const canRetry = /^https?:\/\//i.test(src);
  const resolvedSrc =
    canRetry && attempt > 0
      ? `${src}${src.includes('?') ? '&' : '?'}spytify_retry=${attempt}`
      : src;

  return (
    <img
      src={resolvedSrc}
      alt={name || 'Server Logo'}
      className="w-full h-full object-cover rounded-[inherit]"
      draggable={false}
      onError={() => {
        if (canRetry && attempt < 1) {
          setAttempt(1);
        } else {
          setFailed(true);
        }
      }}
    />
  );
};


/**
 * Native (Rust) member grouping for the Spy Jam member list
 * (bots / online humans / offline humans). Falls back to the JS grouping when
 * not running inside Tauri.
 */
export async function splitMemberSectionsNative<T extends { id: string; status?: string; isHost?: boolean }>(
  members: T[],
  activeBotIds: Iterable<string>,
  demandBotIds: Iterable<string>
): Promise<{ bots: T[]; online: T[]; offline: T[] }> {
  const activeBots = Array.from(activeBotIds);
  const demand = Array.from(demandBotIds);
  const jsSplit = () => {
    const isBot = (m: T) =>
      activeBots.includes(m.id) ||
      m.isHost === true ||
      m.id === 'usr_host' ||
      m.id === 'usr_agent_01' ||
      m.id === 'usr_luna_lofi' ||
      m.id === 'usr_music_bot' ||
      m.id.startsWith('usr_music_bot') ||
      demand.includes(m.id);
    const bots: T[] = [];
    const online: T[] = [];
    const offline: T[] = [];
    for (const m of members) {
      if (isBot(m)) bots.push(m);
      else if (m.status === 'online' || m.status === 'dnd') online.push(m);
      else if (m.status === 'offline') offline.push(m);
    }
    return { bots, online, offline };
  };
  const canInvoke = typeof window !== 'undefined' && '__TAURI_INTERNALS__' in window;
  if (!canInvoke) return jsSplit();
  try {
    return await invoke('split_member_sections', {
      members,
      activeBotIds: activeBots,
      demandBotIds: demand,
    });
  } catch {
    return jsSplit();
  }
}
