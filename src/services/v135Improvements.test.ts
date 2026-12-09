import { describe, expect, it } from 'vitest';
import {
  encodeMessageEnvelope,
  decodeMessageEnvelope,
  toggleReactionMap,
  FILE_ATTACHMENT_CONTENT_PREFIX,
  MESSAGE_ENVELOPE_V2_PREFIX,
  MAX_SHARED_ALBUM_TRACKS,
} from './messageEnvelope';
import { computeSpytifyRecap } from '../utils/recapStats';
import { DM_P2P_FALLBACK_TIMEOUT_MS, shouldPreferP2PForDmCall } from './dmCallTransport';
import { LIVEKIT_VIDEO_BITRATE_CAPS, livekitVoice } from './livekit';
import { getAudioReverbMix, setAudioReverbMix } from './equalizer';
import profileViewSource from '../components/ProfileView.tsx?raw';
import equalizerModalSource from '../components/EqualizerModal.tsx?raw';

describe('v1.3.5 Improvements', () => {
  describe('Message Envelope (Reply, Reactions & Album Share)', () => {
    it('passes through plain text without envelope wrapper', () => {
      const encoded = encodeMessageEnvelope({ content: 'Hello Spytify!' });
      expect(encoded).toBe('Hello Spytify!');
      const decoded = decodeMessageEnvelope(encoded);
      expect(decoded.content).toBe('Hello Spytify!');
      expect(decoded.reply_to).toBeNull();
      expect(decoded.album_embed).toBeNull();
    });

    it('uses backward-compatible v1 prefix when only file_attachment is set', () => {
      const att = {
        name: 'demo.txt',
        mime_type: 'text/plain',
        size: 120,
        storage_path: 'chat/demo.txt',
      };
      const encoded = encodeMessageEnvelope({ content: 'See file', file_attachment: att });
      expect(encoded.startsWith(FILE_ATTACHMENT_CONTENT_PREFIX)).toBe(true);
      const decoded = decodeMessageEnvelope(encoded);
      expect(decoded.content).toBe('See file');
      expect(decoded.file_attachment?.name).toBe('demo.txt');
    });

    it('round-trips reply_to, reactions, and album_embed via v2 envelope and caps track count', () => {
      const tracks = Array.from({ length: MAX_SHARED_ALBUM_TRACKS + 15 }, (_, idx) => ({
        id: `tr_${idx}`,
        title: `Track ${idx}`,
        artist: 'Artist',
        album: 'Big Album',
        duration_secs: 180,
        path_or_url: `https://example.com/${idx}.mp3`,
        source: 'youtube' as const,
      }));
      const encoded = encodeMessageEnvelope({
        content: 'Check this out!',
        reply_to: {
          id: 'msg_prev',
          display_name: 'Alice',
          content_preview: 'Previous message',
        },
        reactions: {
          '❤️': ['u1', 'u2'],
          '🔥': ['u1'],
        },
        album_embed: {
          id: 'alb_1',
          name: 'Night Drive',
          creator_name: 'Bob',
          tracks,
        },
      });
      expect(encoded.startsWith(MESSAGE_ENVELOPE_V2_PREFIX)).toBe(true);

      const decoded = decodeMessageEnvelope(encoded);
      expect(decoded.content).toBe('Check this out!');
      expect(decoded.reply_to?.id).toBe('msg_prev');
      expect(decoded.reactions?.['❤️']).toEqual(['u1', 'u2']);
      expect(decoded.album_embed?.name).toBe('Night Drive');
      expect(decoded.album_embed?.tracks.length).toBe(MAX_SHARED_ALBUM_TRACKS);
    });

    it('safely falls back on malformed v2 JSON', () => {
      const broken = `${MESSAGE_ENVELOPE_V2_PREFIX}{not-json`;
      const decoded = decodeMessageEnvelope(broken);
      expect(decoded.content).toBe(broken);
      expect(decoded.reply_to).toBeNull();
    });

    it('toggles reactions immutably and prunes empty emojis', () => {
      const r1 = toggleReactionMap(undefined, '🔥', 'u1');
      expect(r1).toEqual({ '🔥': ['u1'] });
      const r2 = toggleReactionMap(r1, '🔥', 'u2');
      expect(r2).toEqual({ '🔥': ['u1', 'u2'] });
      const r3 = toggleReactionMap(r2, '🔥', 'u1');
      expect(r3).toEqual({ '🔥': ['u2'] });
      const r4 = toggleReactionMap(r3, '🔥', 'u2');
      expect(r4).toEqual({});
    });
  });

  describe('Spytify Recap Stats', () => {
    it('computes totals, top artists, top tracks, and peak listening vibe', () => {
      const summary = computeSpytifyRecap({
        history: [
          {
            id: 1,
            user_id: 'u1',
            track_id: 't1',
            track_title: 'Midnight City',
            artist: 'M83',
            source: 'youtube',
            duration_secs: 240,
            listened_at: '2026-12-09T23:15:00.000Z',
          },
          {
            id: 2,
            user_id: 'u1',
            track_id: 't1',
            track_title: 'Midnight City',
            artist: 'M83',
            source: 'youtube',
            duration_secs: 240,
            listened_at: '2026-12-09T23:30:00.000Z',
          },
          {
            id: 3,
            user_id: 'u1',
            track_id: 't2',
            track_title: 'Resonance',
            artist: 'HOME',
            source: 'youtube',
            duration_secs: 210,
            listened_at: '2026-12-09T14:00:00.000Z',
          },
        ],
        stats: { total_played: 10, favorite_count: 4, top_artist: 'M83' },
        favoritesCount: 4,
        albumsCount: 2,
        year: 2026,
      });

      expect(summary.year).toBe(2026);
      expect(summary.totalPlays).toBe(10);
      expect(summary.topArtists[0].name).toBe('M83');
      expect(summary.topArtists[0].plays).toBe(2);
      expect(summary.topTracks[0].title).toBe('Midnight City');
      expect(summary.estimatedMinutes).toBe(38);
    });

    it('handles empty listening history gracefully', () => {
      const summary = computeSpytifyRecap({
        history: [],
        stats: { total_played: 0, favorite_count: 0, top_artist: null },
        favoritesCount: 0,
        albumsCount: 0,
        year: 2026,
      });
      expect(summary.totalPlays).toBe(0);
      expect(summary.topArtists).toEqual([]);
      expect(summary.topTracks).toEqual([]);
    });
  });

  describe('DM P2P Call Transport & LiveKit Bitrate Caps', () => {
    it('prefers P2P for 1-on-1 DM audio calls and SFU for video/bots/servers', () => {
      expect(DM_P2P_FALLBACK_TIMEOUT_MS).toBeGreaterThanOrEqual(3000);
      expect(
        shouldPreferP2PForDmCall({
          isDmCall: true,
          isBotCall: false,
          hasLocalVideo: false,
          hasScreenShare: false,
        })
      ).toBe(true);
      expect(
        shouldPreferP2PForDmCall({
          isDmCall: true,
          isBotCall: false,
          hasLocalVideo: true,
          hasScreenShare: false,
        })
      ).toBe(false);
      expect(
        shouldPreferP2PForDmCall({
          isDmCall: true,
          isBotCall: true,
          hasLocalVideo: false,
          hasScreenShare: false,
        })
      ).toBe(false);
      expect(
        shouldPreferP2PForDmCall({
          isDmCall: false,
          isBotCall: false,
          hasLocalVideo: false,
          hasScreenShare: false,
        })
      ).toBe(false);
    });

    it('enforces bounded LiveKit video encoding bitrates and supports tray video pausing', () => {
      expect(LIVEKIT_VIDEO_BITRATE_CAPS.camera.maxBitrate).toBeLessThanOrEqual(1_000_000);
      expect(LIVEKIT_VIDEO_BITRATE_CAPS.screen30.maxBitrate).toBeLessThanOrEqual(1_600_000);
      expect(LIVEKIT_VIDEO_BITRATE_CAPS.screen60.maxBitrate).toBeLessThanOrEqual(2_500_000);
      expect(() => livekitVoice.setPreferredScreenFps(30)).not.toThrow();
      expect(() => livekitVoice.setRemoteVideoReceivingEnabled(false)).not.toThrow();
      expect(() => livekitVoice.setRemoteVideoReceivingEnabled(true)).not.toThrow();
    });
  });

  describe('Slowed + Reverb DSP & 5-Language Parity', () => {
    it('clamps audio reverb mix cleanly between 0 and 1', () => {
      expect(setAudioReverbMix(-0.5)).toBe(0);
      expect(setAudioReverbMix(1.8)).toBe(1);
      expect(setAudioReverbMix(0.42)).toBeCloseTo(0.42, 4);
      expect(getAudioReverbMix()).toBeCloseTo(0.42, 4);
      expect(setAudioReverbMix(0)).toBe(0);
    });

    it('keeps zero hardcoded language === vi checks in ProfileView and EqualizerModal', () => {
      expect(profileViewSource).not.toContain("language === 'vi'");
      expect(profileViewSource).not.toContain("language !== 'vi'");
      expect(equalizerModalSource).not.toContain("language === 'vi'");
      expect(equalizerModalSource).not.toContain("language !== 'vi'");
    });
  });
});
