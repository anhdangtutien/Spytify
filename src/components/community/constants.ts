import {
  Track,
  RequestBotTrack,
  CommunityServer,
  CommunityUserProfile,
  CommunityServerTag,
} from '../../types';

export type ServerDemandBotState = {
  currentTrack: RequestBotTrack | null;
  queue: RequestBotTrack[];
  isPlaying: boolean;
  isLooping: boolean;
  voiceChannelId: string | null;
  startedAt?: number;
};

export const EMPTY_DEMAND_BOT_STATE: ServerDemandBotState = {
  currentTrack: null,
  queue: [],
  isPlaying: false,
  isLooping: false,
  voiceChannelId: null,
  startedAt: undefined,
};

export const BASE_BOT_IDS = new Set([
  'usr_host',
  'usr_agent_01',
  'usr_luna_lofi',
  'usr_music_bot',
  'custom',
]);

// Chỉ 4 bot gốc của hệ thống mới được phép follow / có mối quan hệ bạn bè
export const CAN_FOLLOW_BOT_IDS = new Set([
  'usr_host',
  'usr_agent_01',
  'usr_luna_lofi',
  'usr_music_bot',
]);

// Default DJ stage track (Cyberpunk Synthwave Radio 24/7)
export const DEFAULT_DJ_TRACK: Track = {
  id: 'yt_after_dark',
  title: 'After Dark (Cyberpunk Radio 24/7)',
  artist: 'Mr.Kitty',
  album: 'Cyberpunk Synthwave 24/7',
  duration_secs: 259,
  path_or_url: 'sVx1mJDeUj8',
  source: 'youtube',
  cover_art:
    'https://images.unsplash.com/photo-1508700115892-45ecd05ae2ad?w=500&auto=format&fit=crop&q=60',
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
      cover_art:
        'https://images.unsplash.com/photo-1508700115892-45ecd05ae2ad?w=500&auto=format&fit=crop&q=60',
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
        cover_art:
          'https://images.unsplash.com/photo-1518709268805-4e9042af9f23?w=500&auto=format&fit=crop&q=60',
      },
      {
        id: 'yt_nightcall',
        title: 'Nightcall',
        artist: 'Kavinsky',
        album: 'OutRun',
        duration_secs: 256,
        path_or_url: 'MV_3Dpw-BRY',
        source: 'youtube' as const,
        cover_art:
          'https://images.unsplash.com/photo-1508700115892-45ecd05ae2ad?w=500&auto=format&fit=crop&q=60',
      },
      {
        id: 'yt_memory_reboot',
        title: 'Memory Reboot',
        artist: 'VØJ, Narvent',
        album: 'Memory Reboot',
        duration_secs: 184,
        path_or_url: 'mky64VkgkME',
        source: 'youtube' as const,
        cover_art:
          'https://images.unsplash.com/photo-1511671782779-c97d3d27a1d4?w=500&auto=format&fit=crop&q=60',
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
      cover_art:
        'https://images.unsplash.com/photo-1518709268805-4e9042af9f23?w=500&auto=format&fit=crop&q=60',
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
        cover_art:
          'https://images.unsplash.com/photo-1518709268805-4e9042af9f23?w=500&auto=format&fit=crop&q=60',
      },
      {
        id: 'yt_metamorphosis',
        title: 'Metamorphosis',
        artist: 'INTERWORLD',
        album: 'Metamorphosis',
        duration_secs: 142,
        path_or_url: 'w-sQRS-Um9k',
        source: 'youtube' as const,
        cover_art:
          'https://images.unsplash.com/photo-1508700115892-45ecd05ae2ad?w=500&auto=format&fit=crop&q=60',
      },
      {
        id: 'yt_rave_dxrk',
        title: 'RAVE',
        artist: 'Dxrk ダーク',
        album: 'RAVE',
        duration_secs: 169,
        path_or_url: 'PTZgxW_3LIQ',
        source: 'youtube' as const,
        cover_art:
          'https://images.unsplash.com/photo-1518709268805-4e9042af9f23?w=500&auto=format&fit=crop&q=60',
      },
      {
        id: 'yt_murder_in_my_mind',
        title: 'Murder In My Mind',
        artist: 'Kordhell',
        album: 'Murder In My Mind',
        duration_secs: 145,
        path_or_url: 'w-sQRS-Um9k',
        source: 'youtube' as const,
        cover_art:
          'https://images.unsplash.com/photo-1508700115892-45ecd05ae2ad?w=500&auto=format&fit=crop&q=60',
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
      cover_art:
        'https://images.unsplash.com/photo-1514525253161-7a46d19cd819?w=500&auto=format&fit=crop&q=60',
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
        cover_art:
          'https://images.unsplash.com/photo-1514525253161-7a46d19cd819?w=500&auto=format&fit=crop&q=60',
      },
      {
        id: 'yt_lofi_sleep',
        title: 'Affection',
        artist: 'Jinsang',
        album: 'Solitude',
        duration_secs: 135,
        path_or_url: '9_gkpYORQLU',
        source: 'youtube' as const,
        cover_art:
          'https://images.unsplash.com/photo-1514525253161-7a46d19cd819?w=500&auto=format&fit=crop&q=60',
      },
      {
        id: 'yt_lofi_again',
        title: 'Again',
        artist: 'Wun Two',
        album: 'Penthouse',
        duration_secs: 128,
        path_or_url: '3L-L_e71618',
        source: 'youtube' as const,
        cover_art:
          'https://images.unsplash.com/photo-1514525253161-7a46d19cd819?w=500&auto=format&fit=crop&q=60',
      },
      {
        id: 'yt_lofi_eternal',
        title: 'Eternal Youth',
        artist: 'RUDE',
        album: 'Eternal Youth',
        duration_secs: 204,
        path_or_url: '1fK3A090rGg',
        source: 'youtube' as const,
        cover_art:
          'https://images.unsplash.com/photo-1514525253161-7a46d19cd819?w=500&auto=format&fit=crop&q=60',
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
      cover_art:
        'https://images.unsplash.com/photo-1511671782779-c97d3d27a1d4?w=500&auto=format&fit=crop&q=60',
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

// Registered Operatives in Spytify Network
export const INITIAL_USERS: CommunityUserProfile[] = [
  {
    id: 'usr_host',
    username: 'cyberhawk',
    display_name: 'DJ CyberHawk',
    avatar: null,
    role: 'DJ / HOST',
    status: 'online',
    bio: 'Resident DJ tại Cyber Lounge 2077. Chuyên dòng nhạc Synthwave, Cyberpunk Beats & Lofi chill 320Kbps.',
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
      cover_art:
        'https://images.unsplash.com/photo-1518709268805-4e9042af9f23?w=500&auto=format&fit=crop&q=60',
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
      cover_art:
        'https://images.unsplash.com/photo-1514525253161-7a46d19cd819?w=500&auto=format&fit=crop&q=60',
    },
    isHost: false,
    followsCurrentUser: false,
    joinedAt: '2024-05-10',
  },
  {
    id: 'usr_music_bot',
    username: 'rythm',
    display_name: 'Rythm',
    avatar:
      'https://images.unsplash.com/photo-1511671782779-c97d3d27a1d4?w=500&auto=format&fit=crop&q=60',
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
    {
      id: 'ch_none_voice',
      name: 'Phòng Thoại Voice',
      type: 'voice',
      topic: 'Phòng đàm thoại thời gian thực',
    },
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
    ],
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
    ],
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
    ],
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
    ],
  },
];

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
