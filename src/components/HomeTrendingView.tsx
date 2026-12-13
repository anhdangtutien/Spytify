import React, { useEffect, useState, useRef, useMemo } from 'react';
import { invoke } from '@tauri-apps/api/core';
import { 
  AudioLines, Play, Disc, TrendingUp, Music, 
  Crown, Loader2, RefreshCw, Headphones, Radio,
  Shuffle, X, Heart, Clock, ChevronDown, ChevronLeft, ChevronRight, ListMusic,
  FolderPlus, FolderCheck, Library, Check, Calendar, Plus
} from 'lucide-react';
import { SearchResult, Track, User, ArtistMix, UserAlbum } from '../types';
import { YoutubeIcon, SoundCloudIcon, AudiusIcon, ModernHomeIcon, SpyJamIcon } from './Icons';
import { applyCoverAutoZoom, getContrastTextColor, optimizeThumbnailUrl, handleImageError, sanitizeTrackTitle } from '../utils/trackUtils';
import { 
  POPULAR_ARTIST_AVATARS, 
  DEFAULT_FEATURED_ARTISTS, 
  RecentArtistItem, 
  getOrResolveArtistAvatar, 
  fetchArtistPortraitOnline 
} from '../utils/artistAvatars';
import { LanguageCode, getTranslation, pickLang } from '../locales/i18n';
import { ArtistMixModal } from './ArtistMixModal';
import { buildWeeklyMixAlbums, buildDailyMixAlbums, buildWeeklyMixAlbumsNative, buildDailyMixAlbumsNative, getLocalDayInfo, WeeklyMixAlbum } from '../utils/weeklyMix';
import { buildCombinedArtistMix, filterOutPlaylistCompilations } from '../utils/artistMixBuilder';

const RADIO_CARD_PALETTES = [
  '#ff9e7d',
  '#d79eff',
  '#ffe066',
  '#a8b4ff',
  '#7ee8a2',
  '#ff9ebc',
  '#7fd4ff',
  '#ffc078',
];

interface HomeTrendingViewProps {
  currentUser?: User | null;
  onPlaySearchResult: (result: SearchResult, allResults?: SearchResult[]) => void;
  currentTrack: Track | null;
  isPlaying: boolean;
  favorites: Set<string>;
  onToggleFavorite: (trackId: string) => void;
  accentColor?: string;
  language?: LanguageCode;
  albums?: UserAlbum[];
  onSaveArtistMixAsAlbum?: (mix: ArtistMix) => void;
  onNavigateToAlbums?: () => void;
  onPlayArtistMix?: (mix: ArtistMix, startTrackOrIndex?: SearchResult | number) => void;
  onAddToAlbum?: (track: Track) => void;
}

interface CategoryFilter {
  id: string;
  label: string;
  icon: string;
  group?: string;
}

type CreatorCategory = 'gaming' | 'entertainment' | 'vlog' | 'gym' | 'tech' | 'science' | 'lofi';

interface CreatorSuggestion {
  name: string;
  handle: string;
  tag: string;
  color: string;
  category: CreatorCategory;
  custom?: boolean;
}

