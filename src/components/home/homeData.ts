import { SearchResult } from '../../types';
import { LanguageCode } from '../../locales/i18n';
import { optimizeThumbnailUrl } from '../../utils/trackUtils';

// Shared static data & types for the Home view (kept out of the component
// file so HomeTrendingView stays maintainable).

export const RADIO_CARD_PALETTES = [
  '#ff9e7d',
  '#d79eff',
  '#ffe066',
  '#a8b4ff',
  '#7ee8a2',
  '#ff9ebc',
  '#7fd4ff',
  '#ffc078',
];

export interface CategoryFilter {
  id: string;
  label: string;
  icon: string;
  group?: string;
}

export type CreatorCategory = 'gaming' | 'entertainment' | 'vlog' | 'gym' | 'tech' | 'science' | 'lofi';

export interface CreatorSuggestion {
  name: string;
  handle: string;
  tag: string;
  color: string;
  category: CreatorCategory;
  custom?: boolean;
}

export function parseYoutubeChannelInput(raw: string): { handle: string; name: string } | null {
  const trimmed = raw.trim();
  if (!trimmed) return null;
  const ucMatch = /(?:youtube\.com\/channel\/|^)(UC[a-zA-Z0-9_-]{22})(?:[/?#]|$)/i.exec(trimmed);
  if (ucMatch) {
    return { handle: ucMatch[1], name: ucMatch[1] };
  }
  const atUrlMatch = /youtube\.com\/(@[a-zA-Z0-9._-]{2,64})/i.exec(trimmed);
  if (atUrlMatch) {
    return { handle: atUrlMatch[1], name: atUrlMatch[1].slice(1) };
  }
  const bare = trimmed.replace(/^@+/, '').split(/[/?#\s]/)[0];
  if (/^[a-zA-Z0-9._-]{2,64}$/.test(bare)) {
    return { handle: `@${bare}`, name: bare };
  }
  return null;
}

export interface CreatorVideo {
  video_id: string;
  title: string;
  author: string;
  thumbnail: string;
  published: string;
  url: string;
  is_live?: boolean;
}

export interface CreatorLiveVideo {
  video_id: string;
  title: string;
  thumbnail: string;
}

export const CREATOR_POOL: CreatorSuggestion[] = [
  // One representative per topic first (these seed the default shelf).
  { name: 'MixiGaming', handle: 'UCA_23dkEYToAc37hjSsCnXA', tag: 'Gaming • Việt Nam', color: '#ff4d5e', category: 'gaming' },
  { name: 'MrBeast', handle: '@MrBeast', tag: 'Entertainment', color: '#2f9e44', category: 'entertainment' },
  { name: 'Casey Neistat', handle: 'UCtinbF-Q-fVthA0qrFQTgXQ', tag: 'Vlog', color: '#f59f00', category: 'vlog' },
  { name: 'Jeff Nippard', handle: '@JeffNippard', tag: 'Gym & Fitness', color: '#37b24d', category: 'gym' },
  { name: 'MKBHD', handle: '@mkbhd', tag: 'Công nghệ', color: '#1971c2', category: 'tech' },
  { name: 'Mark Rober', handle: '@MarkRober', tag: 'Khoa học', color: '#f08c00', category: 'science' },
  { name: 'Lofi Girl', handle: '@LofiGirl', tag: 'Lo-fi • Chill', color: '#4c6ef5', category: 'lofi' },
  // Lofi / chill music channels surface right after the topic picks.
  { name: 'Chillhop Music', handle: '@ChillhopMusic', tag: 'Lo-fi • Jazz hop', color: '#f59f00', category: 'lofi' },
  { name: 'College Music', handle: '@CollegeMusic', tag: 'Lo-fi • Study', color: '#12b886', category: 'lofi' },
  { name: 'The Jazz Hop Café', handle: '@TheJazzHopCafe', tag: 'Lo-fi • Jazz', color: '#e8590c', category: 'lofi' },
  { name: 'Dreamhop Music', handle: '@DreamhopMusic', tag: 'Lo-fi • Ngủ ngon', color: '#7950f2', category: 'lofi' },
  { name: 'Nightride FM', handle: '@NightrideFM', tag: 'Synthwave • Chill', color: '#0b7285', category: 'lofi' },
  // Extra well-known creators fill the rest of the shelf.
  { name: 'PewDiePie', handle: '@PewDiePie', tag: 'Gaming', color: '#e03131', category: 'gaming' },
  { name: 'xQc', handle: '@xQc', tag: 'Streamer', color: '#868e96', category: 'gaming' },
  { name: 'IShowSpeed', handle: '@IShowSpeed', tag: 'Streamer', color: '#7048e8', category: 'entertainment' },
  { name: 'Kai Cenat', handle: '@KaiCenat', tag: 'Streamer', color: '#0c8599', category: 'entertainment' },
  // More streamers / creators so the shelf stays full and carousel-ready.
  { name: 'Jynxzi', handle: '@Jynxzi', tag: 'Streamer', color: '#e8590c', category: 'gaming' },
  { name: 'Ludwig', handle: '@Ludwig', tag: 'Streamer', color: '#7048e8', category: 'gaming' },
  { name: 'Tyler1', handle: '@loltyler1', tag: 'Streamer', color: '#c92a2a', category: 'gaming' },
  { name: 'Adin Ross', handle: '@AdinRoss', tag: 'Streamer', color: '#1971c2', category: 'entertainment' },
  { name: 'Pokimane', handle: '@pokimane', tag: 'Streamer', color: '#d6336c', category: 'entertainment' },
  { name: 'Valkyrae', handle: '@Valkyrae', tag: 'Streamer', color: '#f06595', category: 'entertainment' },
  { name: 'Linus Tech Tips', handle: '@LinusTechTips', tag: 'Công nghệ', color: '#1c7ed6', category: 'tech' },
  { name: 'Veritasium', handle: '@Veritasium', tag: 'Khoa học', color: '#0b7285', category: 'science' },
  { name: 'Kurzgesagt', handle: '@Kurzgesagt', tag: 'Khoa học', color: '#2b8a3e', category: 'science' },
  { name: 'Gordon Ramsay', handle: '@GordonRamsay', tag: 'Ẩm thực', color: '#e67700', category: 'entertainment' },
];

// First-time users get exactly one representative channel per topic.
export const DEFAULT_CREATOR_SUGGESTIONS: CreatorSuggestion[] = (
  ['gaming', 'entertainment', 'vlog', 'gym', 'tech', 'science', 'lofi'] as CreatorCategory[]
)
  .map(category => CREATOR_POOL.find(creator => creator.category === category))
  .filter((creator): creator is CreatorSuggestion => Boolean(creator));

export function optimizeCreatorAvatar(url: string): string {
  if (!url) return url;
  return url.replace(/=s\d+[^/]*$/, '=s176-c-k-c0x00ffffff-no-rj');
}

export function formatCreatorPublished(value: string): string {
  const time = Date.parse(value);
  if (!Number.isFinite(time)) return '';
  const diff = Math.max(0, Date.now() - time);
  const mins = Math.floor(diff / 60000);
  if (mins < 60) return `${Math.max(1, mins)} phút trước`;
  const hours = Math.floor(mins / 60);
  if (hours < 24) return `${hours} giờ trước`;
  const days = Math.floor(hours / 24);
  if (days < 30) return `${days} ngày trước`;
  const months = Math.floor(days / 30);
  if (months < 12) return `${months} tháng trước`;
  return `${Math.floor(months / 12)} năm trước`;
}

export const CATEGORIES: CategoryFilter[] = [
  { id: 'all', label: 'Tất cả Top Hits', icon: '' },
  { id: 'cortisol', label: 'Low Cortisol & Chill', icon: '' },
  { id: 'working', label: 'Deep Focus & Work', icon: '' },
  { id: 'lockin', label: 'Lock In & Grind', icon: '' },
  { id: 'gym', label: 'Gym & Workout', icon: '' },
  { id: 'nightdrive', label: 'Late Night Drive', icon: '' },
  { id: 'usuk', label: 'Billboard Hot 100', icon: '' },
  { id: 'kpop_jpop', label: 'J-Pop & K-Pop', icon: '' },
  { id: 'vpop', label: 'V-Pop Thịnh Hành', icon: '' },
  { id: 'lofi', label: 'Lo-Fi Chillout', icon: '' },
  { id: 'audius', label: 'Audius', icon: '' },
];

// Curated Top Hits categorized: Real songs only, strictly no chart review / ranking countdown videos
export const CURATED_BY_CATEGORY: Record<string, SearchResult[]> = {
  usuk: [
    {
      title: 'Die With A Smile',
      artist: 'Lady Gaga & Bruno Mars',
      album: 'Billboard Hot 100 #1',
      duration_secs: 251,
      source: 'youtube',
      url_or_id: 'kPa7bsKwL-c',
      thumbnail: 'https://images.unsplash.com/photo-1514525253161-7a46d19cd819?w=500&auto=format&fit=crop&q=60',
    },
    {
      title: 'APT. (feat. Bruno Mars)',
      artist: 'ROSÉ & Bruno Mars',
      album: 'Global Viral Sensation',
      duration_secs: 173,
      source: 'youtube',
      url_or_id: 'ekr2nIex040',
      thumbnail: 'https://images.unsplash.com/photo-1470225620780-dba8ba36b745?w=500&auto=format&fit=crop&q=60',
    },
    {
      title: 'Espresso',
      artist: 'Sabrina Carpenter',
      album: "Short n' Sweet (Global Top 10)",
      duration_secs: 175,
      source: 'youtube',
      url_or_id: 'eVli-tstM5E',
      thumbnail: 'https://images.unsplash.com/photo-1501386761578-eac5c94b800a?w=500&auto=format&fit=crop&q=60',
    },
    {
      title: 'Birds of a Feather',
      artist: 'Billie Eilish',
      album: 'Hit Me Hard and Soft',
      duration_secs: 196,
      source: 'youtube',
      url_or_id: 'V9PVRfjEBTI',
      thumbnail: 'https://images.unsplash.com/photo-1511671782779-c97d3d27a1d4?w=500&auto=format&fit=crop&q=60',
    },
    {
      title: 'Taste',
      artist: 'Sabrina Carpenter',
      album: "Short n' Sweet",
      duration_secs: 157,
      source: 'youtube',
      url_or_id: '-5GI38vWew8',
      thumbnail: 'https://images.unsplash.com/photo-1493225457124-a3eb161ffa5f?w=500&auto=format&fit=crop&q=60',
    },
    {
      title: 'Cruel Summer',
      artist: 'Taylor Swift',
      album: 'Lover (The Eras Tour Live)',
      duration_secs: 178,
      source: 'youtube',
      url_or_id: 'ic8j13piAhQ',
      thumbnail: 'https://images.unsplash.com/photo-1508700115892-45ecd05ae2ad?w=500&auto=format&fit=crop&q=60',
    },
    {
      title: 'Good Luck, Babe!',
      artist: 'Chappell Roan',
      album: 'Pop Sensation 2024',
      duration_secs: 218,
      source: 'youtube',
      url_or_id: '1RKqOmSkGgM',
      thumbnail: 'https://images.unsplash.com/photo-1516450360452-9312f5e86fc7?w=500&auto=format&fit=crop&q=60',
    },
    {
      title: 'Beautiful Things',
      artist: 'Benson Boone',
      album: 'Fireworks & Rollerblades',
      duration_secs: 180,
      source: 'youtube',
      url_or_id: 'Oa_RSwwpPaA',
      thumbnail: 'https://images.unsplash.com/photo-1526478806334-5fd488fcaabc?w=500&auto=format&fit=crop&q=60',
    },
    {
      title: 'Lose Control',
      artist: 'Teddy Swims',
      album: "I've Tried Everything But Therapy",
      duration_secs: 210,
      source: 'youtube',
      url_or_id: 'GZ3zL7kT6_c',
      thumbnail: 'https://images.unsplash.com/photo-1459749411175-04bf5292ceea?w=500&auto=format&fit=crop&q=60',
    },
    {
      title: 'Too Sweet',
      artist: 'Hozier',
      album: 'Unheard',
      duration_secs: 251,
      source: 'youtube',
      url_or_id: 'IN-PeAZDi7g',
      thumbnail: 'https://images.unsplash.com/photo-1470225620780-dba8ba36b745?w=500&auto=format&fit=crop&q=60',
    },
  ],
  jpop: [
    {
      title: 'Bling-Bang-Bang-Born',
      artist: 'Creepy Nuts',
      album: 'J-Pop Global Phenomenon',
      duration_secs: 172,
      source: 'youtube',
      url_or_id: 'lRDaREIDxEg',
      thumbnail: 'https://i.ytimg.com/vi/lRDaREIDxEg/hqdefault.jpg',
    },
    {
      title: 'Idol (アイドル)',
      artist: 'YOASOBI',
      album: 'Oshi no Ko / J-Pop All-Kill',
      duration_secs: 213,
      source: 'youtube',
      url_or_id: 'ZRtdQ81jPUQ',
      thumbnail: 'https://i.ytimg.com/vi/ZRtdQ81jPUQ/hqdefault.jpg',
    },
    {
      title: 'Night Dancer',
      artist: 'imase',
      album: 'Viral J-Pop Anthem',
      duration_secs: 210,
      source: 'youtube',
      url_or_id: 'QbHBfxAOucI',
      thumbnail: 'https://i.ytimg.com/vi/QbHBfxAOucI/hqdefault.jpg',
    },
    {
      title: 'Specialz',
      artist: 'King Gnu',
      album: 'Jujutsu Kaisen OP',
      duration_secs: 238,
      source: 'youtube',
      url_or_id: 'fhzKLBZJC3w',
      thumbnail: 'https://i.ytimg.com/vi/fhzKLBZJC3w/hqdefault.jpg',
    },
    {
      title: 'Shinunoga E-Wa',
      artist: 'Fujii Kaze',
      album: 'HELP EVER HURT NEVER',
      duration_secs: 185,
      source: 'youtube',
      url_or_id: 'dFfvMsZ_aJ0',
      thumbnail: 'https://i.ytimg.com/vi/dFfvMsZ_aJ0/hqdefault.jpg',
    },
    {
      title: 'KICK BACK',
      artist: 'Kenshi Yonezu',
      album: 'Chainsaw Man OP',
      duration_secs: 195,
      source: 'youtube',
      url_or_id: 'M2cckDmNLMI',
      thumbnail: 'https://i.ytimg.com/vi/M2cckDmNLMI/hqdefault.jpg',
    },
    {
      title: 'Show (唱)',
      artist: 'Ado',
      album: 'Universal Studios Japan Anthem',
      duration_secs: 192,
      source: 'youtube',
      url_or_id: 'pgXpM4l_MwI',
      thumbnail: 'https://i.ytimg.com/vi/pgXpM4l_MwI/hqdefault.jpg',
    },
  ],
  kpop: [
    {
      title: 'APT. (feat. Bruno Mars)',
      artist: 'ROSÉ & Bruno Mars',
      album: 'rosie - Global Smash',
      duration_secs: 173,
      source: 'youtube',
      url_or_id: 'ekr2nIex040',
      thumbnail: 'https://images.unsplash.com/photo-1470225620780-dba8ba36b745?w=500&auto=format&fit=crop&q=60',
    },
    {
      title: 'Supernova',
      artist: 'aespa',
      album: 'Armageddon - K-Pop Smash',
      duration_secs: 178,
      source: 'youtube',
      url_or_id: 'G8YNFjruzPk',
      thumbnail: 'https://images.unsplash.com/photo-1526478806334-5fd488fcaabc?w=500&auto=format&fit=crop&q=60',
    },
    {
      title: 'Magnetic',
      artist: 'ILLIT',
      album: 'SUPER REAL ME',
      duration_secs: 160,
      source: 'youtube',
      url_or_id: 'Vk5-c_v4gMU',
      thumbnail: 'https://images.unsplash.com/photo-1511671782779-c97d3d27a1d4?w=500&auto=format&fit=crop&q=60',
    },
    {
      title: 'Standing Next to You',
      artist: 'Jung Kook',
      album: 'GOLDEN (Global Sensation)',
      duration_secs: 206,
      source: 'youtube',
      url_or_id: 'sn0viUbmUVU',
      thumbnail: 'https://images.unsplash.com/photo-1470225620780-dba8ba36b745?w=500&auto=format&fit=crop&q=60',
    },
    {
      title: 'Whiplash',
      artist: 'aespa',
      album: 'The 5th Mini Album',
      duration_secs: 184,
      source: 'youtube',
      url_or_id: 'jWQx2f-CErU',
      thumbnail: 'https://images.unsplash.com/photo-1493225457124-a3eb161ffa5f?w=500&auto=format&fit=crop&q=60',
    },
    {
      title: 'Mantra',
      artist: 'JENNIE',
      album: 'Solo Comeback 2024',
      duration_secs: 136,
      source: 'youtube',
      url_or_id: 'bB3-CUMERIU',
      thumbnail: 'https://images.unsplash.com/photo-1459749411175-04bf5292ceea?w=500&auto=format&fit=crop&q=60',
    },
    {
      title: 'Ditto',
      artist: 'NewJeans',
      album: 'OMG Single Album',
      duration_secs: 186,
      source: 'youtube',
      url_or_id: 'pSUydWEqKwE',
      thumbnail: 'https://images.unsplash.com/photo-1470225620780-dba8ba36b745?w=500&auto=format&fit=crop&q=60',
    },
  ],
  edm: [
    {
      title: 'Faded',
      artist: 'Alan Walker',
      album: 'Different World',
      duration_secs: 212,
      source: 'youtube',
      url_or_id: '60ItHLz5WEA',
      thumbnail: 'https://images.unsplash.com/photo-1514525253161-7a46d19cd819?w=500&auto=format&fit=crop&q=60',
    },
    {
      title: 'Animals',
      artist: 'Martin Garrix',
      album: 'Gold Skies EP',
      duration_secs: 184,
      source: 'youtube',
      url_or_id: 'gCYcTmT9wx4',
      thumbnail: 'https://images.unsplash.com/photo-1470225620780-dba8ba36b745?w=500&auto=format&fit=crop&q=60',
    },
    {
      title: 'Wake Me Up',
      artist: 'Avicii',
      album: 'True',
      duration_secs: 247,
      source: 'youtube',
      url_or_id: 'IcrbM1l_BoI',
      thumbnail: 'https://images.unsplash.com/photo-1501386761578-eac5c94b800a?w=500&auto=format&fit=crop&q=60',
    },
  ],
  hiphop: [
    {
      title: 'Not Like Us',
      artist: 'Kendrick Lamar',
      album: 'Billboard Hot 100 #1',
      duration_secs: 274,
      source: 'youtube',
      url_or_id: 'H58vbez_m4E',
      thumbnail: 'https://images.unsplash.com/photo-1508700115892-45ecd05ae2ad?w=500&auto=format&fit=crop&q=60',
    },
    {
      title: 'FE!N',
      artist: 'Travis Scott ft. Playboi Carti',
      album: 'UTOPIA',
      duration_secs: 191,
      source: 'youtube',
      url_or_id: 'B9synWjqBn8',
      thumbnail: 'https://images.unsplash.com/photo-1493225457124-a3eb161ffa5f?w=500&auto=format&fit=crop&q=60',
    },
  ],
  rock: [
    {
      title: 'The Emptiness Machine',
      artist: 'Linkin Park',
      album: 'From Zero (Comeback 2024)',
      duration_secs: 190,
      source: 'youtube',
      url_or_id: 'SRXH9AbT280',
      thumbnail: 'https://images.unsplash.com/photo-1459749411175-04bf5292ceea?w=500&auto=format&fit=crop&q=60',
    },
    {
      title: 'Believer',
      artist: 'Imagine Dragons',
      album: 'Evolve',
      duration_secs: 204,
      source: 'youtube',
      url_or_id: '7wtfhZwyrcc',
      thumbnail: 'https://images.unsplash.com/photo-1511671782779-c97d3d27a1d4?w=500&auto=format&fit=crop&q=60',
    },
  ],
  acoustic: [
    {
      title: 'Beautiful Things',
      artist: 'Benson Boone',
      album: 'Fireworks & Rollerblades',
      duration_secs: 180,
      source: 'youtube',
      url_or_id: 'Oa_RSwwpPaA',
      thumbnail: 'https://images.unsplash.com/photo-1526478806334-5fd488fcaabc?w=500&auto=format&fit=crop&q=60',
    },
    {
      title: 'Lose Control',
      artist: 'Teddy Swims',
      album: "I've Tried Everything But Therapy",
      duration_secs: 210,
      source: 'youtube',
      url_or_id: 'GZ3zL7kT6_c',
      thumbnail: 'https://images.unsplash.com/photo-1459749411175-04bf5292ceea?w=500&auto=format&fit=crop&q=60',
    },
  ],
  kpop_jpop: [
    {
      title: 'Bling-Bang-Bang-Born',
      artist: 'Creepy Nuts',
      album: 'J-Pop Global Phenomenon',
      duration_secs: 172,
      source: 'youtube',
      url_or_id: 'lRDaREIDxEg',
      thumbnail: 'https://images.unsplash.com/photo-1508700115892-45ecd05ae2ad?w=500&auto=format&fit=crop&q=60',
    },
    {
      title: 'Supernova',
      artist: 'aespa',
      album: 'Armageddon - K-Pop Smash',
      duration_secs: 178,
      source: 'youtube',
      url_or_id: 'G8YNFjruzPk',
      thumbnail: 'https://images.unsplash.com/photo-1526478806334-5fd488fcaabc?w=500&auto=format&fit=crop&q=60',
    },
  ],
  soundcloud: [
    {
      title: 'Neon Nights & City Lights (Remix)',
      artist: 'SoundCloud Originals',
      album: 'Top Electronic Charts',
      duration_secs: 198,
      source: 'soundcloud',
      url_or_id: 'https://soundcloud.com/chillhopdotcom/streambeats-chill',
      thumbnail: 'https://images.unsplash.com/photo-1518709268805-4e9042af9f23?w=500&auto=format&fit=crop&q=60',
    },
    {
      title: 'Midnight Phonk Drift',
      artist: 'KSLV Noh & Ghostface Playa',
      album: 'SoundCloud Viral Phonk Top 50',
      duration_secs: 142,
      source: 'soundcloud',
      url_or_id: 'https://soundcloud.com/phonk-collective/drift-king',
      thumbnail: 'https://images.unsplash.com/photo-1508700115892-45ecd05ae2ad?w=500&auto=format&fit=crop&q=60',
    },
    {
      title: 'Tokyo Rain Lo-Fi Beat',
      artist: 'Kudasaibeats',
      album: 'The SoundCloud Tape',
      duration_secs: 165,
      source: 'soundcloud',
      url_or_id: 'https://soundcloud.com/kudasaibeats/the-technician-at-the-tea-parlor',
      thumbnail: 'https://images.unsplash.com/photo-1514525253161-7a46d19cd819?w=500&auto=format&fit=crop&q=60',
    },
  ],
  vpop: [
    {
      title: 'Đừng Làm Trái Tim Anh Đau',
      artist: 'Sơn Tùng M-TP',
      album: 'V-Pop Quán Quân 2024 - 2025',
      duration_secs: 326,
      source: 'youtube',
      url_or_id: 'abPmZCZZrFA',
      thumbnail: 'https://images.unsplash.com/photo-1493225457124-a3eb161ffa5f?w=500&auto=format&fit=crop&q=60',
    },
    {
      title: 'Từng Quen',
      artist: 'Wren Evans',
      album: 'Loi Choi - The New V-Pop Wave',
      duration_secs: 174,
      source: 'youtube',
      url_or_id: 'zepHPnUDROE',
      thumbnail: 'https://images.unsplash.com/photo-1459749411175-04bf5292ceea?w=500&auto=format&fit=crop&q=60',
    },
    {
      title: 'Nơi Này Có Anh',
      artist: 'Sơn Tùng M-TP',
      album: 'Hit Quốc Dân V-Pop',
      duration_secs: 279,
      source: 'youtube',
      url_or_id: 'FN7ALfpGxiI',
      thumbnail: 'https://images.unsplash.com/photo-1514525253161-7a46d19cd819?w=500&auto=format&fit=crop&q=60',
    },
    {
      title: 'Thủy Triều',
      artist: 'Quang Hùng MasterD',
      album: 'Giai Điệu Bắt Tai',
      duration_secs: 202,
      source: 'youtube',
      url_or_id: '7ig2lXjozdw',
      thumbnail: 'https://images.unsplash.com/photo-1470225620780-dba8ba36b745?w=500&auto=format&fit=crop&q=60',
    },
    {
      title: 'Không Thể Say',
      artist: 'HIEUTHUHAI',
      album: 'Ai Cũng Phải Bắt Đầu Từ Đâu Đó',
      duration_secs: 215,
      source: 'youtube',
      url_or_id: 'i0nd3NPJ4MI',
      thumbnail: 'https://images.unsplash.com/photo-1501386761578-eac5c94b800a?w=500&auto=format&fit=crop&q=60',
    },
    {
      title: 'Gặp Lại Năm Ta 60',
      artist: 'Orange',
      album: "Cam'On - Vietnamese Soul",
      duration_secs: 236,
      source: 'youtube',
      url_or_id: 'ZXNrz72k1ew',
      thumbnail: 'https://images.unsplash.com/photo-1511671782779-c97d3d27a1d4?w=500&auto=format&fit=crop&q=60',
    },
    {
      title: 'Cắt Đôi Nỗi Sầu',
      artist: 'Tăng Duy Tân',
      album: 'V-Pop Viral Sensation',
      duration_secs: 195,
      source: 'youtube',
      url_or_id: 'GpmOn4RyzZI',
      thumbnail: 'https://images.unsplash.com/photo-1508700115892-45ecd05ae2ad?w=500&auto=format&fit=crop&q=60',
    },
    {
      title: 'Bật Tình Yêu Lên',
      artist: 'Tăng Duy Tân & Hòa Minzy',
      album: 'Song Ca Nổi Bật',
      duration_secs: 204,
      source: 'youtube',
      url_or_id: 'KUx2Pod0KJ4',
      thumbnail: 'https://images.unsplash.com/photo-1516450360452-9312f5e86fc7?w=500&auto=format&fit=crop&q=60',
    },
    {
      title: 'Ngày Đầu Tiên',
      artist: 'Đức Phúc',
      album: 'Tình Ca Lãng Mạn',
      duration_secs: 210,
      source: 'youtube',
      url_or_id: 'rIXhXaQ8tiM',
      thumbnail: 'https://images.unsplash.com/photo-1526478806334-5fd488fcaabc?w=500&auto=format&fit=crop&q=60',
    },
    {
      title: 'Nấu Ăn Cho Em',
      artist: 'Đen Vâu (feat. PiaLinh)',
      album: 'Đen Vâu Hit Collection',
      duration_secs: 260,
      source: 'youtube',
      url_or_id: 'ukHK1GVyr0I',
      thumbnail: 'https://images.unsplash.com/photo-1459749411175-04bf5292ceea?w=500&auto=format&fit=crop&q=60',
    },
  ],
  lofi: [
    {
      title: 'lofi hip hop radio 📚 beats to relax/study to [LIVE 24/7]',
      artist: 'Lofi Girl',
      album: 'Lofi Girl 24/7 Live Radio',
      duration_secs: 0,
      source: 'youtube',
      url_or_id: 'jfKfPfyJRdk',
      thumbnail: 'https://i.ytimg.com/vi/jfKfPfyJRdk/hqdefault.jpg',
    },
    {
      title: 'synthwave radio 🌌 beats to chill/game to [LIVE 24/7]',
      artist: 'Lofi Girl',
      album: 'Lofi Girl Synthwave Live',
      duration_secs: 0,
      source: 'youtube',
      url_or_id: '4xDzrJKXOOY',
      thumbnail: 'https://i.ytimg.com/vi/4xDzrJKXOOY/hqdefault.jpg',
    },
    {
      title: 'lofi hip hop radio 💤 beats to sleep/chill to [LIVE 24/7]',
      artist: 'Lofi Girl',
      album: 'Lofi Sleep Live Stream',
      duration_secs: 0,
      source: 'youtube',
      url_or_id: 'rUxyKA_-grg',
      thumbnail: 'https://i.ytimg.com/vi/rUxyKA_-grg/hqdefault.jpg',
    },
    {
      title: 'Chillhop Radio - jazzy & lofi hip hop beats 🐾 [LIVE 24/7]',
      artist: 'Chillhop Music',
      album: 'Chillhop 24/7 Live Radio',
      duration_secs: 0,
      source: 'youtube',
      url_or_id: '5yx6BWlEVcY',
      thumbnail: 'https://i.ytimg.com/vi/5yx6BWlEVcY/hqdefault.jpg',
    },
    {
      title: 'Snowman (Lofi Version)',
      artist: 'Lofi Fruits Music',
      album: 'Chillhop Beats',
      duration_secs: 154,
      source: 'youtube',
      url_or_id: 'b1kbLwvqugk',
      thumbnail: 'https://images.unsplash.com/photo-1518495973542-4542c06a5843?w=500&auto=format&fit=crop&q=60',
    },
    {
      title: 'coffee breath (Lofi)',
      artist: 'Kudasai',
      album: 'Falling Beats',
      duration_secs: 142,
      source: 'youtube',
      url_or_id: 'Ggddxkj8tU0',
      thumbnail: 'https://images.unsplash.com/photo-1501386761578-eac5c94b800a?w=500&auto=format&fit=crop&q=60',
    },
    {
      title: 'Affection',
      artist: 'Jinsang',
      album: 'Life Collection',
      duration_secs: 150,
      source: 'youtube',
      url_or_id: 'XWLQKNvCepM',
      thumbnail: 'https://images.unsplash.com/photo-1514525253161-7a46d19cd819?w=500&auto=format&fit=crop&q=60',
    },
    {
      title: 'Controlla',
      artist: 'Idealism',
      album: 'Rainy Days',
      duration_secs: 168,
      source: 'youtube',
      url_or_id: 'LkhPi6J5Xg0',
      thumbnail: 'https://images.unsplash.com/photo-1470225620780-dba8ba36b745?w=500&auto=format&fit=crop&q=60',
    },
    {
      title: 'Biscuit (Lofi Chill)',
      artist: 'Lukrembo',
      album: 'Daily Lofi Vibes',
      duration_secs: 112,
      source: 'youtube',
      url_or_id: 'EtZ2m2Zm3vY',
      thumbnail: 'https://i.ytimg.com/vi/EtZ2m2Zm3vY/hqdefault.jpg',
    },
    {
      title: '5:32pm (Lofi Beat)',
      artist: 'The Deli',
      album: 'Vibes 2',
      duration_secs: 132,
      source: 'youtube',
      url_or_id: '6ustyT4Kx-g',
      thumbnail: 'https://i.ytimg.com/vi/6ustyT4Kx-g/hqdefault.jpg',
    },
  ],
  all: [
    {
      title: 'Die With A Smile',
      artist: 'Lady Gaga & Bruno Mars',
      album: 'Billboard Hot 100 #1',
      duration_secs: 251,
      source: 'youtube',
      url_or_id: 'kPa7bsKwL-c',
      thumbnail: 'https://images.unsplash.com/photo-1514525253161-7a46d19cd819?w=500&auto=format&fit=crop&q=60',
    },
    {
      title: 'APT. (feat. Bruno Mars)',
      artist: 'ROSÉ & Bruno Mars',
      album: 'Global Viral Sensation',
      duration_secs: 173,
      source: 'youtube',
      url_or_id: 'ekr2nIex040',
      thumbnail: 'https://images.unsplash.com/photo-1470225620780-dba8ba36b745?w=500&auto=format&fit=crop&q=60',
    },
    {
      title: 'Đừng Làm Trái Tim Anh Đau',
      artist: 'Sơn Tùng M-TP',
      album: 'V-Pop Quán Quân 2024 - 2025',
      duration_secs: 326,
      source: 'youtube',
      url_or_id: 'abPmZCZZrFA',
      thumbnail: 'https://images.unsplash.com/photo-1493225457124-a3eb161ffa5f?w=500&auto=format&fit=crop&q=60',
    },
    {
      title: 'Espresso',
      artist: 'Sabrina Carpenter',
      album: "Short n' Sweet (Global Top 10)",
      duration_secs: 175,
      source: 'youtube',
      url_or_id: 'eVli-tstM5E',
      thumbnail: 'https://images.unsplash.com/photo-1501386761578-eac5c94b800a?w=500&auto=format&fit=crop&q=60',
    },
    {
      title: 'Bling-Bang-Bang-Born',
      artist: 'Creepy Nuts',
      album: 'J-Pop Global Phenomenon',
      duration_secs: 172,
      source: 'youtube',
      url_or_id: 'lRDaREIDxEg',
      thumbnail: 'https://images.unsplash.com/photo-1508700115892-45ecd05ae2ad?w=500&auto=format&fit=crop&q=60',
    },
    {
      title: 'Idol (アイドル)',
      artist: 'YOASOBI',
      album: 'Oshi no Ko / J-Pop All-Kill',
      duration_secs: 213,
      source: 'youtube',
      url_or_id: 'ZRtdQ81jPUQ',
      thumbnail: 'https://images.unsplash.com/photo-1516450360452-9312f5e86fc7?w=500&auto=format&fit=crop&q=60',
    },
    {
      title: 'Từng Quen',
      artist: 'Wren Evans',
      album: 'Loi Choi - The New V-Pop Wave',
      duration_secs: 174,
      source: 'youtube',
      url_or_id: 'zepHPnUDROE',
      thumbnail: 'https://images.unsplash.com/photo-1459749411175-04bf5292ceea?w=500&auto=format&fit=crop&q=60',
    },
    {
      title: 'Supernova',
      artist: 'aespa',
      album: 'Armageddon - K-Pop Smash',
      duration_secs: 178,
      source: 'youtube',
      url_or_id: 'G8YNFjruzPk',
      thumbnail: 'https://images.unsplash.com/photo-1526478806334-5fd488fcaabc?w=500&auto=format&fit=crop&q=60',
    },
    {
      title: 'Magnetic',
      artist: 'ILLIT',
      album: 'SUPER REAL ME',
      duration_secs: 160,
      source: 'youtube',
      url_or_id: 'Vk5-c_v4gMU',
      thumbnail: 'https://images.unsplash.com/photo-1511671782779-c97d3d27a1d4?w=500&auto=format&fit=crop&q=60',
    },
    {
      title: 'Birds of a Feather',
      artist: 'Billie Eilish',
      album: 'Hit Me Hard and Soft',
      duration_secs: 196,
      source: 'youtube',
      url_or_id: 'V9PVRfjEBTI',
      thumbnail: 'https://images.unsplash.com/photo-1511671782779-c97d3d27a1d4?w=500&auto=format&fit=crop&q=60',
    },
  ],
  cortisol: [
    {
      title: 'A Low Cortisol Playlist (Sunset Waves)',
      artist: 'Etherealway & Lofi Chill',
      album: 'De-Stress & Peace',
      duration_secs: 3840,
      source: 'youtube',
      url_or_id: 'kPa7bsKwL-c',
      thumbnail: 'https://images.unsplash.com/photo-1507525428034-b723cf961d3e?w=500&auto=format&fit=crop&q=60',
    },
    {
      title: 'Snowman (Acoustic Slowed)',
      artist: 'Sia & Ethereal Beats',
      album: 'Low Cortisol Morning',
      duration_secs: 215,
      source: 'youtube',
      url_or_id: 'gset79KMmt0',
      thumbnail: 'https://images.unsplash.com/photo-1518495973542-4542c06a5843?w=500&auto=format&fit=crop&q=60',
    },
    {
      title: 'Dandelions (Slowed + Reverb)',
      artist: 'Ruth B.',
      album: 'Cortisol Relief',
      duration_secs: 245,
      source: 'youtube',
      url_or_id: 'W8a4sUabCUo',
      thumbnail: 'https://images.unsplash.com/photo-1470240731273-7821a6eeb6bd?w=500&auto=format&fit=crop&q=60',
    },
    {
      title: 'Golden Hour (Peaceful Piano)',
      artist: 'JVKE',
      album: 'Calm Sanctuary',
      duration_secs: 210,
      source: 'youtube',
      url_or_id: 'PEM0Vs8jf1w',
      thumbnail: 'https://images.unsplash.com/photo-1500382017468-9049fed747ef?w=500&auto=format&fit=crop&q=60',
    },
  ],
  working: [
    {
      title: 'Deep Focus Work & Coding Session',
      artist: 'Synthwave & Lofi Beats',
      album: 'Productive Flow',
      duration_secs: 1800,
      source: 'youtube',
      url_or_id: '5qap5aO4i9A',
      thumbnail: 'https://images.unsplash.com/photo-1517694712202-14dd9538aa97?w=500&auto=format&fit=crop&q=60',
    },
    {
      title: 'Resonance',
      artist: 'HOME',
      album: 'Chillwave Work Beats',
      duration_secs: 212,
      source: 'youtube',
      url_or_id: '8GW6sLrK40k',
      thumbnail: 'https://images.unsplash.com/photo-1526374965328-7f61d4dc18c5?w=500&auto=format&fit=crop&q=60',
    },
    {
      title: 'Coffee & Code (Alpha Waves)',
      artist: 'Ambient Work Music',
      album: 'Zero Distraction',
      duration_secs: 2400,
      source: 'youtube',
      url_or_id: 'jfKfPfyJRdk',
      thumbnail: 'https://images.unsplash.com/photo-1498050108023-c5249f4df085?w=500&auto=format&fit=crop&q=60',
    },
  ],
  lockin: [
    {
      title: 'LOCK IN (Aggressive Phonk & Focus)',
      artist: 'Kordhell & Hensonn',
      album: 'High Intensity Study',
      duration_secs: 195,
      source: 'youtube',
      url_or_id: 'w-sQRS-Mun8',
      thumbnail: 'https://images.unsplash.com/photo-1534447677768-be436bb09401?w=500&auto=format&fit=crop&q=60',
    },
    {
      title: 'Sahara',
      artist: 'Hensonn',
      album: 'Lock In Beast Mode',
      duration_secs: 171,
      source: 'youtube',
      url_or_id: '43R_kKqXvK4',
      thumbnail: 'https://images.unsplash.com/photo-1550745165-9bc0b252726f?w=500&auto=format&fit=crop&q=60',
    },
    {
      title: 'Midnight City (Dark Ambient Mix)',
      artist: 'M83 & Retro Beats',
      album: 'Tunnel Vision Study',
      duration_secs: 245,
      source: 'youtube',
      url_or_id: 'dX3k_QDnzHE',
      thumbnail: 'https://images.unsplash.com/photo-1518709268805-4e9042af9f23?w=500&auto=format&fit=crop&q=60',
    },
  ],
  gym: [
    {
      title: 'Murder In My Mind (Beast Mode)',
      artist: 'Kordhell',
      album: 'Gym Workout Bangers',
      duration_secs: 145,
      source: 'youtube',
      url_or_id: 'w-sQRS-Mun8',
      thumbnail: 'https://images.unsplash.com/photo-1517838277536-f5f99be501cd?w=500&auto=format&fit=crop&q=60',
    },
    {
      title: 'Montagem Mysterious Game',
      artist: 'LXNGVX',
      album: 'Brazilian Phonk Gym',
      duration_secs: 128,
      source: 'youtube',
      url_or_id: '7V_a_kE4N8w',
      thumbnail: 'https://images.unsplash.com/photo-1581009146145-b5ef050c2e1e?w=500&auto=format&fit=crop&q=60',
    },
    {
      title: 'Till I Collapse (Remix)',
      artist: 'Eminem & Neffex',
      album: 'PR Workout Motivation',
      duration_secs: 298,
      source: 'youtube',
      url_or_id: 'Obim8BYGnOE',
      thumbnail: 'https://images.unsplash.com/photo-1534367507873-d2d7e24c797f?w=500&auto=format&fit=crop&q=60',
    },
  ],
  nightdrive: [
    {
      title: 'Nightcall (Drive OST)',
      artist: 'Kavinsky',
      album: 'Late Night City Cruising',
      duration_secs: 259,
      source: 'youtube',
      url_or_id: 'MV_3Dpw-BRY',
      thumbnail: 'https://images.unsplash.com/photo-1509198397868-475647b2a1e5?w=500&auto=format&fit=crop&q=60',
    },
    {
      title: 'After Dark',
      artist: 'Mr.Kitty',
      album: 'Time (Midnight Drive)',
      duration_secs: 259,
      source: 'youtube',
      url_or_id: 'waAlgFq9Xq8',
      thumbnail: 'https://images.unsplash.com/photo-1519501025264-65ba15a82390?w=500&auto=format&fit=crop&q=60',
    },
  ],
  audius: [
    {
      title: 'Fragments',
      artist: 'Xsetra',
      album: 'Audius Drum & Bass',
      duration_secs: 212,
      source: 'audius',
      url_or_id: 'https://api.audius.co/v1/tracks/V66vyPP/stream?app_name=Spytify',
      thumbnail: 'https://v.monophonic.digital/content/baeaaaiqseau7mrpo7s6ibb7loyckmlix37ao33gltbea6qm3zud7mdxvbgyys/480x480.jpg',
    },
    {
      title: 'Never Let Me Go',
      artist: 'Duelle',
      album: 'Audius Bass',
      duration_secs: 198,
      source: 'audius',
      url_or_id: 'https://api.audius.co/v1/tracks/Duelle/stream?app_name=Spytify',
      thumbnail: 'https://images.unsplash.com/photo-1511671782779-c97d3d27a1d4?w=500&auto=format&fit=crop&q=80',
    },
    {
      title: 'Sunset Lover (Audius Remix)',
      artist: 'Petit Biscuit',
      album: 'Audius Chill Hi-Fi',
      duration_secs: 238,
      source: 'audius',
      url_or_id: 'https://api.audius.co/v1/tracks/Sunset/stream?app_name=Spytify',
      thumbnail: 'https://images.unsplash.com/photo-1470225620780-dba8ba36b745?w=500&auto=format&fit=crop&q=80',
    },
    {
      title: 'Neon Drive',
      artist: 'Kavinsky & Lorn',
      album: 'Audius Synthwave',
      duration_secs: 220,
      source: 'audius',
      url_or_id: 'https://api.audius.co/v1/tracks/Neon/stream?app_name=Spytify',
      thumbnail: 'https://images.unsplash.com/photo-1514525253161-7a46d19cd819?w=500&auto=format&fit=crop&q=80',
    },
  ],
};

// Curated artist avatars and default recommendations are imported from ../utils/artistAvatars

