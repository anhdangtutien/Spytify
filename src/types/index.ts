export type TrackSource = 'local' | 'youtube' | 'soundcloud' | 'audius' | 'catalog';

export interface Track {
  id: string;
  title: string;
  artist: string;
  album: string;
  duration_secs: number;
  path_or_url: string;
  cover_art?: string | null;
  source: TrackSource;
  file_size_bytes?: number | null;
  is_downloaded?: boolean;
  source_url?: string | null;
  video_url?: string | null;
  /**
   * Explicit live-broadcast flag. `false` marks a regular (on-demand) video
   * whose duration is not known yet, so the player keeps its seekable timeline
   * instead of falling back to live-stream handling.
   */
  is_live?: boolean | null;
}

export interface PlaybackStatus {
  is_playing: boolean;
  current_time_secs: number;
  duration_secs: number;
  volume: number;
  current_track: Track | null;
}

export interface SearchResult {
  title: string;
  artist: string;
  album: string;
  duration_secs: number;
  source: TrackSource;
  url_or_id: string;
  thumbnail?: string | null;
  is_live?: boolean | null;
}

export interface ArtistMix {
  artist: string;
  title: string;
  description: string;
  cover_art?: string | null;
  track_count: number;
  tracks: SearchResult[];
  card_palette_hex?: string;
  companion_avatars?: string[];
}

export interface User {
  id: string;
  username: string;
  display_name: string;
  avatar?: string | null;
  banner?: string | null;
  banner_color?: string | null;
  email?: string | null;
  bio?: string;
  thought?: string | null;
  custom_status?: string;
  two_factor_enabled?: boolean;
  two_factor_secret?: string | null;
  two_factor_scope?: 'both' | 'login' | 'reset_password';
  created_at: string;
}

export interface UserStats {
  total_played: number;
  favorite_count: number;
  top_artist?: string | null;
}

export interface HistoryItem {
  id: number;
  user_id: string;
  track_id: string;
  track_title: string;
  artist: string;
  source: string;
  duration_secs: number;
  listened_at: string;
  path_or_url?: string;
  cover_art?: string | null;
  track_json?: string;
}

export interface RecommendationResult {
  track: Track;
  match_score: number;
  reason: string;
}

export interface TrainingReport {
  epochs: number;
  accuracy: number;
  tracks_analyzed: number;
  top_genres: string[];
  status: string;
}

export interface UserAlbum {
  id: string;
  title: string;
  description?: string;
  cover_art?: string | null;
  tracks: Track[];
  created_at: string;
}

export type ViewType =
  | 'library'
  | 'search'
  | 'local'
  | 'youtube'
  | 'audius'
  | 'favorites'
  | 'albums'
  | 'soundcloud'
  | 'music_catalog'
  | 'profile'
  | 'ai_mix'
  | 'community';

export interface CommunityChannel {
  id: string;
  name: string;
  type: 'text' | 'stage' | 'voice';
  topic?: string;
  is_radio?: boolean;
  dj_bot_id?: string;
  custom_stream_url?: string;
  custom_stream_title?: string;
  custom_bot_name?: string;
  custom_bot_avatar?: string;
  custom_backup_streams?: string[];
  is_loop_single?: boolean;
}

export interface VoiceParticipant {
  id: string;
  name: string;
  username: string;
  avatar?: string | null;
  isMuted: boolean;
  isDeafened: boolean;
  isSpeaking: boolean;
  isHost?: boolean;
  isBot?: boolean;
  isStreaming?: boolean;
  listening?: string | null;
  listeningTrack?: Track | null;
  listeningAlbumId?: string | null;
  isScreenSharing?: boolean;
  isCameraOn?: boolean;
  custom_status?: string;
  serverId?: string;
  channelId?: string;
  role?: string;
  sessionId?: string;
  deviceType?: 'desktop' | 'web';
}

export interface CommunityServerTag {
  id: string;
  name: string;
  color: string;
  icon?: string;
}

export interface CommunityPendingInvite {
  id: string;
  fromUserId: string;
  fromUserName: string;
  targetUserId: string;
  targetUserName: string;
  timestamp: number;
}

export interface CommunityServer {
  id: string;
  name: string;
  description: string;
  icon: string;
  badge?: string;
  accent_color: string;
  channels: CommunityChannel[];
  is_verified?: boolean;
  owner_id?: string;
  max_members?: number;
  is_custom?: boolean;
  member_ids?: string[];
  moderator_ids?: string[];
  kicked_ids?: string[];
  tags?: CommunityServerTag[];
  member_tags?: Record<string, string[]>;
  allow_member_invites?: boolean;
  pending_invites?: CommunityPendingInvite[];
  custom_bots?: CommunityUserProfile[];
  message_limit?: number;
  auto_delete_hours?: 0 | 6 | 12 | 24;
  pending_cloud_sync?: boolean;
  is_official?: boolean;
  opted_out_ids?: string[];
}

export interface RequestBotTrack {
  id: string;
  title: string;
  artist: string;
  url_or_id: string;
  requestedBy: {
    id: string;
    name: string;
  };
  duration_secs?: number;
  thumbnail?: string;
}

export interface CommunityUserProfile {
  id: string;
  username: string;
  display_name: string;
  avatar?: string | null;
  banner?: string | null;
  banner_color?: string | null;
  role: string;
  status: 'online' | 'idle' | 'dnd' | 'invisible' | 'offline';
  bio?: string;
  thought?: string | null;
  custom_status?: string;
  listening?: string | null;
  listeningTrack?: Track | null;
  listeningAlbumId?: string | null;
  isHost?: boolean;
  followsCurrentUser?: boolean;
  joinedAt?: string;
}

export interface MessageReplyRef {
  id: string;
  display_name: string;
  username?: string;
  content_preview: string;
  has_image?: boolean;
  has_file?: boolean;
  has_album?: boolean;
}

export interface SharedAlbumEmbed {
  id: string;
  name: string;
  description?: string;
  cover_image?: string | null;
  creator_name?: string;
  tracks: Track[];
}

export interface MessageEditHistoryEntry {
  content: string;
  edited_at: string;
}

export interface CommunityMessage {
  id: string;
  server_id: string;
  channel_id: string;
  user_id: string;
  username: string;
  display_name: string;
  avatar?: string | null;
  content: string;
  created_at: string;
  track_embed?: Track | null;
  image_url?: string | null;
  file_attachment?: CommunityFileAttachment | null;
  reply_to?: MessageReplyRef | null;
  reactions?: Record<string, string[]>;
  album_embed?: SharedAlbumEmbed | null;
  pinned?: boolean;
  pinned_by?: string | null;
  pinned_at?: string | null;
  edited?: boolean;
  edit_history?: MessageEditHistoryEntry[];
}

export interface CommunityFileAttachment {
  name: string;
  mime_type: string;
  size: number;
  storage_path: string;
  public_url?: string;
}

export interface StageSession {
  server_id: string;
  channel_id: string;
  host_user_id: string;
  host_name: string;
  current_track: Track | null;
  position_secs: number;
  is_playing: boolean;
  listener_count: number;
  updated_at: number;
}