function parseYoutubeChannelInput(raw: string): { handle: string; name: string } | null {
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

interface CreatorVideo {
  video_id: string;
  title: string;
  author: string;
  thumbnail: string;
  published: string;
  url: string;
  is_live?: boolean;
}

interface CreatorLiveVideo {
  video_id: string;
  title: string;
  thumbnail: string;
}

const CREATOR_POOL: CreatorSuggestion[] = [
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
const DEFAULT_CREATOR_SUGGESTIONS: CreatorSuggestion[] = (
  ['gaming', 'entertainment', 'vlog', 'gym', 'tech', 'science', 'lofi'] as CreatorCategory[]
)
  .map(category => CREATOR_POOL.find(creator => creator.category === category))
  .filter((creator): creator is CreatorSuggestion => Boolean(creator));

function optimizeCreatorAvatar(url: string): string {
  if (!url) return url;
  return url.replace(/=s\d+[^/]*$/, '=s176-c-k-c0x00ffffff-no-rj');
}

function formatCreatorPublished(value: string): string {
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

const CATEGORIES: CategoryFilter[] = [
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
const CURATED_BY_CATEGORY: Record<string, SearchResult[]> = {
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

export const HomeTrendingView: React.FC<HomeTrendingViewProps> = React.memo(({
  currentUser,
  onPlaySearchResult,
  currentTrack,
  isPlaying,
  favorites,
  onToggleFavorite,
  accentColor = '#ff2a55',
  language = 'vi',
  albums = [],
  onSaveArtistMixAsAlbum,
  onNavigateToAlbums,
  onPlayArtistMix,
  onAddToAlbum,
}) => {
  const [trendingTracks, setTrendingTracks] = useState<SearchResult[]>(CURATED_BY_CATEGORY.usuk);
  const [loading, setLoading] = useState(false);
  const [activeCategory, setActiveCategory] = useState<string>('usuk');
  const [isCategoryMenuOpen, setIsCategoryMenuOpen] = useState(false);
  const categoryDropdownRef = useRef<HTMLDivElement>(null);
  const [activeCreator, setActiveCreator] = useState<CreatorSuggestion | null>(null);
  const [creatorVideos, setCreatorVideos] = useState<CreatorVideo[]>([]);
  const [creatorLoading, setCreatorLoading] = useState(false);
  const [creatorError, setCreatorError] = useState('');
  const [creatorLive, setCreatorLive] = useState<CreatorLiveVideo | null>(null);
  const [creatorLiveLoading, setCreatorLiveLoading] = useState(false);
  const [creatorAvatars, setCreatorAvatars] = useState<Record<string, string>>(() => {
    try {
      return JSON.parse(localStorage.getItem('spytify_creator_avatars_v1') || '{}');
    } catch {
      return {};
    }
  });
  const [recentCreatorHandles, setRecentCreatorHandles] = useState<string[]>(() => {
    try {
      const parsed = JSON.parse(localStorage.getItem('spytify_recent_creator_handles_v1') || '[]');
      return Array.isArray(parsed) ? parsed.filter((value): value is string => typeof value === 'string') : [];
    } catch {
      return [];
    }
  });

  const [userHistory, setUserHistory] = useState<any[]>([]);
  const [customCreators, setCustomCreators] = useState<CreatorSuggestion[]>(() => {
    try {
      const parsed = JSON.parse(localStorage.getItem('spytify_custom_creators_v1') || '[]');
      return Array.isArray(parsed)
        ? parsed.filter((c): c is CreatorSuggestion => Boolean(c?.handle && c?.name)).map(c => ({ ...c, custom: true }))
        : [];
    } catch {
      return [];
    }
  });
  const [isAddingCreator, setIsAddingCreator] = useState(false);
  const [newCreatorInput, setNewCreatorInput] = useState('');
  const [newCreatorError, setNewCreatorError] = useState('');

  const creatorSuggestionList = useMemo(() => {
    const byHandle = new Map<string, CreatorSuggestion>([
      ...CREATOR_POOL.map(creator => [creator.handle.toLowerCase(), creator] as const),
      ...customCreators.map(creator => [creator.handle.toLowerCase(), creator] as const),
    ]);
    const byName = new Map(CREATOR_POOL.map(creator => [creator.name.trim().toLowerCase(), creator]));

    // Extract long-form / live YouTube channels watched in userHistory.
    const historyCreators: CreatorSuggestion[] = [];
    const historySeen = new Set<string>();
    for (const h of userHistory) {
      if (String(h?.source || '').toLowerCase() !== 'youtube') continue;
      const dur = Number(h?.duration_secs ?? 0);
      if (dur > 0 && dur < 480) continue; // skip regular short music tracks (< 8 min)
      const rawArtist = String(h?.artist || '').trim();
      const lower = rawArtist.toLowerCase();
      if (!rawArtist || lower.includes(' - topic') || lower.includes('vevo') || lower === 'unknown artist') continue;
      const matchedPool = byName.get(lower);
      if (matchedPool) {
        const key = matchedPool.handle.toLowerCase();
        if (!historySeen.has(key)) {
          historySeen.add(key);
          historyCreators.push(matchedPool);
        }
        continue;
      }
      const slug = rawArtist.replace(/[^a-zA-Z0-9._-]/g, '');
      if (slug.length >= 3) {
        const handle = `@${slug}`;
        const key = handle.toLowerCase();
        if (!historySeen.has(key) && !byHandle.has(key)) {
          historySeen.add(key);
          historyCreators.push({
            name: rawArtist,
            handle,
            tag: 'YouTube',
            color: RADIO_CARD_PALETTES[historyCreators.length % RADIO_CARD_PALETTES.length],
            category: 'entertainment',
          });
        }
      }
      if (historyCreators.length >= 4) break;
    }

    const recent = recentCreatorHandles
      .map(handle => byHandle.get(handle.toLowerCase()))
      .filter((creator): creator is CreatorSuggestion => Boolean(creator));

    const out: CreatorSuggestion[] = [];
    const seen = new Set<string>();
    const pushUnique = (list: CreatorSuggestion[]) => {
      for (const c of list) {
        const key = c.handle.toLowerCase();
        if (seen.has(key)) continue;
        seen.add(key);
        out.push(c);
      }
    };
    pushUnique(customCreators);
    pushUnique(historyCreators);
    pushUnique(recent);
    pushUnique(DEFAULT_CREATOR_SUGGESTIONS);
    pushUnique(CREATOR_POOL);
    return out.slice(0, 16);
  }, [customCreators, userHistory, recentCreatorHandles]);

  const handleAddCustomCreator = (e: React.FormEvent) => {
    e.preventDefault();
    const parsed = parseYoutubeChannelInput(newCreatorInput);
    if (!parsed) {
      setNewCreatorError(
        pickLang(language, {
          vi: 'Nhập @handle hoặc link kênh YouTube hợp lệ.',
          en: 'Enter a valid YouTube @handle or channel URL.',
          ja: '有効な @handle またはチャンネルURLを入力してください。',
          zh: '请输入有效的 YouTube @handle 或频道链接。',
          ko: '유효한 YouTube @handle 또는 채널 URL을 입력하세요.',
        })
      );
      return;
    }
    const nextEntry: CreatorSuggestion = {
      name: parsed.name,
      handle: parsed.handle,
      tag: 'YouTube',
      color: RADIO_CARD_PALETTES[customCreators.length % RADIO_CARD_PALETTES.length],
      category: 'entertainment',
      custom: true,
    };
    setCustomCreators(prev => {
      const next = [
        nextEntry,
        ...prev.filter(c => c.handle.toLowerCase() !== parsed.handle.toLowerCase()),
      ].slice(0, 12);
      try {
        localStorage.setItem('spytify_custom_creators_v1', JSON.stringify(next));
      } catch {}
      return next;
    });
    setNewCreatorInput('');
    setNewCreatorError('');
    setIsAddingCreator(false);
    creatorShelfScrollRef.current?.scrollTo({ left: 0, behavior: 'smooth' });
  };

  const handleRemoveCustomCreator = (handle: string) => {
    setCustomCreators(prev => {
      const next = prev.filter(c => c.handle.toLowerCase() !== handle.toLowerCase());
      try {
        localStorage.setItem('spytify_custom_creators_v1', JSON.stringify(next));
      } catch {}
      return next;
    });
  };

  const creatorHandlesKey = creatorSuggestionList.map(creator => creator.handle).join('|');

  const recordCreatorView = (handle: string) => {
    setRecentCreatorHandles(prev => {
      const next = [handle, ...prev.filter(item => item !== handle)].slice(0, 8);
      try {
        localStorage.setItem('spytify_recent_creator_handles_v1', JSON.stringify(next));
      } catch {}
      return next;
    });
  };

  useEffect(() => {
    let cancelled = false;
    const missing = creatorSuggestionList.filter(creator => !creatorAvatars[creator.handle]);
    if (missing.length === 0) return;
    Promise.all(
      missing.map(async creator => {
        try {
          const avatar = await invoke<string>('fetch_youtube_channel_avatar', { channel: creator.handle });
          return [creator.handle, avatar] as const;
        } catch {
          return null;
        }
      })
    ).then(entries => {
      if (cancelled) return;
      setCreatorAvatars(prev => {
        const next = { ...prev };
        for (const entry of entries) {
          if (entry?.[1]) next[entry[0]] = entry[1];
        }
        try {
          localStorage.setItem('spytify_creator_avatars_v1', JSON.stringify(next));
        } catch {}
        return next;
      });
    });
    return () => {
      cancelled = true;
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [creatorHandlesKey]);

  useEffect(() => {
    if (!activeCreator) return;
    let cancelled = false;
    setCreatorLoading(true);
    setCreatorError('');
    setCreatorVideos([]);
    invoke<CreatorVideo[]>('fetch_youtube_channel_videos', { channel: activeCreator.handle })
      .then(videos => {
        if (!cancelled) setCreatorVideos(Array.isArray(videos) ? videos : []);
      })
      .catch(error => {
        if (!cancelled) setCreatorError(String(error));
      })
      .finally(() => {
        if (!cancelled) setCreatorLoading(false);
      });
    return () => {
      cancelled = true;
    };
  }, [activeCreator]);

  // If the channel is broadcasting right now, surface its live stream on top of
  // the video grid (channels like Lofi Girl are mostly known for the 24/7 live).
  useEffect(() => {
    if (!activeCreator) {
      setCreatorLive(null);
      setCreatorLiveLoading(false);
      return;
    }
    const isTauriRuntime =
      typeof window !== 'undefined' &&
      Boolean((window as any).__TAURI_INTERNALS__) &&
      !(window as any).__TAURI_WEB_SHIM__;
    setCreatorLive(null);
    if (!isTauriRuntime) {
      setCreatorLiveLoading(false);
      return;
    }
    let cancelled = false;
    setCreatorLiveLoading(true);
    invoke<CreatorLiveVideo | null>('fetch_youtube_channel_live', { channel: activeCreator.handle })
      .then(live => {
        if (!cancelled) setCreatorLive(live ?? null);
      })
      .catch(() => {
        if (!cancelled) setCreatorLive(null);
      })
      .finally(() => {
        if (!cancelled) setCreatorLiveLoading(false);
      });
    return () => {
      cancelled = true;
    };
  }, [activeCreator]);

  useEffect(() => {
    if (!activeCreator) return;
    const onKeyDown = (event: KeyboardEvent) => {
      if (event.key === 'Escape') setActiveCreator(null);
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [activeCreator]);

  useEffect(() => {
    const handleClickOutside = (e: MouseEvent) => {
      if (categoryDropdownRef.current && !categoryDropdownRef.current.contains(e.target as Node)) {
        setIsCategoryMenuOpen(false);
      }
    };
    if (isCategoryMenuOpen) {
      document.addEventListener('mousedown', handleClickOutside);
    }
    return () => {
      document.removeEventListener('mousedown', handleClickOutside);
    };
  }, [isCategoryMenuOpen]);

  // Nghệ sĩ hay nghe của tài khoản hiện tại & lịch sử/yêu thích cho Weekly Mix Albums
  const [recentArtists, setRecentArtists] = useState<RecentArtistItem[]>(DEFAULT_FEATURED_ARTISTS);
  const [userFavorites, setUserFavorites] = useState<Track[]>([]);

  // Hero Billboard Showcase State (Tự động slideshow & cho phép chọn nghệ sĩ từ danh sách đề xuất)
  const [heroIndex, setHeroIndex] = useState(0);
  const [isHeroPaused, setIsHeroPaused] = useState(false);

  const heroArtists = useMemo(() => {
    return recentArtists;
  }, [recentArtists]);

  const artistTrackPreviews = useMemo(() => {
    const map = new Map<string, string[]>();
    const addTitle = (artistName: string | undefined, rawTitle: string | undefined) => {
      const key = (artistName || '').trim().toLowerCase();
      const title = sanitizeTrackTitle(rawTitle || '').trim();
      if (!key || !title) return;
      const list = map.get(key) || [];
      if (list.length < 3 && !list.some(t => t.toLowerCase() === title.toLowerCase())) {
        list.push(title);
        map.set(key, list);
      }
    };
    for (const h of userHistory) addTitle(h?.artist, h?.title);
    for (const f of userFavorites) addTitle(f?.artist, f?.title);
    for (const alb of albums) {
      for (const t of alb.tracks || []) addTitle(t?.artist, t?.title);
    }
    for (const a of recentArtists) addTitle(a.artist, a.topTrackTitle);
    return map;
  }, [userHistory, userFavorites, albums, recentArtists]);

  // Tự động chuyển slide cross-fade nhanh hơn (tạm dừng khi hover chuột hoặc tương tác)
  useEffect(() => {
    if (heroArtists.length <= 1 || isHeroPaused) return;
    const timer = setInterval(() => {
      if (typeof document !== "undefined" && document.hidden) return;
      setHeroIndex(prev => (prev + 1) % heroArtists.length);
    }, 6000);
    return () => clearInterval(timer);
  }, [heroArtists.length, isHeroPaused]);

  // Artist Album Mix (Powered by Rust Backend)
  const [activeArtistMix, setActiveArtistMix] = useState<ArtistMix | null>(null);
  const [loadingArtistMix, setLoadingArtistMix] = useState(false);
  const [loadingArtistName, setLoadingArtistName] = useState<string>('');
  const mixTracklistRef = useRef<HTMLDivElement | null>(null);
  const soloArtistsScrollRef = useRef<HTMLDivElement | null>(null);
  const recentArtistsScrollRef = useRef<HTMLDivElement | null>(null);
  const top10ScrollRef = useRef<HTMLDivElement | null>(null);
  const creatorShelfScrollRef = useRef<HTMLDivElement | null>(null);

  // Vertical mouse-wheel drives horizontal carousels on the shelves marked
  // with .spytify-wheel-x (Daily/Weekly Mix and the YouTube creator shelf).
  useEffect(() => {
    const handleWheel = (event: WheelEvent) => {
      if (event.ctrlKey) return;
      const target = event.target as HTMLElement | null;
      const row = target?.closest?.('.spytify-wheel-x') as HTMLElement | null;
      if (!row || row.scrollWidth <= row.clientWidth) return;
      const delta =
        Math.abs(event.deltaY) > Math.abs(event.deltaX) ? event.deltaY : event.deltaX;
      if (!delta) return;
      event.preventDefault();
      row.scrollLeft += delta * 2.5;
    };
    window.addEventListener('wheel', handleWheel, { passive: false });
    return () => window.removeEventListener('wheel', handleWheel);
  }, []);

  const scrollSiblingShelf = (btn: HTMLButtonElement, direction: 'left' | 'right') => {
    const track = btn.parentElement?.querySelector('.spytify-shelf-track') as HTMLElement | null;
    if (!track) return;
    track.scrollBy({ left: direction === 'left' ? -680 : 680, behavior: 'smooth' });
  };

  const renderHoverShelfArrows = () => (
    <>
      <button
        type="button"
        onClick={e => scrollSiblingShelf(e.currentTarget, 'left')}
        aria-label="Scroll left"
        className="hidden sm:flex absolute left-1.5 top-[38%] -translate-y-1/2 z-30 h-9 w-9 items-center justify-center rounded-full border border-white/15 bg-black/75 text-white shadow-xl backdrop-blur-md opacity-0 pointer-events-none transition-all duration-200 group-hover/shelf:opacity-100 group-hover/shelf:pointer-events-auto hover:scale-105 hover:bg-black/90 cursor-pointer"
      >
        <ChevronLeft className="h-4 w-4" />
      </button>
      <button
        type="button"
        onClick={e => scrollSiblingShelf(e.currentTarget, 'right')}
        aria-label="Scroll right"
        className="hidden sm:flex absolute right-1.5 top-[38%] -translate-y-1/2 z-30 h-9 w-9 items-center justify-center rounded-full border border-white/15 bg-black/75 text-white shadow-xl backdrop-blur-md opacity-0 pointer-events-none transition-all duration-200 group-hover/shelf:opacity-100 group-hover/shelf:pointer-events-auto hover:scale-105 hover:bg-black/90 cursor-pointer"
      >
        <ChevronRight className="h-4 w-4" />
      </button>
    </>
  );

  const scrollMixTracklist = (direction: 'left' | 'right') => {
    if (mixTracklistRef.current) {
      const scrollAmount = 540;
      mixTracklistRef.current.scrollBy({
        left: direction === 'left' ? -scrollAmount : scrollAmount,
        behavior: 'smooth',
      });
    }
  };

  // Đóng modal khi nhấn phím Escape
  useEffect(() => {
    const handleKeyDown = (e: KeyboardEvent) => {
      if (e.key === 'Escape' && activeArtistMix) {
        setActiveArtistMix(null);
      }
    };
    window.addEventListener('keydown', handleKeyDown);
    return () => window.removeEventListener('keydown', handleKeyDown);
  }, [activeArtistMix]);

  // Ngăn chặn cuộn dọc trang khi lăn chuột trên danh sách nghệ sĩ hoặc Top 10 (trượt ngang nội bộ)
  useEffect(() => {
    const bindHorizontalWheel = (el: HTMLDivElement | null) => {
      if (!el) return undefined;
      const handleWheel = (e: WheelEvent) => {
        if (el.scrollWidth <= el.clientWidth) return;
        if (Math.abs(e.deltaY) > Math.abs(e.deltaX)) {
          e.preventDefault();
          el.scrollLeft += e.deltaY * 2.5;
        }
      };
      el.addEventListener('wheel', handleWheel, { passive: false });
      return () => el.removeEventListener('wheel', handleWheel);
    };

    const cleanupSoloArtists = bindHorizontalWheel(soloArtistsScrollRef.current);
    const cleanupArtists = bindHorizontalWheel(recentArtistsScrollRef.current);
    const cleanupTop10 = bindHorizontalWheel(top10ScrollRef.current);
    return () => {
      cleanupSoloArtists?.();
      cleanupArtists?.();
      cleanupTop10?.();
    };
  }, [recentArtists, trendingTracks, loading]);

  useEffect(() => {
    const userId = currentUser?.id || 'guest_spy';
    Promise.all([
      invoke<any[]>('db_get_history', { userId, limit: 300 }).catch(() => []),
      invoke<Track[]>('db_get_favorites', { userId }).catch(() => [])
    ]).then(([historyList, favList]) => {
      setUserHistory(Array.isArray(historyList) ? historyList : []);
      setUserFavorites(Array.isArray(favList) ? favList : []);
      const counts: Record<string, { count: number; cover?: string; topTitle?: string; id?: string }> = {};

      for (const t of favList) {
        if (t.artist && t.artist.trim().length > 1 && !t.artist.toLowerCase().includes('unknown')) {
          const clean = t.artist.split(',')[0].split('&')[0].split(/ x | ft\.?| feat\.?/i)[0].trim();
          if (!counts[clean]) {
            counts[clean] = { count: 0, cover: t.cover_art || (t as any).thumbnail, topTitle: t.title, id: t.path_or_url || t.id };
          }
          counts[clean].count += 3;
        }
      }

      for (const h of historyList) {
        if (h.artist && h.artist.trim().length > 1 && !h.artist.toLowerCase().includes('unknown')) {
          const clean = h.artist.split(',')[0].split('&')[0].split(/ x | ft\.?| feat\.?/i)[0].trim();
          let cover: string | undefined;
          if (h.track_json) {
            try {
              const parsed = typeof h.track_json === 'string' ? JSON.parse(h.track_json) : h.track_json;
              cover = parsed.thumbnail || parsed.album_art_url;
            } catch {}
          }
          if (!counts[clean]) {
            counts[clean] = { count: 0, cover, topTitle: h.track_title, id: h.path_or_url || h.track_id };
          }
          counts[clean].count += 1;
          if (!counts[clean].cover && cover) counts[clean].cover = cover;
        }
      }

      const userList = Object.entries(counts)
        .sort((a, b) => b[1].count - a[1].count)
        .slice(0, 24)
        .map(([artist, data]) => {
          const avatar = getOrResolveArtistAvatar(artist, data.cover);
          return {
            artist,
            count: data.count,
            avatar,
            topTrackTitle: data.topTitle,
            sampleVideoId: data.id,
          };
        });

      if (userList.length > 0) {
        setRecentArtists(userList);

        // Dynamically fetch verified portraits from Deezer for artists without a custom portrait
        userList.forEach(item => {
          fetchArtistPortraitOnline(item.artist).then(pic => {
            if (pic) {
              setRecentArtists(prev => prev.map(a => a.artist === item.artist ? { ...a, avatar: pic } : a));
            }
          });
        });
      } else {
        setRecentArtists(DEFAULT_FEATURED_ARTISTS);
      }
    });
  }, [currentUser?.id]);

  const collectLocalArtistFallback = (artistName: string): SearchResult[] => {
    const norm = artistName.trim().toLowerCase();
    const out: SearchResult[] = [];
    const seen = new Set<string>();
    const addCandidate = (r: SearchResult) => {
      if (!r.url_or_id || !r.title) return;
      const key = r.url_or_id.trim().toLowerCase();
      if (seen.has(key)) return;
      seen.add(key);
      out.push(r);
    };

    for (const f of userFavorites) {
      if (f.artist?.toLowerCase().includes(norm)) {
        addCandidate({
          title: f.title,
          artist: f.artist,
          album: f.album || 'Favorites',
          duration_secs: f.duration_secs || 200,
          source: f.source,
          url_or_id: f.path_or_url || f.id,
          thumbnail: f.cover_art,
        });
      }
    }
    for (const h of userHistory) {
      if (h.artist?.toLowerCase().includes(norm) && (h.path_or_url || h.track_id) && h.track_title) {
        addCandidate({
          title: h.track_title,
          artist: h.artist,
          album: `${artistName} Mix`,
          duration_secs: h.duration_secs || 200,
          source: (h.source as any) || 'youtube',
          url_or_id: h.path_or_url || h.track_id,
          thumbnail: h.cover_art,
        });
      }
    }
    for (const item of Object.values(CURATED_BY_CATEGORY).flat()) {
      if (item.artist?.toLowerCase().includes(norm)) {
        addCandidate(item);
      }
    }
    return out;
  };

  const fetchSoloArtistMix = async (
    artistItem: RecentArtistItem,
    cardPaletteHex?: string
  ): Promise<ArtistMix | null> => {
    const mix = await invoke<ArtistMix>('get_artist_album_mix', {
      artist: artistItem.artist,
      userId: currentUser?.id || null,
    });
    if (mix && mix.tracks && mix.tracks.length > 0) {
      const cleanedTracks = filterOutPlaylistCompilations(mix.tracks);
      return {
        ...mix,
        cover_art: artistItem.avatar || mix.cover_art || cleanedTracks[0]?.thumbnail || null,
        track_count: cleanedTracks.length,
        tracks: cleanedTracks,
        ...(cardPaletteHex ? { card_palette_hex: cardPaletteHex } : {}),
      };
    }
    return null;
  };

  const fetchCombinedArtistMix = async (
    primary: RecentArtistItem,
    companions: RecentArtistItem[],
    cardPaletteHex?: string
  ): Promise<ArtistMix | null> => {
    const seen = new Set<string>([primary.artist.trim().toLowerCase()]);
    const distinctCompanions: RecentArtistItem[] = [];
    for (const c of companions) {
      const key = c.artist.trim().toLowerCase();
      if (!key || seen.has(key)) continue;
      seen.add(key);
      distinctCompanions.push(c);
      if (distinctCompanions.length >= 2) break;
    }

    const targets = [primary, ...distinctCompanions];
    const settled = await Promise.allSettled(
      targets.map(async (item) => {
        try {
          const mix = await invoke<ArtistMix>('get_artist_album_mix', {
            artist: item.artist,
            userId: currentUser?.id || null,
          });
          if (mix?.tracks && mix.tracks.length > 0) {
            return mix.tracks;
          }
        } catch {}
        return collectLocalArtistFallback(item.artist);
      })
    );

    const tracksByArtist = targets.map((item, idx) => {
      const res = settled[idx];
      const tracks = res.status === 'fulfilled' && res.value.length > 0
        ? res.value
        : collectLocalArtistFallback(item.artist);
      return { artist: item.artist, tracks };
    });

    const combined = buildCombinedArtistMix({
      primaryArtist: primary,
      companionArtists: distinctCompanions,
      tracksByArtist,
      language,
      maxTracks: 28,
      cardPaletteHex,
    });

    return combined.tracks.length > 0 ? combined : null;
  };

  // Mở Album Mix của nghệ sĩ đơn (Solo Artist)
  const handleOpenArtistMix = async (
    artistItem: RecentArtistItem,
    cardPaletteHex?: string
  ) => {
    setLoadingArtistName(artistItem.artist);
    setLoadingArtistMix(true);
    try {
      const mix = await fetchSoloArtistMix(artistItem, cardPaletteHex);
      if (mix) {
        setActiveArtistMix(mix);
      } else {
        handlePlayArtistDirect(artistItem);
      }
    } catch (err) {
      console.warn('Failed to load artist mix from Rust backend:', err);
      handlePlayArtistDirect(artistItem);
    } finally {
      setLoadingArtistMix(false);
      setLoadingArtistName('');
    }
  };

  // Phát Album Mix của nghệ sĩ đơn trực tiếp
  const handlePlayArtistMixDirect = async (
    artistItem: RecentArtistItem,
    cardPaletteHex?: string
  ) => {
    setLoadingArtistName(artistItem.artist);
    setLoadingArtistMix(true);
    try {
      const mix = await fetchSoloArtistMix(artistItem, cardPaletteHex);
      if (mix) {
        if (onPlayArtistMix) {
          onPlayArtistMix(mix, 0);
        }
      } else {
        handlePlayArtistDirect(artistItem);
      }
    } catch (err) {
      console.warn('Failed to direct play artist mix:', err);
      handlePlayArtistDirect(artistItem);
    } finally {
      setLoadingArtistMix(false);
      setLoadingArtistName('');
    }
  };

  // Mở Mix kết hợp nhiều nghệ sĩ (Your top mix — bao gồm cả 2 nghệ sĩ vòng tròn hai bên)
  const handleOpenCombinedArtistMix = async (
    artistItem: RecentArtistItem,
    companions: RecentArtistItem[],
    cardPaletteHex?: string
  ) => {
    setLoadingArtistName(artistItem.artist);
    setLoadingArtistMix(true);
    try {
      const combined = await fetchCombinedArtistMix(artistItem, companions, cardPaletteHex);
      if (combined) {
        setActiveArtistMix(combined);
      } else {
        await handleOpenArtistMix(artistItem);
      }
    } catch (err) {
      console.warn('Failed to load combined artist mix:', err);
      await handleOpenArtistMix(artistItem);
    } finally {
      setLoadingArtistMix(false);
      setLoadingArtistName('');
    }
  };

  // Phát trực tiếp Mix kết hợp nhiều nghệ sĩ (Your top mix)
  const handlePlayCombinedArtistMixDirect = async (
    artistItem: RecentArtistItem,
    companions: RecentArtistItem[],
    cardPaletteHex?: string
  ) => {
    setLoadingArtistName(artistItem.artist);
    setLoadingArtistMix(true);
    try {
      const combined = await fetchCombinedArtistMix(artistItem, companions, cardPaletteHex);
      if (combined) {
        if (onPlayArtistMix) {
          onPlayArtistMix(combined, 0);
        } else if (combined.tracks.length > 0) {
          onPlaySearchResult(combined.tracks[0], combined.tracks);
        }
      } else {
        await handlePlayArtistMixDirect(artistItem);
      }
    } catch (err) {
      console.warn('Failed to direct play combined artist mix:', err);
      await handlePlayArtistMixDirect(artistItem);
    } finally {
      setLoadingArtistMix(false);
      setLoadingArtistName('');
    }
  };

  const handlePlayArtistDirect = async (artistItem: RecentArtistItem) => {
    // 1. Kiểm tra nếu có bài mẫu từ lịch sử
    if (artistItem.sampleVideoId && artistItem.topTrackTitle) {
      onPlaySearchResult({
        url_or_id: artistItem.sampleVideoId,
        title: artistItem.topTrackTitle,
        artist: artistItem.artist,
        album: artistItem.topTrackTitle || 'Top Hits',
        duration_secs: 180,
        source: 'youtube',
        thumbnail: artistItem.avatar,
      });
      return;
    }
    // 2. Tìm bài trong curated hoặc tìm kiếm online
    const curatedMatches = Object.values(CURATED_BY_CATEGORY)
      .flat()
      .filter(t => t.artist?.toLowerCase().includes(artistItem.artist.toLowerCase()));
    if (curatedMatches.length > 0) {
      onPlaySearchResult(curatedMatches[0], curatedMatches);
      return;
    }
    try {
      const results = await invoke<SearchResult[]>('search_online', {
        query: `${artistItem.artist} bài hát hay nhất official audio`,
        source: 'youtube',
      });
      if (results && results.length > 0) {
        onPlaySearchResult(results[0], results);
      }
    } catch (e) {
      console.error(e);
    }
  };

  const GENRE_SEARCH_FALLBACK: Record<string, string> = {
    rnb: 'top r&b soul songs playlist official audio',
    classical: 'classical music study piano masterpiece',
    jazz: 'relaxing jazz music coffee shop cafe chill',
    phonk: 'drift phonk playlist bass boosted gym aggressive',
  };

  const fetchTrending = async (category: string, forceRefresh = false) => {
    setLoading(true);
    setTrendingTracks([]);

    try {
      let results: SearchResult[] = [];
      try {
        results = await invoke<SearchResult[]>('get_trending_hits', { category, forceRefresh });
      } catch {
        results = [];
      }

      if ((!results || results.length === 0) && GENRE_SEARCH_FALLBACK[category]) {
        results = await invoke<SearchResult[]>('search_youtube_stream', { query: GENRE_SEARCH_FALLBACK[category] });
      }

      const curated = CURATED_BY_CATEGORY[category] || [];
      const pool = results && results.length > 0 ? [...results, ...curated] : curated;

      const unique: SearchResult[] = [];
      for (const item of pool) {
        const itemTitleNorm = item.title.trim().toLowerCase();
        const exists = unique.some(
          u => u.url_or_id === item.url_or_id ||
               u.title.trim().toLowerCase() === itemTitleNorm ||
               (u.title.trim().toLowerCase().startsWith(itemTitleNorm.slice(0, 18)) &&
                u.artist.trim().toLowerCase() === item.artist.trim().toLowerCase())
        );
        if (!exists) {
          unique.push(item);
        }
      }
      setTrendingTracks(unique.length > 0 ? unique : (CURATED_BY_CATEGORY[category] || CURATED_BY_CATEGORY.usuk));
    } catch (err) {
      console.error('Failed to fetch trending hits:', err);
      setTrendingTracks(CURATED_BY_CATEGORY[category] || CURATED_BY_CATEGORY.usuk);
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    fetchTrending(activeCategory);
  }, [activeCategory]);

  const formatTime = (secs: number) => {
    if (!secs || isNaN(secs) || secs < 0 || secs > 86400) return '--:--';
    const m = Math.floor(secs / 60);
    const s = Math.floor(secs % 60);
    return `${m}:${s < 10 ? '0' : ''}${s}`;
  };

  const getSourceBadge = (source: string) => {
    switch (source) {
      case 'youtube':
        return (
          <span 
            className="text-[9px] font-bold px-1.5 py-0.5 rounded bg-[#16161c] border flex items-center gap-1 font-mono"
            style={{ color: accentColor, borderColor: `${accentColor}50` }}
          >
            <YoutubeIcon className="w-2.5 h-2.5" />YT HI-FI
          </span>
        );
      case 'soundcloud':
        return (
          <span className="text-[9px] font-bold px-1.5 py-0.5 rounded bg-[#16161c] text-orange-400 border border-orange-500/30 flex items-center gap-1 font-mono">
            <SoundCloudIcon className="w-2.5 h-2.5" />SC
          </span>
        );
      case 'audius':
        return (
          <span className="text-[9px] font-bold px-1.5 py-0.5 rounded bg-[#16161c] text-white border border-white/20 flex items-center gap-1 font-mono">
            <AudiusIcon className="w-2.5 h-2.5" style={{ color: accentColor }} />AUDIUS
          </span>
        );
      default:
        return (
          <span className="text-[9px] font-bold px-1.5 py-0.5 rounded bg-[#16161c] text-white border border-white/20 font-mono">
            LOSSLESS
          </span>
        );
    }
  };

  const featured = trendingTracks[0] || CURATED_BY_CATEGORY.usuk[0];
  const top10 = trendingTracks.slice(0, 10);

  // Real-time local calendar day watcher so Daily Mix & Weekly Mix auto-rotate at 00:00 / Monday
  const [liveDayKey, setLiveDayKey] = useState<string>(() => getLocalDayInfo().dayKey);
  useEffect(() => {
    const timer = window.setInterval(() => {
      const nextKey = getLocalDayInfo().dayKey;
      setLiveDayKey((prev) => (prev === nextKey ? prev : nextKey));
    }, 60_000);
    return () => window.clearInterval(timer);
  }, []);

  const [dailyMixAlbums, setDailyMixAlbums] = useState<WeeklyMixAlbum[]>([]);
  useEffect(() => {
    let cancelled = false;
    buildDailyMixAlbumsNative({
      history: userHistory,
      favorites: userFavorites,
      recentArtists,
      curatedByCategory: CURATED_BY_CATEGORY,
      language,
      now: new Date(),
    }).then(result => {
      if (!cancelled) setDailyMixAlbums(result);
    });
    return () => {
      cancelled = true;
    };
  }, [userHistory, userFavorites, recentArtists, language, liveDayKey]);

  const [weeklyMixAlbums, setWeeklyMixAlbums] = useState<WeeklyMixAlbum[]>([]);
  useEffect(() => {
    let cancelled = false;
    buildWeeklyMixAlbumsNative({
      history: userHistory,
      favorites: userFavorites,
      recentArtists,
      curatedByCategory: CURATED_BY_CATEGORY,
      language,
      now: new Date(),
      userKey: currentUser?.id || currentUser?.username || 'guest',
    }).then(result => {
      if (!cancelled) setWeeklyMixAlbums(result);
    });
    return () => {
      cancelled = true;
    };
  }, [userHistory, userFavorites, recentArtists, language, liveDayKey, currentUser?.id, currentUser?.username]);


  const renderEditorialMixShelf = (mixes: WeeklyMixAlbum[], seriesLabel: string) => {
    if (mixes.length === 0) return null;
    return (
      <div className="space-y-3.5 pt-2">
        <div className="flex flex-wrap items-end justify-between gap-2 pb-1">
          <div>
            <p className="text-[11px] font-medium text-zinc-400 tracking-wide">
              {pickLang(language, {
                vi: 'Dành riêng cho',
                en: 'Made For',
                ja: 'あなたへのおすすめ',
                zh: '专为打造',
                ko: '회원님을 위한 추천',
              })}
            </p>
            <div className="flex items-center gap-2.5 mt-0.5 flex-wrap">
              <h2 className="text-lg sm:text-xl font-black text-white tracking-tight">
                {currentUser?.display_name || currentUser?.username || pickLang(language, {
                  vi: 'Bạn',
                  en: 'You',
                  ja: 'あなた',
                  zh: '你',
                  ko: '회원님',
                })}
              </h2>
              <span
                className="inline-flex items-center gap-1 text-[10px] font-mono font-bold uppercase px-2 py-0.5 rounded-full border"
                style={{
                  color: accentColor,
                  backgroundColor: `${accentColor}15`,
                  borderColor: `${accentColor}35`,
                }}
              >
                <Disc className="w-3 h-3" />
                <span>{seriesLabel}</span>
              </span>
            </div>
          </div>
          <span className="text-xs text-[#777] font-mono flex items-center gap-1.5 pb-0.5">
            <Calendar className="w-3.5 h-3.5" />
            <span>{mixes[0].weekLabel}</span>
          </span>
        </div>

        <div className="relative group/shelf">
          {renderHoverShelfArrows()}
          <div className="spytify-shelf-track spytify-cv-section spytify-wheel-x flex items-stretch gap-3.5 overflow-x-auto hover-scrollbar py-1">
            {mixes.map((mix) => {
            const posterSrc = mix.heroCover || mix.cover_art || mix.mosaicCovers[0] || '';
            return (
              <div
                key={mix.id}
                onClick={() => setActiveArtistMix(mix)}
                className="group w-[164px] sm:w-[178px] md:w-[190px] flex-shrink-0 p-2 rounded-2xl bg-transparent hover:bg-white/[0.06] transition-all flex flex-col cursor-pointer"
              >
                {/* Editorial Poster Artwork Canvas */}
                <div
                  data-keep-dark="true"
                  className="relative aspect-square w-full rounded-xl overflow-hidden bg-[#141414] shadow-md"
                >
                  {posterSrc ? (
                    <img
                      src={optimizeThumbnailUrl(posterSrc) || posterSrc}
                      alt={mix.title}
                      referrerPolicy="no-referrer"
                      onError={(e) => handleImageError(e)}
                      loading="lazy"
                      className="w-full h-full object-cover group-hover:scale-105 transition-transform duration-500"
                    />
                  ) : (
                    <div className="w-full h-full flex items-center justify-center text-zinc-600">
                      <Disc className="w-12 h-12" />
                    </div>
                  )}

                  {/* Subtle Contrast Scrim */}
                  <div className="absolute inset-0 bg-gradient-to-t from-black/75 via-black/15 to-black/20" />

                  {/* Top-Left Brand Audio Badge */}
                  <span
                    className="absolute top-2.5 left-2.5 z-10 w-5 h-5 rounded-full flex items-center justify-center shadow-sm"
                    style={{ backgroundColor: mix.accentHex, color: '#0b0b10' }}
                  >
                    <SpyJamIcon className="w-3.5 h-3.5" style={{ backgroundColor: '#0b0b10' }} />
                  </span>

                  {/* Bottom Editorial Label + Mix Number Strip */}
                  <div className="absolute inset-x-2.5 bottom-3 flex items-end justify-between gap-1.5 z-10">
                    <span
                      className="px-2 py-0.5 rounded-md text-[11px] sm:text-xs font-black tracking-tight shadow-sm whitespace-nowrap"
                      style={{ backgroundColor: mix.accentHex, color: '#0b0b10' }}
                    >
                      {seriesLabel}
                    </span>
                    <span
                      className="px-2 py-0.5 rounded-md text-base sm:text-lg font-black font-mono leading-none tracking-tight shadow-sm"
                      style={{ backgroundColor: mix.accentHex, color: '#0b0b10' }}
                    >
                      {mix.mixNumber}
                    </span>
                  </div>

                  {/* Sleek Signature Accent Strip */}
                  <div
                    className="absolute inset-x-0 bottom-0 h-1 z-10"
                    style={{ backgroundColor: mix.accentHex }}
                  />

                  {/* Floating Hover Play Button */}
                  <button
                    type="button"
                    onClick={(e) => {
                      e.stopPropagation();
                      if (onPlayArtistMix) {
                        onPlayArtistMix(mix, 0);
                      } else if (mix.tracks.length > 0) {
                        onPlaySearchResult(mix.tracks[0], mix.tracks);
                      }
                    }}
                    className="absolute right-2.5 bottom-12 z-20 w-10 h-10 rounded-full flex items-center justify-center shadow-xl opacity-0 translate-y-2 group-hover:opacity-100 group-hover:translate-y-0 transition-all cursor-pointer hover:scale-105 active:scale-95"
                    style={{
                      backgroundColor: accentColor,
                      color: getContrastTextColor(accentColor),
                    }}
                    title={pickLang(language, {
                      vi: `Phát ${mix.title}`,
                      en: `Play ${mix.title}`,
                      ja: `${mix.title} を再生`,
                      zh: `播放 ${mix.title}`,
                      ko: `${mix.title} 재생`,
                    })}
                  >
                    <Play className="w-4 h-4 fill-current ml-0.5" />
                  </button>
                </div>

                {/* Below Poster: Top Artists Caption & Mix Vibe */}
                <p className="mt-2 px-0.5 text-xs text-zinc-400 line-clamp-2 leading-snug">
                  {mix.artistsCaption}
                </p>
                <p className="px-0.5 text-[11px] text-zinc-500 font-mono mt-0.5 truncate">
                  {mix.subtitle} • {mix.track_count} {pickLang(language, {
                    vi: 'bài',
                    en: 'tracks',
                    ja: '曲',
                    zh: '首',
                    ko: '곡',
                  })}
                </p>
              </div>
            );
            })}
          </div>
        </div>
      </div>
    );
  };

  const chartsGroup = pickLang(language, {
    vi: 'Bảng xếp hạng & Xu hướng',
    en: 'Charts & Trends',
    ja: 'チャート＆トレンド',
    zh: '排行榜与热门趋势',
    ko: '차트 & 트렌드',
  });
  const moodsGroup = pickLang(language, {
    vi: 'Tâm trạng & Tập trung',
    en: 'Moods & Focus',
    ja: 'ムード＆集中',
    zh: '心情与专注',
    ko: '무드 & 집중',
  });
  const genresGroup = pickLang(language, {
    vi: 'Thể loại âm nhạc',
    en: 'Genres & Styles',
    ja: 'ジャンル＆スタイル',
    zh: '音乐流派与风格',
    ko: '장르 & 스타일',
  });
  const platformsGroup = pickLang(language, {
    vi: 'Nền tảng âm nhạc',
    en: 'Streaming Platforms',
    ja: '音楽プラットフォーム',
    zh: '流媒体平台',
    ko: '스트리밍 플랫폼',
  });

  const categories: CategoryFilter[] = [
    // Phổ biến & Bảng xếp hạng
    { id: 'all', label: getTranslation(language, 'trending.tagAll') || 'Tất cả Top Hits', icon: '🔥', group: chartsGroup },
    { id: 'usuk', label: getTranslation(language, 'trending.tagUsuk') || 'Billboard Hot 100', icon: '🇺🇸', group: chartsGroup },
    { id: 'vpop', label: getTranslation(language, 'trending.tagVpop') || 'V-Pop Thịnh Hành', icon: '🇻🇳', group: chartsGroup },
    { id: 'kpop', label: getTranslation(language, 'trending.tagKpop') || 'K-Pop Viral Hits', icon: '🇰🇷', group: chartsGroup },
    { id: 'jpop', label: getTranslation(language, 'trending.tagJpop') || 'J-Pop & Anime', icon: '🇯🇵', group: chartsGroup },

    // Tâm trạng & Không gian nghe nhạc
    { id: 'lofi', label: getTranslation(language, 'trending.tagLofi') || 'Lo-Fi Chillout & Study', icon: '☕', group: moodsGroup },
    { id: 'cortisol', label: pickLang(language, { vi: 'Low Cortisol & Thư giãn', en: 'Low Cortisol & Relax', ja: 'リラックス＆癒し', zh: '低压力与舒缓放松', ko: '릴랙스 & 힐링' }), icon: '🌿', group: moodsGroup },
    { id: 'working', label: pickLang(language, { vi: 'Deep Focus & Coding', en: 'Deep Focus & Coding', ja: '集中＆コーディング', zh: '深度专注与编程', ko: '딥 포커스 & 코딩' }), icon: '💻', group: moodsGroup },
    { id: 'lockin', label: pickLang(language, { vi: 'Lock In & Tập trung cao độ', en: 'Lock In & Grind', ja: '没頭＆ハイフォーカス', zh: '高能进入专注状态', ko: '몰입 & 집중 모드' }), icon: '🎯', group: moodsGroup },
    { id: 'gym', label: pickLang(language, { vi: 'Gym & Tập luyện năng lượng', en: 'Gym & Beast Mode', ja: 'ジム＆ワークアウト', zh: '健身与高能训练', ko: '헬스 & 워크아웃' }), icon: '🏋️', group: moodsGroup },
    { id: 'nightdrive', label: pickLang(language, { vi: 'Late Night Drive', en: 'Late Night Drive', ja: '深夜ドライブ', zh: '深夜驾驶律动', ko: '심야 드라이브' }), icon: '🌃', group: moodsGroup },

    // Thể loại âm nhạc đa dạng
    { id: 'edm', label: getTranslation(language, 'trending.tagEdm') || 'EDM & Cyber Bass', icon: '⚡', group: genresGroup },
    { id: 'hiphop', label: getTranslation(language, 'trending.tagHiphop') || 'Hip-Hop & Trap', icon: '🎤', group: genresGroup },
    { id: 'rock', label: getTranslation(language, 'trending.tagRock') || 'Rock & Alternative', icon: '🎸', group: genresGroup },
    { id: 'rnb', label: 'R&B & Neo-Soul', icon: '🎷', group: genresGroup },
    { id: 'jazz', label: pickLang(language, { vi: 'Coffee Jazz & Relax', en: 'Coffee Jazz & Relax', ja: 'コーヒージャズ＆チル', zh: '咖啡馆爵士与舒缓', ko: '커피 재즈 & 릴랙스' }), icon: '🎺', group: genresGroup },
    { id: 'classical', label: pickLang(language, { vi: 'Cổ điển & Piano êm dịu', en: 'Classical & Piano', ja: 'クラシック＆ピアノ', zh: '古典与轻柔钢琴', ko: '클래식 & 피아노' }), icon: '🎹', group: genresGroup },
    { id: 'phonk', label: 'Drift Phonk & Bass', icon: '🏎️', group: genresGroup },
    { id: 'acoustic', label: getTranslation(language, 'trending.tagAcoustic') || 'Acoustic & Indie Folk', icon: '🌱', group: genresGroup },

    // Nguồn trực tuyến
    { id: 'soundcloud', label: getTranslation(language, 'trending.tagSoundcloud') || 'Top SoundCloud Remix', icon: '☁️', group: platformsGroup },
    { id: 'audius', label: getTranslation(language, 'trending.tagAudius') || 'Audius Charts', icon: '🟣', group: platformsGroup },
  ];

  const currentCategory = categories.find(c => c.id === activeCategory);
  const currentCategoryLabel = currentCategory ? currentCategory.label : 'Top Hits';

  return (
    <div data-tour="home-smartdj" className="spytify-home-cv flex-1 w-full pb-0 space-y-7 select-none">
      {/* ─── HOME & SMART DJ HEADER (UNIFIED) ───────────────────────────────── */}
      <div className="flex items-center justify-between pb-1">
        <div>
          <div className="flex items-center gap-2 mb-1">
            <span 
              className="text-[11px] font-medium font-mono px-2.5 py-0.5 rounded-full border flex items-center gap-1.5"
              style={{
                color: accentColor,
                backgroundColor: `${accentColor}15`,
                borderColor: `${accentColor}30`,
              }}
            >
              <AudioLines className="w-3.5 h-3.5" />
              <span>{pickLang(language, {
                vi: 'Trang chủ & Smart DJ',
                en: 'Home & Smart DJ',
                ja: 'ホーム＆スマートDJ',
                zh: '主页与 Smart DJ',
                ko: '홈 & 스마트 DJ',
              })}</span>
            </span>
            {currentUser?.username && (
              <span className="text-[11px] text-zinc-400 font-mono">
                {getTranslation(language, 'home.curatedFor')} <strong className="text-white">@{currentUser.username}</strong>
              </span>
            )}
          </div>
          <h1 className="text-xl sm:text-2xl font-bold text-white tracking-tight">
            {pickLang(language, {
              vi: 'Khám phá âm nhạc cùng Smart DJ',
              en: 'Discover Music & Smart DJ',
              ja: '音楽とスマートDJを見つけよう',
              zh: '与 Smart DJ 一起发现音乐',
              ko: 'Smart DJ와 함께 음악 발견하기',
            })}
          </h1>
        </div>
      </div>

      {/* ─── HERO SHOWCASE BILLBOARD: ĐỒNG BỘ DESIGN ARTIST MIX POSTER ──── */}
      {heroArtists.length > 0 && (
        <div
          data-keep-dark="true"
          className="relative w-full h-[212px] sm:h-[268px] md:h-[296px] rounded-2xl sm:rounded-3xl overflow-hidden border border-white/[0.08] bg-[#07070a]/80 backdrop-blur-2xl shadow-[0_20px_50px_rgba(0,0,0,0.65)] group select-none"
          onMouseEnter={() => setIsHeroPaused(true)}
          onMouseLeave={() => setIsHeroPaused(false)}
        >
          {heroArtists.map((artist, idx) => {
            const isActive = idx === (heroIndex % heroArtists.length);
            const isLoadingThis = loadingArtistMix && loadingArtistName === artist.artist;
            const cardPaletteHex = RADIO_CARD_PALETTES[idx % RADIO_CARD_PALETTES.length];

            return (
              <div
                key={artist.artist + idx}
                className={`absolute inset-0 flex items-center justify-between p-3.5 sm:p-7 md:p-8 transition-opacity duration-500 ease-out will-change-[opacity] ${
                  isActive ? 'opacity-100 z-10 pointer-events-auto' : 'opacity-0 z-0 pointer-events-none'
                }`}
              >
                {/* Synchronized Smoky Obsidian Editorial Backdrop */}
                <div className="absolute inset-0 overflow-hidden pointer-events-none">
                  <img
                    src={artist.avatar}
                    alt=""
                    aria-hidden="true"
                    referrerPolicy="no-referrer"
                    className={`w-full h-full object-cover saturate-125 blur-3xl pointer-events-none transition-all duration-1000 ease-in-out ${
                      isActive ? 'opacity-20 scale-125' : 'opacity-0 scale-105'
                    }`}
                  />
                  <div className="absolute inset-0 bg-gradient-to-r from-[#050508]/95 via-[#07070a]/88 to-[#09090f]/78" />
                  <div className="absolute inset-0 bg-gradient-to-b from-white/[0.03] via-transparent to-[#050508]/90" />
                  <div
                    className="absolute inset-0"
                    style={{
                      background: `radial-gradient(circle at 84% 50%, ${cardPaletteHex}18 0%, transparent 48%)`,
                    }}
                  />
                </div>

                {/* Left Column: SPY MIX Editorial Metadata & Actions */}
                <div
                  className={`relative z-10 flex-1 min-w-0 pr-3 sm:pr-6 flex flex-col justify-center space-y-1.5 sm:space-y-3.5 transition-all duration-700 ease-out ${
                    isActive ? 'opacity-100 translate-x-0' : 'opacity-0 -translate-x-3'
                  }`}
                >
                  <div className="flex items-center gap-1.5 sm:gap-2 flex-wrap">
                    <span
                      className="text-[9px] sm:text-[11px] font-black uppercase tracking-[0.12em] px-2.5 py-0.5 sm:px-3 sm:py-1 rounded-full flex items-center gap-1.5 shadow-sm bg-white/[0.08] backdrop-blur-md border border-white/[0.12] text-white/95"
                    >
                      <SpyJamIcon className="w-3 h-3 sm:w-3.5 sm:h-3.5" style={{ backgroundColor: cardPaletteHex }} />
                      <span>{pickLang(language, {
                        vi: 'ARTIST MIX • Nghệ sĩ hay nghe',
                        en: 'ARTIST MIX • Top Artist',
                        ja: 'ARTIST MIX • よく聴くアーティスト',
                        zh: 'ARTIST MIX • 常听艺人',
                        ko: 'ARTIST MIX • 인기 아티스트',
                      })}</span>
                    </span>
                    <span className="text-[9px] sm:text-xs font-mono font-bold px-2 py-0.5 rounded-full bg-white/[0.06] text-zinc-300 border border-white/[0.1]">
                      #{idx + 1}
                    </span>
                  </div>

                  <div className="min-w-0 w-full">
                    <h2
                      title={artist.artist}
                      className="text-xl sm:text-4xl md:text-5xl font-black text-white tracking-tight leading-[1.24] pt-0.5 pb-1.5 -mb-1 drop-shadow-xl truncate"
                    >
                      {artist.artist}
                    </h2>
                    <div className="flex flex-col items-start sm:flex-row sm:items-center gap-0.5 sm:gap-3 mt-0.5 sm:mt-1.5 text-[11px] sm:text-sm text-zinc-200 font-medium min-w-0">
                      <span className="flex items-center gap-1 sm:gap-1.5 text-zinc-200 shrink-0 whitespace-nowrap">
                        <Headphones className="w-3 h-3 sm:w-3.5 sm:h-3.5 text-zinc-300 shrink-0" />
                        <strong className="text-white">{artist.count}</strong>{' '}
                        {pickLang(language, {
                          vi: 'lượt nghe gần đây',
                          en: 'recent plays',
                          ja: '回の最近の再生',
                          zh: '次近期播放',
                          ko: '회 최근 재생',
                        })}
                      </span>
                      {artist.topTrackTitle && (
                        <>
                          <span className="hidden sm:inline text-white/35 shrink-0">•</span>
                          <span
                            title={artist.topTrackTitle}
                            className="text-zinc-300/85 italic w-full sm:w-auto sm:flex-1 min-w-0 truncate leading-normal py-0.5"
                          >
                            {artist.topTrackTitle}
                          </span>
                        </>
                      )}
                    </div>
                  </div>

                  <div className="flex items-center gap-2 sm:gap-3 pt-1">
                    <button
                      type="button"
                      onClick={() => handlePlayArtistMixDirect(artist, cardPaletteHex)}
                      className="px-4 py-2 sm:px-5 sm:py-2.5 rounded-full font-extrabold text-xs sm:text-sm shadow-xl flex items-center gap-1.5 sm:gap-2 transition-all hover:scale-105 active:scale-95 cursor-pointer"
                      style={{
                        backgroundColor: accentColor,
                        color: getContrastTextColor(accentColor),
                      }}
                    >
                      {isLoadingThis ? (
                        <Loader2 className="w-3.5 h-3.5 sm:w-4 sm:h-4 animate-spin" />
                      ) : (
                        <Play className="w-3.5 h-3.5 sm:w-4 sm:h-4 fill-current ml-0.5" />
                      )}
                      <span>{pickLang(language, {
                        vi: 'Phát Album Mix',
                        en: 'Play Artist Mix',
                        ja: 'ミックスを再生',
                        zh: '播放艺人混音',
                        ko: '아티스트 믹스 재생',
                      })}</span>
                    </button>

                    <button
                      type="button"
                      onClick={() => handleOpenArtistMix(artist, cardPaletteHex)}
                      className="hidden sm:inline-flex items-center gap-1.5 px-4 py-2.5 rounded-full text-xs sm:text-sm font-semibold text-white/90 hover:text-white bg-white/[0.06] hover:bg-white/[0.12] border border-white/[0.12] backdrop-blur-md transition-all cursor-pointer"
                    >
                      <span>{pickLang(language, {
                        vi: 'Xem Mix',
                        en: 'View Mix',
                        ja: 'ミックスを見る',
                        zh: '查看混音',
                        ko: '믹스 보기',
                      })}</span>
                    </button>
                  </div>
                </div>

                {/* Right Column: Hero-Scale Square Artist Mix Poster Card + Synced Dots */}
                <div
                  className={`relative z-10 flex flex-col items-center justify-center flex-shrink-0 pr-0.5 sm:pr-2 gap-2 transition-all duration-700 ease-out ${
                    isActive ? 'opacity-100 scale-100' : 'opacity-0 scale-95'
                  }`}
                >
                  <div
                    data-keep-dark="true"
                    onClick={() => handleOpenArtistMix(artist, cardPaletteHex)}
                    className="relative w-24 h-24 sm:w-44 sm:h-44 md:w-[196px] md:h-[196px] rounded-xl sm:rounded-2xl overflow-hidden shadow-[0_18px_42px_rgba(0,0,0,0.65)] ring-1 ring-white/15 bg-[#141414] group/card cursor-pointer"
                  >
                    <img
                      src={artist.avatar}
                      alt={artist.artist}
                      referrerPolicy="no-referrer"
                      onError={(e) => {
                        const target = e.currentTarget as HTMLImageElement;
                        target.onerror = null;
                        target.src = getOrResolveArtistAvatar(artist.artist);
                      }}
                      className="w-full h-full object-cover group-hover/card:scale-105 transition-transform duration-300"
                    />
                    <div className="absolute inset-0 bg-gradient-to-t from-black/55 via-transparent to-black/15 pointer-events-none" />

                    {/* Top-Left Colored Spytify Logo Badge */}
                    <span
                      className="absolute top-2 left-2 sm:top-2.5 sm:left-2.5 z-10 w-5 h-5 sm:w-6 sm:h-6 rounded-full flex items-center justify-center shadow-md"
                      style={{ backgroundColor: cardPaletteHex, color: '#0b0b10' }}
                    >
                      <SpyJamIcon className="w-3 h-3 sm:w-3.5 sm:h-3.5" style={{ backgroundColor: '#0b0b10' }} />
                    </span>

                    {/* Bottom Split Colored Title Ribbon */}
                    <div className="absolute inset-x-0 bottom-2 sm:bottom-3 z-10 flex items-stretch gap-1 sm:gap-1.5">
                      <span className="w-1.5 sm:w-2 shrink-0" style={{ backgroundColor: cardPaletteHex }} />
                      <div
                        className="flex-1 min-w-0 px-2 sm:px-2.5 py-0.5 sm:py-1 shadow-md"
                        style={{ backgroundColor: cardPaletteHex, color: '#0b0b10' }}
                      >
                        <p className="text-[10px] sm:text-xs md:text-sm font-black tracking-tight leading-tight truncate">
                          {artist.artist} Mix
                        </p>
                      </div>
                    </div>
                  </div>

                  {/* Centered Mini Dots Indicators synced with active card pastel palette */}
                  {heroArtists.length > 1 && (
                    <div className="flex items-center justify-center gap-1 sm:gap-1.5 bg-[#07070a]/80 backdrop-blur-xl px-2 sm:px-2.5 py-0.5 sm:py-1 rounded-full border border-white/[0.1] shadow-lg">
                      {heroArtists.slice(0, 10).map((_, i) => {
                        const isDotActive = i === (heroIndex % heroArtists.length);
                        return (
                          <button
                            key={i}
                            type="button"
                            onClick={(e) => {
                              e.stopPropagation();
                              setHeroIndex(i);
                            }}
                            className={`h-1.5 rounded-full transition-all cursor-pointer ${
                              isDotActive ? 'w-3.5 sm:w-5' : 'w-1 sm:w-1.5 bg-white/30 hover:bg-white/60'
                            }`}
                            style={{
                              backgroundColor: isDotActive ? cardPaletteHex : undefined,
                            }}
                            title={`Artist #${i + 1}`}
                          />
                        );
                      })}
                    </div>
                  )}
                </div>

                {/* Subtle Obsidian Hairline Accent Bottom Strip */}
                <div
                  className="absolute inset-x-0 bottom-0 h-px pointer-events-none z-20"
                  style={{
                    background: `linear-gradient(90deg, transparent 0%, ${cardPaletteHex}55 50%, transparent 100%)`,
                  }}
                />
              </div>
            );
          })}
        </div>
      )}

      {/* ─── VÙNG 1: NGHỆ SĨ BẠN HAY NGHE (ĐƠN NGHỆ SĨ) ───────────────────── */}
      {recentArtists.length > 0 && (
        <div className="space-y-3.5">
          <div className="flex items-center justify-between pb-1">
            <div className="flex items-center gap-2">
              <Headphones className="w-4 h-4" style={{ color: accentColor }} />
              <h2 className="text-sm font-bold text-white tracking-wide">
                {getTranslation(language, 'home.recentArtists')}
              </h2>
            </div>
            <span className="text-xs text-[#777] font-mono">
              {currentUser?.username ? `@${currentUser.username}` : getTranslation(language, 'home.tasteRecommendations')}
            </span>
          </div>

          <div className="relative group/shelf">
            {renderHoverShelfArrows()}
            <div
              ref={soloArtistsScrollRef}
              className="spytify-shelf-track spytify-cv-section spytify-wheel-x flex items-stretch gap-3.5 overflow-x-auto hover-scrollbar py-1"
            >
            {recentArtists.map((artistItem, idx) => {
              const isLoadingThis = loadingArtistMix && loadingArtistName === artistItem.artist;
              const isSelected = idx === (heroIndex % recentArtists.length);
              const cardAccentHex = RADIO_CARD_PALETTES[idx % RADIO_CARD_PALETTES.length];
              const previewSongs = artistTrackPreviews.get(artistItem.artist.trim().toLowerCase()) || [];
              const mixDescription =
                previewSongs.length > 0
                  ? `${previewSongs.join(', ')}${
                      previewSongs.length >= 2
                        ? pickLang(language, {
                            vi: ' và nhiều hơn',
                            en: ' and more',
                            ja: ' ほか',
                            zh: ' 等更多',
                            ko: ' 외 다수',
                          })
                        : ''
                    }`
                  : artistItem.count > 0
                    ? pickLang(language, {
                        vi: `Tuyển tập hay nhất của ${artistItem.artist} • ${artistItem.count} lượt nghe`,
                        en: `Best of ${artistItem.artist} • ${artistItem.count} plays`,
                        ja: `${artistItem.artist} のベスト • ${artistItem.count} 回再生`,
                        zh: `${artistItem.artist} 精选 • ${artistItem.count} 次播放`,
                        ko: `${artistItem.artist} 베스트 • ${artistItem.count} 회 재생`,
                      })
                    : pickLang(language, {
                        vi: `Tuyển tập nhạc chọn lọc của ${artistItem.artist}`,
                        en: `Curated mix featuring ${artistItem.artist}`,
                        ja: `${artistItem.artist} の厳選ミックス`,
                        zh: `${artistItem.artist} 精选合辑`,
                        ko: `${artistItem.artist} 맞춤 믹스`,
                      });
              return (
                <div
                  key={`solo-${artistItem.artist}-${idx}`}
                  onClick={() => {
                    setHeroIndex(idx);
                    handleOpenArtistMix(artistItem, cardAccentHex);
                  }}
                  className={`group w-[172px] sm:w-[186px] md:w-[196px] flex-shrink-0 p-2.5 rounded-2xl transition-all duration-200 hover:-translate-y-0.5 flex flex-col cursor-pointer ${
                    isSelected
                      ? 'bg-white/[0.06]'
                      : 'bg-transparent hover:bg-white/[0.06]'
                  }`}
                >
                  <div
                    data-keep-dark="true"
                    className="relative w-full aspect-square rounded-xl overflow-hidden shadow-lg ring-1 ring-white/10 bg-[#141414]"
                  >
                    <img
                      src={optimizeThumbnailUrl(artistItem.avatar, undefined, 'card')}
                      alt={artistItem.artist}
                      loading="lazy"
                      decoding="async"
                      referrerPolicy="no-referrer"
                      onLoad={applyCoverAutoZoom}
                      onError={(e) => {
                        const target = e.currentTarget as HTMLImageElement;
                        target.onerror = null;
                        target.src = getOrResolveArtistAvatar(artistItem.artist);
                      }}
                      className="w-full h-full object-cover group-hover:scale-105 transition-transform duration-300"
                    />
                    <div className="absolute inset-0 bg-gradient-to-t from-black/50 via-transparent to-black/15 pointer-events-none" />

                    {/* Top-Left Colored Spytify Logo Badge */}
                    <span
                      className="absolute top-2.5 left-2.5 z-10 w-5 h-5 sm:w-6 sm:h-6 rounded-full flex items-center justify-center shadow-md"
                      style={{ backgroundColor: cardAccentHex, color: '#0b0b10' }}
                    >
                      <SpyJamIcon className="w-3 h-3 sm:w-3.5 sm:h-3.5" style={{ backgroundColor: '#0b0b10' }} />
                    </span>

                    {/* Bottom Split Colored Title Ribbon */}
                    <div className="absolute inset-x-0 bottom-2.5 z-10 flex items-stretch gap-1.5">
                      <span className="w-1.5 shrink-0" style={{ backgroundColor: cardAccentHex }} />
                      <div
                        className="flex-1 min-w-0 px-2 py-1 shadow-md"
                        style={{ backgroundColor: cardAccentHex, color: '#0b0b10' }}
                      >
                        <p className="text-xs sm:text-[13px] font-black tracking-tight leading-tight truncate">
                          {artistItem.artist} Mix
                        </p>
                      </div>
                    </div>

                    <button
                      type="button"
                      onClick={(e) => {
                        e.stopPropagation();
                        handlePlayArtistMixDirect(artistItem, cardAccentHex);
                      }}
                      className="absolute right-2 bottom-11 z-20 w-9 h-9 rounded-full flex items-center justify-center shadow-[0_8px_20px_rgba(0,0,0,0.6)] opacity-0 translate-y-1.5 group-hover:opacity-100 group-hover:translate-y-0 transition-all cursor-pointer hover:scale-105 active:scale-95"
                      style={{
                        backgroundColor: accentColor,
                        color: getContrastTextColor(accentColor),
                      }}
                      title={getTranslation(language, 'home.playAllMix')}
                    >
                      {isLoadingThis ? (
                        <Loader2 className="w-3.5 h-3.5 animate-spin" />
                      ) : (
                        <Play className="w-3.5 h-3.5 fill-current ml-0.5" />
                      )}
                    </button>
                  </div>
                  <p
                    className="mt-2.5 px-0.5 text-[11.5px] leading-snug text-zinc-400 line-clamp-2 group-hover:text-zinc-300 transition-colors"
                    title={mixDescription}
                  >
                    {mixDescription}
                  </p>
                </div>
              );
            })}
            </div>
          </div>
        </div>
      )}

      {/* ─── VÙNG 2: YOUR TOP MIX (MIX CHUNG NHIỀU NGHỆ SĨ) ───────────────── */}
      {recentArtists.length > 0 && (
        <div className="space-y-3.5">
          <div className="flex items-center justify-between pb-1">
            <div className="flex items-center gap-2">
              <Radio className="w-4 h-4" style={{ color: accentColor }} />
              <h2 className="text-base sm:text-lg font-black text-white tracking-tight">
                Your top mix
              </h2>
            </div>
            <span className="text-xs text-[#777] font-mono">
              {pickLang(language, {
                vi: 'Mix kết hợp nhiều nghệ sĩ',
                en: 'Multi-artist blended mixes',
                ja: '複数アーティストミックス',
                zh: '多位艺人融合混音',
                ko: '다중 아티스트 블렌드 믹스',
              })}
            </span>
          </div>

          <div className="relative group/shelf">
            {renderHoverShelfArrows()}
            <div
              ref={recentArtistsScrollRef}
              className="spytify-shelf-track spytify-cv-section spytify-wheel-x flex items-stretch gap-3 overflow-x-auto hover-scrollbar py-1"
            >
            {recentArtists.map((artistItem, idx) => {
              const isLoadingThis = loadingArtistMix && loadingArtistName === artistItem.artist;
              const bgHex = RADIO_CARD_PALETTES[idx % RADIO_CARD_PALETTES.length];
              const otherArtists = recentArtists.filter((_, i) => i !== idx);
              const companionPool = otherArtists.length > 0 ? otherArtists : recentArtists;
              const companionLeft = companionPool[idx % companionPool.length] || artistItem;
              const companionRight = companionPool[(idx + 1) % companionPool.length] || artistItem;
              const companionThird = companionPool[(idx + 2) % companionPool.length];
              const cardCompanions = [companionLeft, companionRight];
              const withNames = [companionLeft.artist, companionRight.artist, companionThird?.artist]
                .filter((name, i, arr) => Boolean(name) && name !== artistItem.artist && arr.indexOf(name) === i)
                .slice(0, 3)
                .join(', ');

              return (
                <div
                  key={artistItem.artist + idx}
                  onClick={() => handleOpenCombinedArtistMix(artistItem, cardCompanions, bgHex)}
                  className="group w-[164px] sm:w-[178px] md:w-[190px] flex-shrink-0 p-2 rounded-2xl bg-transparent hover:bg-white/[0.06] border border-transparent transition-all flex flex-col cursor-pointer relative"
                >
                  {/* Spotify Popular Radio Artwork Canvas */}
                  <div
                    data-keep-dark="true"
                    style={{ backgroundColor: bgHex, color: '#0d0d12' }}
                    className="relative w-full aspect-square rounded-xl overflow-hidden p-3 flex flex-col justify-between shadow-md"
                  >
                    {/* Top Row: Brand Pill + RADIO Label */}
                    <div className="relative z-10 flex items-center justify-between gap-2">
                      <span
                        className="w-5 h-5 rounded-full flex items-center justify-center shadow-sm"
                        style={{ backgroundColor: '#0d0d12', color: '#ffffff' }}
                      >
                        <SpyJamIcon className="w-3.5 h-3.5" style={{ backgroundColor: '#ffffff' }} />
                      </span>
                      <span
                        className="text-[10px] font-black tracking-[0.14em] uppercase"
                        style={{ color: '#0d0d12' }}
                      >
                        SPY MIX
                      </span>
                    </div>

                    {/* Center 3-Circle Overlapping Artist Portraits */}
                    <div className="relative flex-1 flex items-center justify-center my-1">
                      <div className="absolute -left-5 w-[50%] aspect-square rounded-full overflow-hidden shadow-md ring-2 ring-black/15 brightness-90">
                        <img
                          src={companionLeft.avatar}
                          alt={companionLeft.artist}
                          referrerPolicy="no-referrer"
                          onError={(e) => {
                            const target = e.currentTarget as HTMLImageElement;
                            target.onerror = null;
                            target.src = getOrResolveArtistAvatar(companionLeft.artist);
                          }}
                          className="w-full h-full object-cover"
                        />
                      </div>

                      <div className="absolute -right-5 w-[50%] aspect-square rounded-full overflow-hidden shadow-md ring-2 ring-black/15 brightness-90">
                        <img
                          src={companionRight.avatar}
                          alt={companionRight.artist}
                          referrerPolicy="no-referrer"
                          onError={(e) => {
                            const target = e.currentTarget as HTMLImageElement;
                            target.onerror = null;
                            target.src = getOrResolveArtistAvatar(companionRight.artist);
                          }}
                          className="w-full h-full object-cover"
                        />
                      </div>

                      <div className="relative z-10 w-[62%] aspect-square rounded-full overflow-hidden shadow-[0_8px_22px_rgba(0,0,0,0.42)] ring-2 ring-black/20 group-hover:scale-105 transition-transform duration-300">
                        <img
                          src={artistItem.avatar}
                          alt={artistItem.artist}
                          referrerPolicy="no-referrer"
                          onError={(e) => {
                            const target = e.currentTarget as HTMLImageElement;
                            target.onerror = null;
                            target.src = getOrResolveArtistAvatar(artistItem.artist);
                          }}
                          className="w-full h-full object-cover"
                        />
                      </div>
                    </div>

                    {/* Bottom Row: Bold Mix Title Strip */}
                    <div className="relative z-10 flex items-end justify-between gap-2">
                      <p
                        className="text-[13px] sm:text-sm font-black tracking-tight leading-tight truncate px-2 py-0.5 rounded-r-md border-l-4"
                        style={{
                          backgroundColor: 'rgba(13, 13, 18, 0.86)',
                          borderLeftColor: '#ffffff',
                          color: '#ffffff',
                        }}
                        title={`${artistItem.artist} Mix`}
                      >
                        {artistItem.artist} Mix
                      </p>
                    </div>

                    <button
                      type="button"
                      onClick={(e) => {
                        e.stopPropagation();
                        handlePlayCombinedArtistMixDirect(artistItem, cardCompanions, bgHex);
                      }}
                      className="absolute right-2.5 bottom-2.5 z-20 w-10 h-10 rounded-full flex items-center justify-center shadow-xl opacity-0 translate-y-2 group-hover:opacity-100 group-hover:translate-y-0 transition-all cursor-pointer hover:scale-105 active:scale-95"
                      style={{
                        backgroundColor: accentColor,
                        color: getContrastTextColor(accentColor),
                      }}
                      title={getTranslation(language, 'home.playAllMix')}
                    >
                      {isLoadingThis ? (
                        <Loader2 className="w-4 h-4 animate-spin" />
                      ) : (
                        <Play className="w-4 h-4 fill-current ml-0.5" />
                      )}
                    </button>
                  </div>

                  {/* Below Canvas: Multi-Artist Caption */}
                  <p className="mt-2 px-0.5 text-xs text-zinc-400 line-clamp-2 leading-snug">
                    {withNames
                      ? pickLang(language, {
                          vi: `${artistItem.artist}, ${withNames} và hơn thế nữa`,
                          en: `${artistItem.artist}, ${withNames} and more`,
                          ja: `${artistItem.artist}、${withNames} ほか`,
                          zh: `${artistItem.artist}、${withNames} 等更多`,
                          ko: `${artistItem.artist}, ${withNames} 외 다수`,
                        })
                      : artistItem.topTrackTitle || pickLang(language, {
                          vi: 'Mix kết hợp nhiều nghệ sĩ',
                          en: 'Multi-artist mix',
                          ja: 'マルチアーティストミックス',
                          zh: '多位艺人混音',
                          ko: '멀티 아티스트 믹스',
                        })}
                  </p>
                </div>
              );
            })}
            </div>
          </div>
        </div>
      )}

      {/* ─── REDESIGNED TRENDING TOP 10 SHOWCASE ─────────────────────────── */}
      <div className="space-y-4 pt-1">
        {/* Section Header */}
        <div className="flex flex-col sm:flex-row sm:items-center justify-between pb-1 gap-2.5">
          <div className="flex items-center gap-2.5 flex-wrap">
            <div 
              className="w-7 h-7 rounded-lg flex items-center justify-center shadow-md shrink-0"
              style={{
                backgroundColor: `${accentColor}20`,
                color: accentColor,
              }}
            >
              <TrendingUp className="w-4 h-4" />
            </div>
            <div className="flex items-center gap-2">
              <h2 className="text-sm font-bold text-white tracking-wide">
                {getTranslation(language, 'trending.title')}
              </h2>
            </div>

            {/* ─── GENRE / CATEGORY SELECTOR DROPDOWN ─── */}
            <div className="relative" ref={categoryDropdownRef}>
              <button
                type="button"
                onClick={() => setIsCategoryMenuOpen(!isCategoryMenuOpen)}
                className="flex items-center gap-2 px-3 py-1.5 rounded-xl bg-zinc-900/90 hover:bg-zinc-800 text-white border border-white/10 text-xs font-semibold cursor-pointer transition-all shadow-sm hover:border-white/25 active:scale-95"
                title={pickLang(language, {
                  vi: 'Bấm để đổi thể loại',
                  en: 'Click to select genre',
                  ja: 'クリックしてジャンルを選択',
                  zh: '点击切换分类风格',
                  ko: '클릭하여 장르 선택',
                })}
              >
                <Music className="w-3.5 h-3.5 text-zinc-400" />
                <span className="max-w-[140px] sm:max-w-[180px] truncate">
                  {currentCategoryLabel}
                </span>
                <ChevronDown className={`w-3.5 h-3.5 text-zinc-400 transition-transform duration-200 ${isCategoryMenuOpen ? 'rotate-180' : ''}`} />
              </button>

              {/* DROPDOWN MENU */}
              {isCategoryMenuOpen && (
                <div className="absolute left-0 mt-2 w-72 max-h-96 overflow-y-auto py-1.5 rounded-2xl bg-[#0c0c12]/95 backdrop-blur-xl border border-white/15 shadow-2xl z-50 hover-scrollbar animate-in fade-in zoom-in-95 duration-150">
                  <div className="px-3 py-1.5 text-[10px] font-mono font-bold uppercase tracking-wider text-zinc-400 border-b border-white/5 flex items-center justify-between">
                    <span>{pickLang(language, {
                      vi: 'Chọn thể loại Top 10',
                      en: 'Select Top 10 Genre',
                      ja: 'Top 10 ジャンルを選択',
                      zh: '选择 Top 10 分类',
                      ko: 'Top 10 장르 선택',
                    })}</span>
                    <button
                      type="button"
                      onClick={(e) => {
                        e.stopPropagation();
                        fetchTrending(activeCategory, true);
                      }}
                      disabled={loading}
                      title={pickLang(language, {
                        vi: 'Làm mới danh sách',
                        en: 'Refresh',
                        ja: '更新',
                        zh: '刷新列表',
                        ko: '새로고침',
                      })}
                      className="p-1 text-zinc-400 hover:text-white transition-colors cursor-pointer"
                    >
                      <RefreshCw className={`w-3 h-3 ${loading ? 'animate-spin' : ''}`} />
                    </button>
                  </div>

                  <div className="p-1 space-y-0.5">
                    {categories.map((cat, idx) => {
                      const isSel = activeCategory === cat.id;
                      const prevCat = categories[idx - 1];
                      const showGroupHeader = !prevCat || prevCat.group !== cat.group;

                      return (
                        <React.Fragment key={cat.id}>
                          {showGroupHeader && cat.group && (
                            <div className="pt-2 pb-1 px-3 text-[10px] font-mono font-bold uppercase tracking-wider text-zinc-500 border-t border-white/5 first:border-t-0 first:pt-1">
                              {cat.group}
                            </div>
                          )}
                          <button
                            type="button"
                            onClick={() => {
                              setActiveCategory(cat.id);
                              setIsCategoryMenuOpen(false);
                            }}
                            className={`w-full text-left px-3 py-2 rounded-xl text-xs flex items-center justify-between gap-2 transition-colors cursor-pointer ${
                              isSel
                                ? 'bg-white text-zinc-950 font-bold shadow-sm'
                                : 'text-zinc-300 hover:text-white hover:bg-white/10'
                            }`}
                          >
                            <div className="flex items-center gap-2.5 truncate">
                              {cat.icon && <span className="text-sm shrink-0">{cat.icon}</span>}
                              <span className="truncate">{cat.label}</span>
                            </div>
                            {isSel && <Check className="w-3.5 h-3.5 shrink-0 stroke-[2.5]" />}
                          </button>
                        </React.Fragment>
                      );
                    })}
                  </div>
                </div>
              )}
            </div>
          </div>
        </div>

        {/* Horizontal Top 10 Shelf */}
        {loading ? (
          <div className="flex items-stretch gap-3.5 overflow-x-auto hover-scrollbar py-1">
            {Array.from({ length: 6 }).map((_, i) => (
              <div key={i} className="w-[164px] sm:w-[178px] md:w-[190px] flex-shrink-0 p-2 rounded-2xl bg-[#09090d] border border-white/[0.06] animate-pulse">
                <div className="aspect-square w-full rounded-xl bg-white/10 mb-2.5" />
                <div className="w-3/4 h-3.5 bg-white/10 rounded mb-1.5" />
                <div className="w-1/2 h-3 bg-white/5 rounded" />
              </div>
            ))}
          </div>
        ) : top10.length === 0 ? null : (
          <div className="relative group/shelf">
            {renderHoverShelfArrows()}
            <div
              ref={top10ScrollRef}
              className="spytify-shelf-track spytify-cv-section spytify-wheel-x flex items-stretch gap-3.5 overflow-x-auto hover-scrollbar py-1"
            >
            {top10.map((item, idx) => {
              const rank = idx + 1;
              const isCurrent = currentTrack && (
                item.url_or_id === currentTrack.id ||
                item.url_or_id === currentTrack.path_or_url ||
                item.title.trim().toLowerCase() === currentTrack.title.trim().toLowerCase()
              );

              return (
                <div
                  key={item.url_or_id + idx}
                  onClick={() => onPlaySearchResult(item, top10)}
                  className={`group w-[164px] sm:w-[178px] md:w-[190px] flex-shrink-0 p-2 rounded-2xl bg-transparent hover:bg-white/[0.06] border transition-all flex flex-col cursor-pointer relative ${
                    isCurrent ? 'bg-white/[0.05]' : 'border-transparent'
                  }`}
                  style={isCurrent ? { borderColor: `${accentColor}70` } : undefined}
                >
                  {/* Square Track Artwork */}
                  <div
                    data-keep-dark="true"
                    className="relative aspect-square w-full rounded-xl overflow-hidden bg-zinc-900 shadow-md"
                  >
                    {item.thumbnail ? (
                      <img
                        src={optimizeThumbnailUrl(item.thumbnail || undefined, item.url_or_id)}
                        alt={item.title}
                        referrerPolicy="no-referrer"
                        onError={(e) => handleImageError(e, item.url_or_id)}
                        loading="lazy"
                        decoding="async"
                        className="w-full h-full object-cover group-hover:scale-105 transition-transform duration-300"
                      />
                    ) : (
                      <div className="w-full h-full bg-[#141414] flex items-center justify-center text-zinc-500">
                        <Music className="w-8 h-8" />
                      </div>
                    )}

                    <div className="absolute inset-0 bg-gradient-to-t from-black/85 via-black/25 to-black/20" />

                    {/* Top-Left Spytify Logo Badge */}
                    <span className="absolute top-2.5 left-2.5 z-10 w-6 h-6 rounded-full bg-black/70 backdrop-blur-md border border-white/15 flex items-center justify-center shadow-md">
                      <SpyJamIcon className="w-3.5 h-3.5" style={{ backgroundColor: '#ffffff' }} />
                    </span>

                    {/* Top-Right Add to Album Button */}
                    {onAddToAlbum && (
                      <button
                        type="button"
                        onClick={(e) => {
                          e.stopPropagation();
                          onAddToAlbum({
                            id: item.url_or_id,
                            title: item.title,
                            artist: item.artist,
                            album: item.album || 'Spytify Top 10',
                            duration_secs: item.duration_secs || 210,
                            path_or_url: item.url_or_id,
                            cover_art: item.thumbnail,
                            source: item.source || 'youtube',
                          });
                        }}
                        className="absolute top-2 right-2 z-20 p-1.5 rounded-full bg-black/75 backdrop-blur-sm text-zinc-200 hover:text-white border border-white/15 opacity-0 group-hover:opacity-100 transition-opacity cursor-pointer"
                        title={pickLang(language, {
                          vi: 'Thêm vào Album',
                          en: 'Add to Album',
                          ja: 'アルバムに追加',
                          zh: '添加到专辑',
                          ko: '앨범에 추가',
                        })}
                      >
                        <FolderPlus className="w-3.5 h-3.5" />
                      </button>
                    )}

                    {/* Bottom-Left Floating Play Button */}
                    <div
                      className="absolute left-2.5 bottom-11 z-20 w-10 h-10 rounded-full flex items-center justify-center shadow-xl opacity-0 translate-y-2 group-hover:opacity-100 group-hover:translate-y-0 transition-all"
                      style={{
                        backgroundColor: accentColor,
                        color: getContrastTextColor(accentColor),
                      }}
                    >
                      <Play className="w-4 h-4 fill-current ml-0.5" />
                    </div>

                    {/* Bottom Track Title Banner */}
                    <div
                      className="absolute left-2.5 right-[62px] bottom-2.5 z-10 px-2 py-1 rounded-lg bg-black/70 backdrop-blur-md border border-white/15 border-l-[3px] shadow-md"
                      style={{ borderLeftColor: rank === 1 ? '#fbbf24' : accentColor }}
                      title={sanitizeTrackTitle(item.title)}
                    >
                      <p
                        className={`text-[11px] sm:text-xs font-extrabold leading-tight truncate ${
                          isCurrent ? '' : 'text-white'
                        }`}
                        style={isCurrent ? { color: accentColor } : undefined}
                      >
                        {sanitizeTrackTitle(item.title)}
                      </p>
                    </div>

                    {/* Bottom-Right Rank Pill */}
                    <span
                      className={`absolute bottom-2.5 right-2.5 z-10 inline-flex items-center gap-1 backdrop-blur-md text-[11px] font-mono font-black px-2 py-1 rounded-full border shadow-lg ${
                        rank === 1
                          ? 'bg-amber-400/95 text-[#0d0d12] border-amber-200/80'
                          : 'bg-black/75 text-white border-white/15'
                      }`}
                    >
                      {rank === 1 && <Crown className="w-3 h-3 text-[#0d0d12]" />}
                      <span>#{rank}</span>
                    </span>
                  </div>

                  {/* Metadata Below Card */}
                  <p className="mt-2 px-0.5 text-xs font-medium text-zinc-300 truncate">
                    {item.artist}
                  </p>
                  <p className="px-0.5 text-[11px] text-zinc-500 font-mono tabular-nums mt-0.5">
                    {item.duration_secs && item.duration_secs > 0 ? formatTime(item.duration_secs) : 'LIVE'}
                  </p>
                </div>
              );
            })}
            </div>
          </div>
        )}
      </div>

      {/* ─── DAILY MIX 01..05 & WEEKLY MIX 01..05 (REAL-TIME PERSONALIZED MIXES) ── */}
      {renderEditorialMixShelf(dailyMixAlbums, 'Daily Mix')}
      {renderEditorialMixShelf(weeklyMixAlbums, 'Weekly Mix')}

      {/* ─── FAMOUS YOUTUBERS & STREAMERS ────── */}
      <div className="space-y-4">
        <div className="flex items-center justify-between gap-3 pb-1">
          <div className="flex items-center gap-3 min-w-0">
            <div
              className="relative h-11 w-11 shrink-0 overflow-hidden rounded-xl bg-[#202020] ring-1 ring-white/15 shadow-md"
            >
              {currentUser?.avatar ? (
                <img
                  src={currentUser.avatar}
                  alt={currentUser.display_name || currentUser.username}
                  referrerPolicy="no-referrer"
                  className="h-full w-full object-cover"
                />
              ) : (
                <span
                  className="flex h-full w-full items-center justify-center text-base font-black text-white"
                  style={{ background: `linear-gradient(135deg, ${accentColor}, #202020)` }}
                >
                  {(currentUser?.display_name || currentUser?.username || 'S').slice(0, 1).toUpperCase()}
                </span>
              )}
            </div>
            <div className="min-w-0">
              <div className="flex items-center gap-2">
                <p className="text-[11px] font-medium leading-tight text-zinc-400">
                  {pickLang(language, {
                    vi: 'Phổ biến với người xem',
                    en: 'Popular with viewers of',
                    ja: '視聴者に人気',
                    zh: '观众热门',
                    ko: '시청자 인기',
                  })}
                </p>
                <span className="inline-flex items-center gap-1 rounded-full bg-[#ff0033]/15 border border-[#ff0033]/30 px-2 py-0.5 text-[9.5px] font-bold uppercase tracking-wider text-[#ff5c7a]">
                  <YoutubeIcon className="h-2.5 w-2.5" />
                  Live &amp; Videos
                </span>
              </div>
              <h2 className="truncate text-lg font-extrabold tracking-tight leading-tight text-white sm:text-xl mt-0.5">
                {(currentUser?.display_name || currentUser?.username || '').trim() ||
                  pickLang(language, {
                    vi: 'YouTuber & Streamer',
                    en: 'YouTubers & Streamers',
                    ja: 'YouTuber・ストリーマー',
                    zh: 'YouTuber 与主播',
                    ko: '유튜버 & 스트리머',
                  })}
              </h2>
            </div>
          </div>
          <div className="flex items-center gap-1.5 shrink-0">
            <button
              type="button"
              onClick={() => {
                setIsAddingCreator(prev => !prev);
                setNewCreatorError('');
              }}
              className="inline-flex h-8 items-center gap-1 rounded-full border border-white/[0.12] bg-white/[0.05] px-3 text-[11px] font-semibold text-zinc-200 transition-colors hover:bg-white/[0.12] hover:text-white cursor-pointer"
            >
              <Plus className="h-3.5 w-3.5" />
              {pickLang(language, {
                vi: 'Thêm kênh',
                en: 'Add channel',
                ja: 'チャンネル追加',
                zh: '添加频道',
                ko: '채널 추가',
              })}
            </button>
          </div>
        </div>
        {isAddingCreator && (
          <form onSubmit={handleAddCustomCreator} className="flex flex-wrap items-center gap-2 rounded-2xl border border-white/[0.1] bg-white/[0.03] p-2.5">
            <input
              type="text"
              value={newCreatorInput}
              onChange={e => {
                setNewCreatorInput(e.target.value);
                if (newCreatorError) setNewCreatorError('');
              }}
              placeholder={pickLang(language, {
                vi: 'Nhập @handle hoặc link kênh YouTube (vd: @PewDiePie, youtube.com/@...)',
                en: 'Enter @handle or YouTube channel URL (e.g. @PewDiePie)',
                ja: '@handle またはチャンネルURLを入力',
                zh: '输入 @handle 或 YouTube 频道链接',
                ko: '@handle 또는 YouTube 채널 URL 입력',
              })}
              className="min-w-[220px] flex-1 rounded-full border border-white/[0.1] bg-black/40 px-3.5 py-1.5 text-xs text-white outline-none placeholder:text-zinc-500 focus:border-white/30"
              autoFocus
            />
            <button
              type="submit"
              className="rounded-full px-3.5 py-1.5 text-xs font-bold cursor-pointer transition-opacity hover:opacity-90"
              style={{ backgroundColor: accentColor, color: getContrastTextColor(accentColor) }}
            >
              {pickLang(language, { vi: 'Thêm', en: 'Add', ja: '追加', zh: '添加', ko: '추가' })}
            </button>
            <button
              type="button"
              onClick={() => {
                setIsAddingCreator(false);
                setNewCreatorError('');
              }}
              className="rounded-full border border-white/[0.1] px-2.5 py-1.5 text-xs text-zinc-400 hover:text-white cursor-pointer"
            >
              <X className="h-3.5 w-3.5" />
            </button>
            {newCreatorError && <p className="w-full px-1 text-[11px] text-rose-400">{newCreatorError}</p>}
          </form>
        )}
        <div className="relative group/shelf">
          {renderHoverShelfArrows()}
          <div
            ref={creatorShelfScrollRef}
            className="spytify-shelf-track spytify-cv-section spytify-wheel-x flex items-stretch gap-3.5 overflow-x-auto hover-scrollbar py-1"
          >
          {creatorSuggestionList.map(creator => {
            const avatar = creatorAvatars[creator.handle];
            return (
              <button
                key={creator.handle}
                type="button"
                onClick={() => {
                  recordCreatorView(creator.handle);
                  setActiveCreator(creator);
                }}
                className="group relative w-[166px] sm:w-[180px] md:w-[192px] shrink-0 rounded-2xl bg-transparent p-2.5 transition-all duration-200 hover:-translate-y-0.5 hover:bg-white/[0.06] flex flex-col text-left cursor-pointer"
              >
                <div className="relative aspect-square w-full overflow-hidden rounded-xl bg-[#16161d] ring-1 ring-white/[0.08] shadow-md" data-keep-dark="true">
                  {creator.custom && (
                    <span
                      role="button"
                      tabIndex={0}
                      onClick={e => {
                        e.stopPropagation();
                        handleRemoveCustomCreator(creator.handle);
                      }}
                      onKeyDown={e => {
                        if (e.key === 'Enter' || e.key === ' ') {
                          e.stopPropagation();
                          e.preventDefault();
                          handleRemoveCustomCreator(creator.handle);
                        }
                      }}
                      title={pickLang(language, { vi: 'Gỡ kênh', en: 'Remove channel', ja: '削除', zh: '移除频道', ko: '채널 제거' })}
                      className="absolute top-1.5 right-1.5 z-[4] flex h-6 w-6 items-center justify-center rounded-full bg-black/75 border border-white/15 text-zinc-300 opacity-0 transition-opacity hover:bg-black hover:text-white group-hover:opacity-100 cursor-pointer"
                    >
                      <X className="h-3 w-3" />
                    </span>
                  )}
                  <span
                    className="absolute inset-0 flex items-center justify-center text-3xl font-black text-white"
                    style={{ background: `linear-gradient(135deg, ${creator.color}, #16161d)` }}
                  >
                    {creator.name.slice(0, 1).toUpperCase()}
                  </span>
                  {avatar && (
                    <img
                      src={optimizeCreatorAvatar(avatar)}
                      alt={creator.name}
                      referrerPolicy="no-referrer"
                      loading="lazy"
                      decoding="async"
                      className="relative z-[1] h-full w-full object-cover transition-transform duration-300 group-hover:scale-105"
                      onError={e => {
                        e.currentTarget.style.display = 'none';
                      }}
                    />
                  )}
                  <div className="pointer-events-none absolute inset-x-0 bottom-0 z-[2] h-14 bg-gradient-to-t from-black/75 via-black/20 to-transparent opacity-65 transition-opacity group-hover:opacity-95" />
                  <span className="absolute bottom-2 right-2 z-[3] flex h-10 w-10 translate-y-2 items-center justify-center rounded-full bg-[#ff0033] text-white opacity-0 shadow-xl shadow-[#ff0033]/35 transition-all duration-200 group-hover:translate-y-0 group-hover:opacity-100">
                    <Play className="h-4 w-4 fill-current ml-0.5" />
                  </span>
                </div>
                <p className="mt-2.5 px-0.5 truncate text-[13px] font-bold tracking-tight text-white">{creator.name}</p>
                <p className="px-0.5 mt-1 flex items-center gap-1.5 truncate text-[11px] text-zinc-400">
                  <span className="h-1.5 w-1.5 rounded-full shrink-0" style={{ backgroundColor: creator.color }} />
                  <span className="truncate">{creator.tag}</span>
                </p>
              </button>
            );
          })}
          </div>
        </div>
      </div>

      {/* ─── ARTIST ALBUM MIX MODAL (POWERED BY RUST BACKEND) ──────────────── */}
      {activeArtistMix && (
        <ArtistMixModal
          mix={activeArtistMix}
          onClose={() => setActiveArtistMix(null)}
          language={language}
          accentColor={accentColor}
          currentTrack={currentTrack}
          isPlaying={isPlaying}
          favorites={favorites}
          albums={albums}
          onPlayArtistMix={onPlayArtistMix}
          onPlaySearchResult={onPlaySearchResult}
          onSaveArtistMixAsAlbum={onSaveArtistMixAsAlbum}
          onNavigateToAlbums={onNavigateToAlbums}
          onAddToAlbum={onAddToAlbum}
          onToggleFavorite={onToggleFavorite}
        />
      )}

      {/* ─── CREATOR VIDEO GRID (SPYTIFY OBSIDIAN GLASS) ─────────────────── */}
      {activeCreator && (
        <div
          data-keep-dark="true"
          onClick={() => setActiveCreator(null)}
          className="fixed inset-0 z-[170] flex items-center justify-center bg-black/80 p-3 backdrop-blur-xl sm:p-6"
        >
          <div
            onClick={e => e.stopPropagation()}
            className="relative flex max-h-[88vh] w-full max-w-6xl flex-col overflow-hidden rounded-3xl border border-white/[0.1] bg-[#09090e]/95 shadow-[0_28px_80px_rgba(0,0,0,0.85)]"
          >
            {/* Ambient Header Banner */}
            <div className="relative overflow-hidden border-b border-white/[0.08] px-5 py-5 sm:px-7 sm:py-6 shrink-0">
              {creatorAvatars[activeCreator.handle] && (
                <img
                  src={optimizeCreatorAvatar(creatorAvatars[activeCreator.handle])}
                  alt=""
                  aria-hidden="true"
                  referrerPolicy="no-referrer"
                  className="pointer-events-none absolute inset-0 h-full w-full scale-125 object-cover opacity-20 blur-3xl saturate-125"
                />
              )}
              <div
                aria-hidden="true"
                className="pointer-events-none absolute inset-0"
                style={{
                  background: `radial-gradient(ellipse 60% 100% at 10% 0%, ${activeCreator.color}30, transparent 70%), linear-gradient(180deg, rgba(9,9,14,0.45), rgba(9,9,14,0.92))`,
                }}
              />
              <div className="relative flex flex-wrap items-center justify-between gap-4">
                <div className="flex items-center gap-4 min-w-0">
                  <span
                    className="relative flex h-16 w-16 shrink-0 items-center justify-center overflow-hidden rounded-2xl text-xl font-black text-white shadow-xl ring-2 ring-white/15"
                    style={{ background: `linear-gradient(135deg, ${activeCreator.color}, #14141c)` }}
                  >
                    <span className="absolute inset-0 flex items-center justify-center">
                      {activeCreator.name.slice(0, 1).toUpperCase()}
                    </span>
                    {creatorAvatars[activeCreator.handle] && (
                      <img
                        src={optimizeCreatorAvatar(creatorAvatars[activeCreator.handle])}
                        alt={activeCreator.name}
                        referrerPolicy="no-referrer"
                        className="relative z-[1] h-full w-full object-cover"
                        onError={e => {
                          e.currentTarget.style.display = 'none';
                        }}
                      />
                    )}
                  </span>
                  <div className="min-w-0">
                    <div className="flex items-center gap-2 flex-wrap">
                      <h2 className="truncate text-xl sm:text-2xl font-black tracking-tight text-white">
                        {activeCreator.name}
                      </h2>
                      {(creatorLive || creatorVideos.some(v => v.is_live)) && (
                        <span className="inline-flex items-center gap-1 rounded-full bg-[#ff0033] px-2 py-0.5 text-[9.5px] font-extrabold uppercase tracking-wider text-white shadow">
                          <span className="h-1.5 w-1.5 rounded-full bg-white animate-pulse" />
                          LIVE
                        </span>
                      )}
                    </div>
                    <div className="mt-1.5 flex items-center gap-2 flex-wrap text-xs text-zinc-400">
                      <span className="inline-flex items-center gap-1.5 rounded-full bg-white/[0.06] border border-white/[0.08] px-2.5 py-0.5 text-[11px] font-medium text-zinc-200">
                        <YoutubeIcon className="h-3 w-3 shrink-0 text-[#ff4d5e]" />
                        {activeCreator.tag}
                      </span>
                      <span className="truncate font-mono text-[11px] text-zinc-500">
                        {activeCreator.handle.startsWith('@') ? activeCreator.handle : `@${activeCreator.handle}`}
                      </span>
                      {creatorVideos.length > 0 && (
                        <>
                          <span className="text-zinc-600">•</span>
                          <span className="text-[11px] text-zinc-400">
                            {creatorVideos.length} video
                          </span>
                        </>
                      )}
                    </div>
                  </div>
                </div>

                <div className="flex items-center gap-2 shrink-0">
                  {(creatorLive || creatorVideos.length > 0) && (
                    <button
                      type="button"
                      onClick={() => {
                        const list: SearchResult[] = [
                          ...(creatorLive && !creatorVideos.some(v => v.video_id === creatorLive.video_id)
                            ? [{
                                title: creatorLive.title || activeCreator.name,
                                artist: activeCreator.name,
                                album: 'YouTube',
                                duration_secs: 0,
                                source: 'youtube' as const,
                                url_or_id: creatorLive.video_id,
                                thumbnail: creatorLive.thumbnail,
                                is_live: true,
                              }]
                            : []),
                          ...creatorVideos.map((item): SearchResult => ({
                            title: item.title,
                            artist: activeCreator.name,
                            album: 'YouTube',
                            duration_secs: 0,
                            source: 'youtube',
                            url_or_id: item.video_id,
                            thumbnail: item.thumbnail,
                            is_live: Boolean(item.is_live),
                          })),
                        ];
                        if (list[0]) {
                          onPlaySearchResult(list[0], list);
                          setActiveCreator(null);
                        }
                      }}
                      className="inline-flex items-center gap-1.5 rounded-full px-4 py-2 text-xs font-bold shadow-lg transition-transform hover:scale-[1.03] active:scale-[0.97] cursor-pointer"
                      style={{
                        backgroundColor: accentColor,
                        color: getContrastTextColor(accentColor),
                        boxShadow: `0 6px 20px ${accentColor}38`,
                      }}
                    >
                      <Play className="h-3.5 w-3.5 fill-current" />
                      {pickLang(language, {
                        vi: creatorLive ? 'Xem Live' : 'Phát mới nhất',
                        en: creatorLive ? 'Watch Live' : 'Play latest',
                        ja: creatorLive ? 'ライブ視聴' : '最新を再生',
                        zh: creatorLive ? '观看直播' : '播放最新',
                        ko: creatorLive ? '라이브 보기' : '최신 재생',
                      })}
                    </button>
                  )}
                  <button
                    type="button"
                    onClick={() => setActiveCreator({ ...activeCreator })}
                    disabled={creatorLoading}
                    className="flex h-9 w-9 items-center justify-center rounded-full border border-white/[0.1] bg-white/[0.05] text-zinc-300 transition-colors hover:bg-white/[0.12] hover:text-white cursor-pointer disabled:opacity-40"
                    title={pickLang(language, { vi: 'Làm mới', en: 'Refresh', ja: '更新', zh: '刷新', ko: '새로고침' })}
                  >
                    <RefreshCw className={`h-3.5 w-3.5 ${creatorLoading ? 'animate-spin' : ''}`} />
                  </button>
                  <button
                    type="button"
                    onClick={() => setActiveCreator(null)}
                    className="flex h-9 w-9 items-center justify-center rounded-full border border-white/[0.1] bg-white/[0.05] text-zinc-300 transition-colors hover:bg-white/[0.14] hover:text-white cursor-pointer"
                    aria-label="Close"
                  >
                    <X className="h-4 w-4" />
                  </button>
                </div>
              </div>
            </div>

            {/* Scrollable Body */}
            <div className="flex-1 overflow-y-auto px-5 py-5 sm:px-7 space-y-5">
              {creatorLive && !creatorVideos.some(v => v.video_id === creatorLive.video_id) && (
                <button
                  type="button"
                  onClick={() => {
                    const liveItem: SearchResult = {
                      title: creatorLive.title || activeCreator.name,
                      artist: activeCreator.name,
                      album: 'YouTube',
                      duration_secs: 0,
                      source: 'youtube',
                      url_or_id: creatorLive.video_id,
                      thumbnail: creatorLive.thumbnail,
                      is_live: true,
                    };
                    const results: SearchResult[] = [
                      liveItem,
                      ...creatorVideos.map((item): SearchResult => ({
                        title: item.title,
                        artist: activeCreator.name,
                        album: 'YouTube',
                        duration_secs: 0,
                        source: 'youtube',
                        url_or_id: item.video_id,
                        thumbnail: item.thumbnail,
                        is_live: Boolean(item.is_live),
                      })),
                    ];
                    onPlaySearchResult(liveItem, results);
                    setActiveCreator(null);
                  }}
                  className="group flex w-full items-center gap-4 rounded-2xl border border-[#ff0033]/35 bg-gradient-to-r from-[#ff0033]/[0.12] via-[#ff0033]/[0.05] to-white/[0.02] p-3 text-left transition-all hover:border-[#ff0033]/60 hover:bg-[#ff0033]/[0.14] cursor-pointer"
                >
                  <div className="relative aspect-video w-40 shrink-0 overflow-hidden rounded-xl bg-black ring-1 ring-white/10 sm:w-56">
                    <img
                      src={creatorLive.thumbnail}
                      alt={creatorLive.title}
                      referrerPolicy="no-referrer"
                      className="h-full w-full object-cover transition-transform duration-300 group-hover:scale-105"
                    />
                    <span className="absolute left-2 top-2 flex items-center gap-1 rounded-md bg-[#ff0033] px-1.5 py-0.5 text-[9px] font-extrabold uppercase tracking-wider text-white shadow">
                      <span className="h-1.5 w-1.5 animate-pulse rounded-full bg-white" />
                      LIVE
                    </span>
                  </div>
                  <div className="min-w-0 flex-1">
                    <p className="flex items-center gap-1.5 text-[11px] font-bold uppercase tracking-wider text-[#ff5c7a]">
                      <Radio className="h-3.5 w-3.5" />
                      {pickLang(language, {
                        vi: 'Đang phát trực tiếp',
                        en: 'Live now',
                        ja: 'ライブ配信中',
                        zh: '正在直播',
                        ko: '라이브 방송 중',
                      })}
                    </p>
                    <p className="mt-1 line-clamp-2 text-sm sm:text-base font-bold text-white">
                      {creatorLive.title || activeCreator.name}
                    </p>
                    <p className="mt-1 truncate text-xs text-zinc-400">{activeCreator.name}</p>
                  </div>
                  <span className="flex h-11 w-11 shrink-0 items-center justify-center rounded-full bg-[#ff0033] text-white shadow-xl shadow-[#ff0033]/30 transition-transform group-hover:scale-105">
                    <Play className="ml-0.5 h-4 w-4 fill-current" />
                  </span>
                </button>
              )}

              {creatorLoading ? (
                <div className="flex min-h-[240px] flex-col items-center justify-center gap-3 text-zinc-400">
                  <Loader2 className="h-7 w-7 animate-spin" style={{ color: accentColor }} />
                  <p className="text-xs font-medium">{pickLang(language, { vi: 'Đang tải video & live...', en: 'Loading videos & live streams...', ja: '動画を読み込み中...', zh: '正在加载视频...', ko: '영상을 불러오는 중...' })}</p>
                </div>
              ) : creatorError && !creatorLive ? (
                <div className="flex min-h-[240px] flex-col items-center justify-center gap-3 px-4 text-center">
                  <YoutubeIcon className="h-9 w-9 text-zinc-600" />
                  <p className="text-sm font-semibold text-zinc-200">{pickLang(language, { vi: 'Không tải được video của kênh này.', en: 'Could not load this channel.', ja: 'このチャンネルを読み込めません。', zh: '无法加载此频道。', ko: '이 채널을 불러올 수 없습니다.' })}</p>
                  <p className="max-w-md text-[11px] text-zinc-500">{creatorError}</p>
                  <button
                    type="button"
                    onClick={() => setActiveCreator({ ...activeCreator })}
                    className="mt-1 inline-flex items-center gap-1.5 rounded-full border border-white/15 bg-white/[0.06] px-4 py-1.5 text-xs font-semibold text-white transition-colors hover:bg-white/12 cursor-pointer"
                  >
                    <RefreshCw className="h-3.5 w-3.5" />
                    {pickLang(language, { vi: 'Thử lại', en: 'Retry', ja: '再試行', zh: '重试', ko: '다시 시도' })}
                  </button>
                </div>
              ) : creatorVideos.length === 0 ? (
                <div className="flex min-h-[200px] items-center justify-center text-sm text-zinc-500">
                  {pickLang(language, { vi: 'Chưa có video công khai.', en: 'No public videos yet.', ja: '公開動画がありません。', zh: '暂无公开视频。', ko: '공개 영상이 없습니다.' })}
                </div>
              ) : (
                <div className="grid grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-3 xl:grid-cols-4">
                  {creatorVideos.map((video, index) => (
                    <button
                      key={video.video_id}
                      type="button"
                      onClick={() => {
                        const results: SearchResult[] = creatorVideos.map(item => ({
                          title: item.title,
                          artist: activeCreator.name,
                          album: 'YouTube',
                          duration_secs: 0,
                          source: 'youtube',
                          url_or_id: item.video_id,
                          thumbnail: item.thumbnail,
                          is_live: Boolean(item.is_live),
                        }));
                        onPlaySearchResult(results[index], results);
                        setActiveCreator(null);
                      }}
                      className="group flex flex-col rounded-2xl border border-white/[0.06] bg-white/[0.025] p-2.5 text-left transition-all duration-200 hover:-translate-y-0.5 hover:border-white/[0.15] hover:bg-white/[0.06] hover:shadow-xl hover:shadow-black/50 cursor-pointer"
                    >
                      <div className="relative aspect-video w-full overflow-hidden rounded-xl bg-[#141414] ring-1 ring-white/[0.08]">
                        <img
                          src={video.thumbnail}
                          alt={video.title}
                          referrerPolicy="no-referrer"
                          loading="lazy"
                          decoding="async"
                          className="h-full w-full object-cover transition-transform duration-300 group-hover:scale-105"
                        />
                        <div className="pointer-events-none absolute inset-0 bg-gradient-to-t from-black/65 via-transparent to-transparent opacity-60 transition-opacity group-hover:opacity-90" />
                        <span
                          className="absolute right-2 bottom-2 flex h-9 w-9 translate-y-1.5 items-center justify-center rounded-full opacity-0 shadow-xl transition-all duration-200 group-hover:translate-y-0 group-hover:opacity-100"
                          style={{
                            backgroundColor: video.is_live ? '#ff0033' : accentColor,
                            color: video.is_live ? '#ffffff' : getContrastTextColor(accentColor),
                          }}
                        >
                          <Play className="ml-0.5 h-4 w-4 fill-current" />
                        </span>
                        {video.is_live ? (
                          <span className="absolute top-2 left-2 inline-flex items-center gap-1 rounded-md bg-[#ff0033] px-1.5 py-0.5 text-[9.5px] font-extrabold uppercase tracking-wider text-white shadow-md">
                            <span className="h-1.5 w-1.5 rounded-full bg-white animate-pulse" />
                            LIVE
                          </span>
                        ) : null}
                        {(formatCreatorPublished(video.published) || video.published) && (
                          <span className="absolute bottom-2 left-2 rounded-md bg-black/70 px-1.5 py-0.5 text-[9.5px] font-semibold text-white/90 backdrop-blur-md">
                            {formatCreatorPublished(video.published) || video.published}
                          </span>
                        )}
                      </div>
                      <p className="mt-2.5 px-0.5 line-clamp-2 text-[13px] font-bold leading-snug text-white">
                        {video.title}
                      </p>
                    </button>
                  ))}
                </div>
              )}
            </div>
          </div>
        </div>
      )}
    </div>
  );
});
