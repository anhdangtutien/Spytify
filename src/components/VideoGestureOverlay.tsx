import React, { useCallback, useEffect, useRef, useState } from 'react';
import { FastForward, Pause, Play, Rewind } from 'lucide-react';
import { LanguageCode, pickLang } from '../locales/i18n';

const SEEK_STEP_SECS = 5;
const DOUBLE_TAP_MS = 260;
const CHAIN_TAP_MS = 450;
const SINGLE_HOLD_DELAY_MS = 340;
const DOUBLE_HOLD_DELAY_MS = 240;
const HOLD_REPEAT_MS = 180;
const MOVE_CANCEL_PX = 18;

type Side = 'left' | 'right';

type HudState =
  | { kind: 'toggle'; nextPlaying: boolean; key: number }
  | { kind: 'seek'; side: Side; delta: number; fast: boolean; key: number }
  | null;

interface VideoGestureOverlayProps {
  isPlaying: boolean;
  getCurrentTime: () => number;
  getDuration: () => number;
  onTogglePlay: () => void;
  onSeek: (targetSecs: number) => void;
  language: LanguageCode;
  disabled?: boolean;
  className?: string;
}

export const VideoGestureOverlay: React.FC<VideoGestureOverlayProps> = ({
  isPlaying,
  getCurrentTime,
  getDuration,
  onTogglePlay,
  onSeek,
  language,
  disabled = false,
  className = '',
}) => {
  const [hud, setHud] = useState<HudState>(null);

  const singleTapTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const holdDelayTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const holdIntervalRef = useRef<ReturnType<typeof setInterval> | null>(null);
  const hudHideTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);

  const activePointerIdRef = useRef<number | null>(null);
  const downPosRef = useRef<{ x: number; y: number } | null>(null);
  const movedTooFarRef = useRef(false);
  const holdActiveRef = useRef(false);
  const handledAsDoubleTapRef = useRef(false);

  const lastTapRef = useRef<{ time: number; side: Side; chained: boolean } | null>(null);
  const seekAnchorRef = useRef<number | null>(null);
  const seekChainSideRef = useRef<Side | null>(null);
  const seekDeltaRef = useRef(0);
  const seekLastAtRef = useRef(0);
  const hudKeyRef = useRef(0);

  const clearTimer = (ref: React.MutableRefObject<ReturnType<typeof setTimeout> | null>) => {
    if (ref.current) {
      clearTimeout(ref.current);
      ref.current = null;
    }
  };

  const clearHoldTimers = useCallback(() => {
    clearTimer(holdDelayTimerRef);
    if (holdIntervalRef.current) {
      clearInterval(holdIntervalRef.current);
      holdIntervalRef.current = null;
    }
  }, []);

  const scheduleHudHide = useCallback((ms: number) => {
    clearTimer(hudHideTimerRef);
    hudHideTimerRef.current = setTimeout(() => {
      setHud(null);
      seekAnchorRef.current = null;
      seekChainSideRef.current = null;
      seekDeltaRef.current = 0;
    }, ms);
  }, []);

  useEffect(() => {
    const abortActiveHold = () => {
      if (activePointerIdRef.current === null && !holdActiveRef.current && !holdIntervalRef.current) return;
      const wasHold = holdActiveRef.current;
      activePointerIdRef.current = null;
      downPosRef.current = null;
      holdActiveRef.current = false;
      handledAsDoubleTapRef.current = false;
      clearHoldTimers();
      if (wasHold) scheduleHudHide(300);
    };
    window.addEventListener('blur', abortActiveHold);
    window.addEventListener('pointerup', abortActiveHold);
    window.addEventListener('pointercancel', abortActiveHold);
    return () => {
      window.removeEventListener('blur', abortActiveHold);
      window.removeEventListener('pointerup', abortActiveHold);
      window.removeEventListener('pointercancel', abortActiveHold);
      clearTimer(singleTapTimerRef);
      clearTimer(hudHideTimerRef);
      clearHoldTimers();
    };
  }, [clearHoldTimers, scheduleHudHide]);

  const applySeekDelta = useCallback(
    (side: Side, fastHold: boolean) => {
      const now = Date.now();
      const maxDur = Math.max(0, getDuration() || 0);
      const step = side === 'right' ? SEEK_STEP_SECS : -SEEK_STEP_SECS;

      const continuingBurst =
        seekChainSideRef.current === side &&
        seekAnchorRef.current !== null &&
        now - seekLastAtRef.current <= 1200;

      const baseTime = continuingBurst
        ? (seekAnchorRef.current as number)
        : Math.max(0, getCurrentTime() || 0);
      const rawNext = baseTime + step;
      const target =
        maxDur > 0 ? Math.min(maxDur, Math.max(0, rawNext)) : Math.max(0, rawNext);

      const nextDelta = continuingBurst ? seekDeltaRef.current + step : step;
      seekAnchorRef.current = target;
      seekChainSideRef.current = side;
      seekDeltaRef.current = nextDelta;
      seekLastAtRef.current = now;

      onSeek(target);

      hudKeyRef.current += 1;
      setHud({
        kind: 'seek',
        side,
        delta: nextDelta,
        fast: fastHold,
        key: hudKeyRef.current,
      });

      if (fastHold) {
        clearTimer(hudHideTimerRef);
      } else {
        scheduleHudHide(650);
      }
    },
    [getCurrentTime, getDuration, onSeek, scheduleHudHide]
  );

  const startHoldRepeat = useCallback(
    (side: Side, delayMs: number, triggerImmediateTickOnEnter: boolean) => {
      clearHoldTimers();
      holdDelayTimerRef.current = setTimeout(() => {
        if (movedTooFarRef.current) return;
        holdActiveRef.current = true;
        if (triggerImmediateTickOnEnter) {
          applySeekDelta(side, true);
        } else {
          hudKeyRef.current += 1;
          setHud({
            kind: 'seek',
            side,
            delta: seekDeltaRef.current || (side === 'right' ? SEEK_STEP_SECS : -SEEK_STEP_SECS),
            fast: true,
            key: hudKeyRef.current,
          });
          clearTimer(hudHideTimerRef);
        }
        holdIntervalRef.current = setInterval(() => {
          applySeekDelta(side, true);
        }, HOLD_REPEAT_MS);
      }, delayMs);
    },
    [applySeekDelta, clearHoldTimers]
  );

  const handlePointerDown = (e: React.PointerEvent<HTMLDivElement>) => {
    if (disabled) return;
    if (e.pointerType === 'mouse' && e.button !== 0) return;

    const rect = e.currentTarget.getBoundingClientRect();
    const side: Side = e.clientX - rect.left < rect.width / 2 ? 'left' : 'right';

    activePointerIdRef.current = e.pointerId;
    downPosRef.current = { x: e.clientX, y: e.clientY };
    movedTooFarRef.current = false;
    holdActiveRef.current = false;
    handledAsDoubleTapRef.current = false;

    try {
      e.currentTarget.setPointerCapture(e.pointerId);
    } catch {}

    const now = Date.now();
    const prevTap = lastTapRef.current;
    const isChainTap =
      prevTap !== null &&
      prevTap.side === side &&
      now - prevTap.time <= (prevTap.chained ? CHAIN_TAP_MS : DOUBLE_TAP_MS);

    if (isChainTap) {
      clearTimer(singleTapTimerRef);
      handledAsDoubleTapRef.current = true;
      applySeekDelta(side, false);
      startHoldRepeat(side, DOUBLE_HOLD_DELAY_MS, false);
    } else {
      startHoldRepeat(side, SINGLE_HOLD_DELAY_MS, true);
    }
  };

  const handlePointerMove = (e: React.PointerEvent<HTMLDivElement>) => {
    if (activePointerIdRef.current !== e.pointerId || !downPosRef.current) return;
    if (holdActiveRef.current) return;
    const dx = e.clientX - downPosRef.current.x;
    const dy = e.clientY - downPosRef.current.y;
    if (Math.hypot(dx, dy) > MOVE_CANCEL_PX) {
      movedTooFarRef.current = true;
      clearHoldTimers();
    }
  };

  const finishPointer = (e: React.PointerEvent<HTMLDivElement>, cancelled: boolean) => {
    if (activePointerIdRef.current !== e.pointerId) return;

    const rect = e.currentTarget.getBoundingClientRect();
    const side: Side = e.clientX - rect.left < rect.width / 2 ? 'left' : 'right';
    const wasHold = holdActiveRef.current;
    const wasDouble = handledAsDoubleTapRef.current;
    const moved = movedTooFarRef.current;

    activePointerIdRef.current = null;
    downPosRef.current = null;
    holdActiveRef.current = false;
    handledAsDoubleTapRef.current = false;
    clearHoldTimers();

    try {
      if (e.currentTarget.hasPointerCapture(e.pointerId)) {
        e.currentTarget.releasePointerCapture(e.pointerId);
      }
    } catch {}

    if (wasHold) {
      lastTapRef.current = null;
      scheduleHudHide(450);
      return;
    }

    if (cancelled || moved) {
      lastTapRef.current = null;
      return;
    }

    const now = Date.now();
    if (wasDouble) {
      lastTapRef.current = { time: now, side, chained: true };
      return;
    }

    lastTapRef.current = { time: now, side, chained: false };
    clearTimer(singleTapTimerRef);
    const nextPlaying = !isPlaying;
    singleTapTimerRef.current = setTimeout(() => {
      singleTapTimerRef.current = null;
      onTogglePlay();
      hudKeyRef.current += 1;
      setHud({ kind: 'toggle', nextPlaying, key: hudKeyRef.current });
      scheduleHudHide(550);
    }, DOUBLE_TAP_MS);
  };

  return (
    <div
      data-video-gesture-overlay="true"
      data-no-drag="true"
      style={{ WebkitAppRegion: 'no-drag' } as any}
      onPointerDown={handlePointerDown}
      onPointerMove={handlePointerMove}
      onPointerUp={(e) => finishPointer(e, false)}
      onLostPointerCapture={(e) => finishPointer(e, true)}
      onPointerCancel={(e) => finishPointer(e, true)}
      onContextMenu={(e) => e.preventDefault()}
      className={`absolute inset-0 z-[6] select-none touch-none cursor-pointer ${className}`}
    >
      {hud?.kind === 'toggle' && (
        <div
          key={hud.key}
          className="pointer-events-none absolute inset-0 flex items-center justify-center"
        >
          <div className="w-12 h-12 rounded-full bg-black/65 backdrop-blur-md border border-white/15 flex items-center justify-center text-white shadow-xl">
            {hud.nextPlaying ? (
              <Play className="w-5 h-5 fill-white ml-0.5" />
            ) : (
              <Pause className="w-5 h-5 fill-white" />
            )}
          </div>
        </div>
      )}

      {hud?.kind === 'seek' && (
        <div className="pointer-events-none absolute inset-0 flex items-center">
          <div
            className={`w-1/2 h-full flex items-center justify-center transition-opacity duration-150 ${
              hud.side === 'left'
                ? 'bg-gradient-to-r from-white/15 to-transparent'
                : 'ml-auto bg-gradient-to-l from-white/15 to-transparent'
            }`}
          >
            <div className="px-3 py-1.5 rounded-full bg-black/70 backdrop-blur-md border border-white/15 text-white shadow-lg flex flex-col items-center gap-0.5">
              <div className="flex items-center gap-1.5 text-xs font-bold tabular-nums">
                {hud.side === 'left' ? (
                  <Rewind className="w-3.5 h-3.5 fill-white" />
                ) : (
                  <FastForward className="w-3.5 h-3.5 fill-white" />
                )}
                <span>{hud.delta > 0 ? `+${hud.delta}s` : `${hud.delta}s`}</span>
              </div>
              {hud.fast && (
                <span className="text-[9px] font-semibold uppercase tracking-wider text-white/80">
                  {pickLang(language, {
                    vi: 'Tua nhanh',
                    en: 'Fast seek',
                    ja: '早送り',
                    zh: '快进',
                    ko: '빠른 탐색',
                  })}
                </span>
              )}
            </div>
          </div>
        </div>
      )}
    </div>
  );
};
