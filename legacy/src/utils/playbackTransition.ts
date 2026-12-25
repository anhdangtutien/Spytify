export interface YouTubePauseFilterParams {
  userInitiatedPause: boolean;
  elapsedSinceSwitchMs: number;
  hasStartedPlaying: boolean;
  isVideoConfirmed: boolean;
  isInfoDelivery: boolean;
}

/**
 * Ignores transient YouTube pause packets emitted right after switching/loading
 * a track so the Play/Pause state and timer do not flicker.
 */
export function shouldIgnoreYouTubePauseEvent(params: YouTubePauseFilterParams): boolean {
  if (params.userInitiatedPause) {
    return false;
  }

  if (params.isInfoDelivery) {
    return (
      params.elapsedSinceSwitchMs < 1800 ||
      !params.hasStartedPlaying ||
      !params.isVideoConfirmed
    );
  }

  return params.elapsedSinceSwitchMs < 1200;
}

export interface YouTubeInfoTimeParams {
  rawCurrentTime: number;
  isVideoConfirmed: boolean;
  hasMatchingVideoId: boolean;
  elapsedSinceSwitchMs: number;
  expectStartNearZero?: boolean;
}

/**
 * Filters out stale currentTime ticks emitted by a previous YouTube video
 * (or pre-restart end-of-track ticks during Repeat-One) while switching to 0:00.
 */
export function shouldAcceptYouTubeInfoTime(params: YouTubeInfoTimeParams): boolean {
  if (
    params.expectStartNearZero &&
    params.elapsedSinceSwitchMs < 3500 &&
    params.rawCurrentTime > 3.0
  ) {
    return false;
  }

  if (params.hasMatchingVideoId || params.isVideoConfirmed) {
    return true;
  }

  if (params.elapsedSinceSwitchMs < 450 && params.rawCurrentTime > 0) {
    return false;
  }

  if (params.elapsedSinceSwitchMs < 4000 && params.rawCurrentTime > 1.0) {
    return false;
  }

  return true;
}

export interface YouTubeConfirmFromTimeParams {
  rawCurrentTime: number;
  elapsedSinceSwitchMs: number;
  hasMatchingVideoId: boolean;
}

/**
 * Determines whether a YouTube infoDelivery packet confirms the newly requested video.
 */
export function canConfirmYouTubeVideoFromTime(params: YouTubeConfirmFromTimeParams): boolean {
  if (params.hasMatchingVideoId) {
    return true;
  }

  return (
    params.rawCurrentTime > 0 &&
    params.rawCurrentTime <= 1.5 &&
    params.elapsedSinceSwitchMs >= 450
  );
}

export interface YouTubeRemountParams {
  currentSrcId: string | null;
  isIframeReady: boolean;
  hadStartedPlaying: boolean;
  forceRemount: boolean;
}

/**
 * Reuses an already-mounted and ready YouTube iframe via loadVideoById
 * instead of unmounting/remounting the DOM node when the previous video played cleanly.
 */
export function shouldRemountYouTubeIframe(params: YouTubeRemountParams): boolean {
  return (
    !params.currentSrcId ||
    params.forceRemount ||
    !params.isIframeReady ||
    !params.hadStartedPlaying
  );
}

/**
 * Uses seekTo(0) + playVideo instead of loadVideoById when repeating the exact
 * same ready video on the same YouTube iframe channel.
 */
export function shouldUseSeekToZeroForYouTubeRepeat(params: {
  currentSrcId: string | null;
  targetVideoId: string;
  isIframeReady: boolean;
  isSameChannel: boolean;
}): boolean {
  return (
    params.isSameChannel &&
    params.isIframeReady &&
    Boolean(params.currentSrcId) &&
    Boolean(params.targetVideoId) &&
    params.currentSrcId === params.targetVideoId
  );
}

export interface LiveStreamCheckParams {
  source?: string;
  title?: string;
  currentTime: number;
  duration: number;
  trackDurationSecs?: number | null;
}

/**
 * Detects whether a track is a live broadcast without falsely flagging regular
 * YouTube tracks that have missing or uninitialized metadata duration.
 */
export function isTrackLiveStream(params: LiveStreamCheckParams): boolean {
  if (params.source !== 'youtube') {
    return false;
  }

  const lowerTitle = (params.title || '').toLowerCase();
  const isRecordedSession =
    lowerTitle.includes('live lounge') ||
    lowerTitle.includes('live session') ||
    lowerTitle.includes('live at') ||
    lowerTitle.includes('live in') ||
    lowerTitle.includes('live acoustic') ||
    lowerTitle.includes('live version') ||
    lowerTitle.includes('live performance') ||
    lowerTitle.includes('live cover');

  if (isRecordedSession) {
    return false;
  }

  if (params.currentTime > 86400) {
    return true;
  }

  if (
    lowerTitle.includes('24/7') ||
    lowerTitle.includes('trực tiếp') ||
    lowerTitle.includes('livestream') ||
    lowerTitle.includes('live stream') ||
    lowerTitle.includes('live radio') ||
    lowerTitle.includes('hip hop radio') ||
    lowerTitle.includes('lofi radio') ||
    lowerTitle.includes('chill radio')
  ) {
    return true;
  }

  if (lowerTitle.includes('radio')) {
    const hasValidTrackDur =
      typeof params.trackDurationSecs === 'number' &&
      params.trackDurationSecs > 0 &&
      params.trackDurationSecs <= 7200;
    const hasValidActiveDur =
      params.duration > 0 &&
      params.duration <= 7200;

    if (!hasValidTrackDur && !hasValidActiveDur) {
      return true;
    }
  }

  return false;
}
