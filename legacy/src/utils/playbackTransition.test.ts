import { describe, expect, it } from 'vitest';
import {
  shouldIgnoreYouTubePauseEvent,
  shouldAcceptYouTubeInfoTime,
  canConfirmYouTubeVideoFromTime,
  shouldRemountYouTubeIframe,
  shouldUseSeekToZeroForYouTubeRepeat,
  isTrackLiveStream,
} from './playbackTransition';

describe('playbackTransition', () => {
  describe('shouldIgnoreYouTubePauseEvent', () => {
    it('never ignores a user-initiated pause', () => {
      expect(
        shouldIgnoreYouTubePauseEvent({
          userInitiatedPause: true,
          elapsedSinceSwitchMs: 100,
          hasStartedPlaying: false,
          isVideoConfirmed: false,
          isInfoDelivery: true,
        })
      ).toBe(false);

      expect(
        shouldIgnoreYouTubePauseEvent({
          userInitiatedPause: true,
          elapsedSinceSwitchMs: 100,
          hasStartedPlaying: false,
          isVideoConfirmed: false,
          isInfoDelivery: false,
        })
      ).toBe(false);
    });

    it('ignores transient infoDelivery pauses during track switch or before playback is confirmed', () => {
      expect(
        shouldIgnoreYouTubePauseEvent({
          userInitiatedPause: false,
          elapsedSinceSwitchMs: 900,
          hasStartedPlaying: true,
          isVideoConfirmed: true,
          isInfoDelivery: true,
        })
      ).toBe(true);

      expect(
        shouldIgnoreYouTubePauseEvent({
          userInitiatedPause: false,
          elapsedSinceSwitchMs: 2200,
          hasStartedPlaying: false,
          isVideoConfirmed: true,
          isInfoDelivery: true,
        })
      ).toBe(true);

      expect(
        shouldIgnoreYouTubePauseEvent({
          userInitiatedPause: false,
          elapsedSinceSwitchMs: 2200,
          hasStartedPlaying: true,
          isVideoConfirmed: false,
          isInfoDelivery: true,
        })
      ).toBe(true);

      expect(
        shouldIgnoreYouTubePauseEvent({
          userInitiatedPause: false,
          elapsedSinceSwitchMs: 2200,
          hasStartedPlaying: true,
          isVideoConfirmed: true,
          isInfoDelivery: true,
        })
      ).toBe(false);
    });

    it('ignores onStateChange pause within 1200ms of switching and allows after 1200ms', () => {
      expect(
        shouldIgnoreYouTubePauseEvent({
          userInitiatedPause: false,
          elapsedSinceSwitchMs: 800,
          hasStartedPlaying: false,
          isVideoConfirmed: false,
          isInfoDelivery: false,
        })
      ).toBe(true);

      expect(
        shouldIgnoreYouTubePauseEvent({
          userInitiatedPause: false,
          elapsedSinceSwitchMs: 1200,
          hasStartedPlaying: false,
          isVideoConfirmed: false,
          isInfoDelivery: false,
        })
      ).toBe(false);
    });
  });

  describe('shouldAcceptYouTubeInfoTime & canConfirmYouTubeVideoFromTime', () => {
    it('rejects stale previous-track currentTime ticks during switch window', () => {
      expect(
        shouldAcceptYouTubeInfoTime({
          rawCurrentTime: 185.2,
          isVideoConfirmed: false,
          hasMatchingVideoId: false,
          elapsedSinceSwitchMs: 300,
        })
      ).toBe(false);

      expect(
        shouldAcceptYouTubeInfoTime({
          rawCurrentTime: 0.8,
          isVideoConfirmed: false,
          hasMatchingVideoId: false,
          elapsedSinceSwitchMs: 200,
        })
      ).toBe(false);

      expect(
        shouldAcceptYouTubeInfoTime({
          rawCurrentTime: 0,
          isVideoConfirmed: false,
          hasMatchingVideoId: false,
          elapsedSinceSwitchMs: 200,
        })
      ).toBe(true);
    });

    it('accepts ticks immediately when video ID matches or already confirmed', () => {
      expect(
        shouldAcceptYouTubeInfoTime({
          rawCurrentTime: 0.4,
          isVideoConfirmed: false,
          hasMatchingVideoId: true,
          elapsedSinceSwitchMs: 120,
        })
      ).toBe(true);

      expect(
        shouldAcceptYouTubeInfoTime({
          rawCurrentTime: 42.5,
          isVideoConfirmed: true,
          hasMatchingVideoId: false,
          elapsedSinceSwitchMs: 120,
        })
      ).toBe(true);
    });

    it('confirms new video only on matching video ID or fresh playback after 450ms', () => {
      expect(
        canConfirmYouTubeVideoFromTime({
          rawCurrentTime: 0.5,
          elapsedSinceSwitchMs: 300,
          hasMatchingVideoId: false,
        })
      ).toBe(false);

      expect(
        canConfirmYouTubeVideoFromTime({
          rawCurrentTime: 0.5,
          elapsedSinceSwitchMs: 500,
          hasMatchingVideoId: false,
        })
      ).toBe(true);

      expect(
        canConfirmYouTubeVideoFromTime({
          rawCurrentTime: 2.0,
          elapsedSinceSwitchMs: 500,
          hasMatchingVideoId: false,
        })
      ).toBe(false);

      expect(
        canConfirmYouTubeVideoFromTime({
          rawCurrentTime: 0.1,
          elapsedSinceSwitchMs: 100,
          hasMatchingVideoId: true,
        })
      ).toBe(true);
    });
  });

  describe('shouldRemountYouTubeIframe', () => {
    it('reuses a mounted ready iframe that started playing cleanly', () => {
      expect(
        shouldRemountYouTubeIframe({
          currentSrcId: 'prevVid1234',
          isIframeReady: true,
          hadStartedPlaying: true,
          forceRemount: false,
        })
      ).toBe(false);
    });

    it('remounts when unmounted, forced, unready, or prior video never started', () => {
      expect(
        shouldRemountYouTubeIframe({
          currentSrcId: null,
          isIframeReady: true,
          hadStartedPlaying: true,
          forceRemount: false,
        })
      ).toBe(true);

      expect(
        shouldRemountYouTubeIframe({
          currentSrcId: 'prevVid1234',
          isIframeReady: true,
          hadStartedPlaying: true,
          forceRemount: true,
        })
      ).toBe(true);

      expect(
        shouldRemountYouTubeIframe({
          currentSrcId: 'prevVid1234',
          isIframeReady: false,
          hadStartedPlaying: true,
          forceRemount: false,
        })
      ).toBe(true);

      expect(
        shouldRemountYouTubeIframe({
          currentSrcId: 'prevVid1234',
          isIframeReady: true,
          hadStartedPlaying: false,
          forceRemount: false,
        })
      ).toBe(true);
    });
  });

  describe('isTrackLiveStream', () => {
    it('never flags regular YouTube tracks with missing or 0 duration as live', () => {
      expect(
        isTrackLiveStream({
          source: 'youtube',
          title: 'Best Trance of World',
          currentTime: 0,
          duration: 0,
          trackDurationSecs: 0,
        })
      ).toBe(false);

      expect(
        isTrackLiveStream({
          source: 'youtube',
          title: 'Some New Track',
          currentTime: 9,
          duration: 213,
          trackDurationSecs: undefined,
        })
      ).toBe(false);
    });

    it('detects true live broadcasts, 24/7 radios, and epoch DVR timestamps', () => {
      expect(
        isTrackLiveStream({
          source: 'youtube',
          title: 'Lofi Hip Hop Radio - Beats to Relax/Study to',
          currentTime: 10,
          duration: 0,
          trackDurationSecs: 0,
        })
      ).toBe(true);

      expect(
        isTrackLiveStream({
          source: 'youtube',
          title: 'Chill Vibes 24/7 Stream',
          currentTime: 0,
          duration: 0,
          trackDurationSecs: 0,
        })
      ).toBe(true);

      expect(
        isTrackLiveStream({
          source: 'youtube',
          title: 'Concert',
          currentTime: 90000,
          duration: 0,
          trackDurationSecs: 180,
        })
      ).toBe(true);
    });

    it('excludes recorded live sessions and non-YouTube sources', () => {
      expect(
        isTrackLiveStream({
          source: 'youtube',
          title: 'Artist - Song (Live Session) 24/7',
          currentTime: 90000,
          duration: 0,
          trackDurationSecs: 240,
        })
      ).toBe(false);

      expect(
        isTrackLiveStream({
          source: 'local',
          title: 'Lofi Radio 24/7',
          currentTime: 90000,
          duration: 0,
          trackDurationSecs: 0,
        })
      ).toBe(false);
    });
  });

  describe('Repeat-One fresh-start & seekTo(0) guards', () => {
    it('rejects stale end-of-track currentTime ticks during Repeat-One even when videoId matches', () => {
      expect(
        shouldAcceptYouTubeInfoTime({
          rawCurrentTime: 271.5,
          isVideoConfirmed: true,
          hasMatchingVideoId: true,
          elapsedSinceSwitchMs: 300,
          expectStartNearZero: true,
        })
      ).toBe(false);

      expect(
        shouldAcceptYouTubeInfoTime({
          rawCurrentTime: 0.4,
          isVideoConfirmed: true,
          hasMatchingVideoId: true,
          elapsedSinceSwitchMs: 300,
          expectStartNearZero: true,
        })
      ).toBe(true);
    });

    it('uses seekTo(0) when repeating the same ready video on the same YouTube channel', () => {
      expect(
        shouldUseSeekToZeroForYouTubeRepeat({
          currentSrcId: 'aAkMkVFwAoo',
          targetVideoId: 'aAkMkVFwAoo',
          isIframeReady: true,
          isSameChannel: true,
        })
      ).toBe(true);

      expect(
        shouldUseSeekToZeroForYouTubeRepeat({
          currentSrcId: 'aAkMkVFwAoo',
          targetVideoId: 'dQw4w9WgXcQ',
          isIframeReady: true,
          isSameChannel: true,
        })
      ).toBe(false);

      expect(
        shouldUseSeekToZeroForYouTubeRepeat({
          currentSrcId: 'aAkMkVFwAoo',
          targetVideoId: 'aAkMkVFwAoo',
          isIframeReady: false,
          isSameChannel: true,
        })
      ).toBe(false);
    });
  });
});
