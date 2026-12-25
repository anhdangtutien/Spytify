import React, { useEffect, useRef } from 'react';
import {
  Mic,
  MicOff,
  Headphones,
  VolumeX,
  Video,
  VideoOff,
  Monitor,
  MonitorOff,
  Tv,
  Sliders,
  PhoneOff,
  PhoneCall,
} from 'lucide-react';
import { LanguageCode, pickLang } from '../locales/i18n';
import { getEqualizerAnalyser } from '../services/equalizer';
import { DmCallWaitMode } from '../utils/dmCallLifecycle';
import {
  computeCallRingPulse,
  sampleFrequencyEnergy,
  synthesizeMusicBeat,
} from '../utils/callAudioPulse';

export interface PrivateCallStageProps {
  selfName: string;
  selfAvatar?: string | null;
  isMuted: boolean;
  isDeafened: boolean;
  isUserSpeaking: boolean;
  friendName: string;
  friendAvatar?: string | null;
  friendStatusBadge?: React.ReactNode;
  isFriendConnected: boolean;
  isFriendSpeaking: boolean;
  waitMode?: DmCallWaitMode;
  dmCallCountdown?: number;
  onRecallFriend?: () => void;
  isCameraOn: boolean;
  localCameraStream: MediaStream | null;
  onBindLocalVideo?: (el: HTMLVideoElement | null) => void;
  remoteCameraStream?: MediaStream | null;
  canShareScreen: boolean;
  isScreenSharing: boolean;
  isWatchPartyActive: boolean;
  isPlaying: boolean;
  micAnalyser: AnalyserNode | null;
  isLight: boolean;
  accentColor: string;
  language: LanguageCode;
  compactMode: boolean;
  middleSlot?: React.ReactNode;
  renderAvatar: (name: string, avatar?: string | null) => React.ReactNode;
  onToggleMute: () => void;
  onToggleDeafen: () => void;
  onToggleCamera: () => void;
  onToggleScreenShare: () => void;
  onToggleWatchParty: () => void;
  onOpenAudioSettings: () => void;
  onHangUp: () => void;
}

const DISCORD_VOICE_GREEN = '#23a55a';
const RINGING_AMBER = '#f59e0b';

function withColorAlpha(color: string, alpha: number): string {
  const cleanAlpha = Math.min(1, Math.max(0, alpha));
  const trimmed = (color || '').trim();
  if (/^#[0-9a-fA-F]{6}$/.test(trimmed)) {
    const r = parseInt(trimmed.slice(1, 3), 16);
    const g = parseInt(trimmed.slice(3, 5), 16);
    const b = parseInt(trimmed.slice(5, 7), 16);
    return `rgba(${r}, ${g}, ${b}, ${cleanAlpha})`;
  }
  return trimmed || `rgba(35, 165, 90, ${cleanAlpha})`;
}

export const PrivateCallStage: React.FC<PrivateCallStageProps> = ({
  selfName,
  selfAvatar,
  isMuted,
  isDeafened,
  isUserSpeaking,
  friendName,
  friendAvatar,
  friendStatusBadge,
  isFriendConnected,
  isFriendSpeaking,
  waitMode,
  onRecallFriend,
  isCameraOn,
  localCameraStream,
  onBindLocalVideo,
  remoteCameraStream,
  canShareScreen,
  isScreenSharing,
  isWatchPartyActive,
  isPlaying,
  micAnalyser,
  isLight,
  accentColor,
  language,
  compactMode,
  middleSlot,
  renderAvatar,
  onToggleMute,
  onToggleDeafen,
  onToggleCamera,
  onToggleScreenShare,
  onToggleWatchParty,
  onOpenAudioSettings,
  onHangUp,
}) => {
  const selfHaloRef = useRef<HTMLDivElement | null>(null);
  const selfCircleRef = useRef<HTMLDivElement | null>(null);
  const friendHaloRef = useRef<HTMLDivElement | null>(null);
  const friendCircleRef = useRef<HTMLDivElement | null>(null);

  const musicBinsRef = useRef<Uint8Array<ArrayBuffer> | null>(null);
  const micBinsRef = useRef<Uint8Array<ArrayBuffer> | null>(null);

  const liveStateRef = useRef({
    isPlaying,
    isMuted,
    isUserSpeaking,
    isFriendConnected,
    isFriendSpeaking,
    micAnalyser,
    accentColor,
    isLight,
  });
  liveStateRef.current = {
    isPlaying,
    isMuted,
    isUserSpeaking,
    isFriendConnected,
    isFriendSpeaking,
    micAnalyser,
    accentColor,
    isLight,
  };

  useEffect(() => {
    if (compactMode) return;

    let animId = 0;
    let musicEnergy = 0;
    let musicBass = 0;
    let selfVoice = 0;
    let friendVoice = 0;

    const applyVisuals = (
      haloEl: HTMLDivElement | null,
      circleEl: HTMLDivElement | null,
      visual: ReturnType<typeof computeCallRingPulse>,
      ringHex: string,
      lightMode: boolean
    ) => {
      const idleBorder = lightMode ? 'rgba(15, 23, 42, 0.16)' : 'rgba(255, 255, 255, 0.14)';

      if (haloEl) {
        haloEl.style.transform = `scale(${visual.ringScale})`;
        haloEl.style.opacity = String(visual.ringOpacity);
        haloEl.style.borderColor =
          visual.mode === 'idle' ? 'transparent' : withColorAlpha(ringHex, Math.max(0.4, visual.ringOpacity));
        haloEl.style.boxShadow =
          visual.glowBlurPx > 0
            ? `0 0 ${visual.glowBlurPx}px ${withColorAlpha(ringHex, visual.glowOpacity)}`
            : 'none';
      }

      if (circleEl) {
        circleEl.style.transform = `scale(${visual.avatarScale})`;
        circleEl.style.borderWidth = `${visual.borderWidthPx}px`;
        circleEl.style.borderColor =
          visual.mode === 'idle' ? idleBorder : ringHex;
        circleEl.style.boxShadow =
          visual.isActive || visual.mode === 'ringing'
            ? `0 0 ${Math.round(visual.glowBlurPx * 0.75)}px ${withColorAlpha(ringHex, visual.glowOpacity * 0.85)}`
            : 'none';
      }
    };

    const tick = (now: number) => {
      animId = requestAnimationFrame(tick);
      if (
        typeof document !== 'undefined' &&
        (document.hidden || document.documentElement.classList.contains('app-minimized'))
      ) {
        return;
      }

      const st = liveStateRef.current;

      // 1. Sample global Equalizer analyser (or synthesize 124 BPM beat if CORS/native audio)
      let targetMusicEnergy = 0;
      let targetMusicBass = 0;
      if (st.isPlaying) {
        let sampledActive = false;
        try {
          const eqAnalyser = getEqualizerAnalyser();
          if (eqAnalyser) {
            if (!musicBinsRef.current || musicBinsRef.current.length !== eqAnalyser.frequencyBinCount) {
              musicBinsRef.current = new Uint8Array(new ArrayBuffer(eqAnalyser.frequencyBinCount));
            }
            eqAnalyser.getByteFrequencyData(musicBinsRef.current);
            const sampled = sampleFrequencyEnergy(musicBinsRef.current);
            if (sampled.active) {
              sampledActive = true;
              targetMusicEnergy = sampled.energy;
              targetMusicBass = sampled.bass;
            }
          }
        } catch {
          // Safe fallback to beat synthesis when Web Audio analyser is unavailable
        }

        if (!sampledActive) {
          const synth = synthesizeMusicBeat(now / 1000);
          targetMusicEnergy = synth.energy;
          targetMusicBass = synth.bass;
        }
      }

      musicEnergy +=
        (targetMusicEnergy - musicEnergy) * (targetMusicEnergy > musicEnergy ? 0.38 : 0.12);
      musicBass +=
        (targetMusicBass - musicBass) * (targetMusicBass > musicBass ? 0.38 : 0.12);

      // 2. Sample local microphone analyser when unmuted
      let targetSelfVoice = 0;
      if (!st.isMuted) {
        if (st.micAnalyser) {
          try {
            if (!micBinsRef.current || micBinsRef.current.length !== st.micAnalyser.frequencyBinCount) {
              micBinsRef.current = new Uint8Array(new ArrayBuffer(st.micAnalyser.frequencyBinCount));
            }
            st.micAnalyser.getByteFrequencyData(micBinsRef.current);
            const micSample = sampleFrequencyEnergy(micBinsRef.current);
            targetSelfVoice = Math.max(micSample.energy, st.isUserSpeaking ? 0.56 : 0);
          } catch {
            targetSelfVoice = st.isUserSpeaking ? 0.56 : 0;
          }
        } else if (st.isUserSpeaking) {
          targetSelfVoice = 0.56;
        }
      }
      selfVoice +=
        (targetSelfVoice - selfVoice) * (targetSelfVoice > selfVoice ? 0.42 : 0.16);

      // 3. Smooth friend speaking envelope
      const timeSec = now / 1000;
      const targetFriendVoice =
        st.isFriendConnected && st.isFriendSpeaking
          ? 0.48 + 0.32 * (0.5 + 0.5 * Math.sin(timeSec * 14 + Math.sin(timeSec * 5)))
          : 0;
      friendVoice +=
        (targetFriendVoice - friendVoice) * (targetFriendVoice > friendVoice ? 0.4 : 0.15);

      const selfVisual = computeCallRingPulse({
        voiceLevel: selfVoice,
        musicEnergy,
        musicBass,
        isSpeaking: !st.isMuted && st.isUserSpeaking,
        isPlaying: st.isPlaying,
      });

      const friendVisual = computeCallRingPulse({
        voiceLevel: friendVoice,
        musicEnergy,
        musicBass,
        isSpeaking: st.isFriendConnected && st.isFriendSpeaking,
        isPlaying: st.isPlaying && st.isFriendConnected,
        isRinging: !st.isFriendConnected,
      });

      const resolveRingHex = (mode: ReturnType<typeof computeCallRingPulse>['mode']) => {
        if (mode === 'voice') return DISCORD_VOICE_GREEN;
        if (mode === 'music') return st.accentColor || DISCORD_VOICE_GREEN;
        if (mode === 'ringing') return RINGING_AMBER;
        return DISCORD_VOICE_GREEN;
      };

      applyVisuals(
        selfHaloRef.current,
        selfCircleRef.current,
        selfVisual,
        resolveRingHex(selfVisual.mode),
        st.isLight
      );
      applyVisuals(
        friendHaloRef.current,
        friendCircleRef.current,
        friendVisual,
        resolveRingHex(friendVisual.mode),
        st.isLight
      );
    };

    animId = requestAnimationFrame(tick);
    return () => {
      cancelAnimationFrame(animId);
    };
  }, [compactMode]);

  const pillSurfaceClass = isLight
    ? 'bg-white/95 border-slate-200 shadow-md'
    : 'bg-[#111216]/95 border-white/[0.08] shadow-xl';

  const neutralBtnClass = isLight
    ? 'bg-slate-100 hover:bg-slate-200 text-slate-800'
    : 'bg-[#1b1c22] hover:bg-[#272830] text-zinc-200 hover:text-white';

  const muteTitle = isMuted
    ? pickLang(language, {
        vi: 'Bật Mic',
        en: 'Unmute Mic',
        ja: 'マイクをオン',
        zh: '打开麦克风',
        ko: '마이크 켜기',
      })
    : pickLang(language, {
        vi: 'Tắt Mic',
        en: 'Mute Mic',
        ja: 'マイクをミュート',
        zh: '静音麦克风',
        ko: '마이크 음소거',
      });

  const deafenTitle = isDeafened
    ? pickLang(language, {
        vi: 'Bật Loa',
        en: 'Undeafen',
        ja: '音声をオン',
        zh: '取消静音',
        ko: '헤드셋 음소거 해제',
      })
    : pickLang(language, {
        vi: 'Tắt Loa',
        en: 'Deafen',
        ja: 'スピーカーをミュート',
        zh: '关闭声音',
        ko: '헤드셋 음소거',
      });

  const cameraTitle = isCameraOn
    ? pickLang(language, {
        vi: 'Tắt Camera',
        en: 'Turn Off Camera',
        ja: 'カメラをオフ',
        zh: '关闭摄像头',
        ko: '카메라 끄기',
      })
    : pickLang(language, {
        vi: 'Bật Camera',
        en: 'Turn On Camera',
        ja: 'カメラをオン',
        zh: '开启摄像头',
        ko: '카메라 켜기',
      });

  const screenTitle = isScreenSharing
    ? pickLang(language, {
        vi: 'Dừng chia sẻ màn hình',
        en: 'Stop Screen Share',
        ja: '画面共有を停止',
        zh: '停止共享屏幕',
        ko: '화면 공유 중지',
      })
    : pickLang(language, {
        vi: 'Chia sẻ màn hình',
        en: 'Share Screen',
        ja: '画面を共有',
        zh: '共享屏幕',
        ko: '화면 공유',
      });

  const watchPartyTitle = isWatchPartyActive
    ? pickLang(language, {
        vi: 'Đóng Watch Party',
        en: 'Close Watch Party',
        ja: 'Watch Partyを閉じる',
        zh: '关闭一起看',
        ko: '워치 파티 닫기',
      })
    : pickLang(language, {
        vi: 'Xem YouTube chung (Watch Party)',
        en: 'Watch YouTube Together',
        ja: '一緒にYouTubeを見る',
        zh: '一起看 YouTube',
        ko: 'YouTube 함께 보기',
      });

  const audioSettingsTitle = pickLang(language, {
    vi: 'Cài đặt Mic & Loa',
    en: 'Mic & Speaker Settings',
    ja: 'マイク・スピーカー設定',
    zh: '麦克风与扬声器设置',
    ko: '마이크 및 스피커 설정',
  });

  const hangUpTitle = pickLang(language, {
    vi: 'Ngắt cuộc gọi',
    en: 'Disconnect',
    ja: '通話を切断',
    zh: '挂断通话',
    ko: '통화 종료',
  });

  const resolvedWaitMode: DmCallWaitMode =
    waitMode ?? (isFriendConnected ? 'connected' : 'ringing');
  const isWaitingReconnect = resolvedWaitMode === 'reconnecting';

  const recallLabel = pickLang(language, {
    vi: 'Gọi lại',
    en: 'Call again',
    ja: '再発信',
    zh: '回拨',
    ko: '다시 걸기',
  });

  return (
    <div className="w-full flex flex-col items-center gap-4">
      {!compactMode && (
        <div className="w-full flex flex-col items-center gap-3 py-1">
          <div className="flex items-center justify-center">
            {/* Self Participant */}
            <div className="flex flex-col items-center gap-2 min-w-0">
              {isCameraOn ? (
                <div
                  className="w-44 sm:w-52 aspect-[4/3] rounded-2xl overflow-hidden border-2 bg-black relative shadow-lg transition-colors"
                  style={{
                    borderColor:
                      isUserSpeaking && !isMuted
                        ? DISCORD_VOICE_GREEN
                        : isPlaying
                        ? accentColor
                        : isLight
                        ? 'rgba(15,23,42,0.18)'
                        : 'rgba(255,255,255,0.2)',
                  }}
                >
                  <video
                    ref={(el) => {
                      onBindLocalVideo?.(el);
                      if (el && localCameraStream && el.srcObject !== localCameraStream) {
                        el.srcObject = localCameraStream;
                        el.play().catch(() => {});
                      }
                    }}
                    autoPlay
                    playsInline
                    muted
                    className="w-full h-full object-cover -scale-x-100"
                  />
                  {isMuted && (
                    <span className="absolute bottom-2 right-2 w-6 h-6 rounded-full bg-[#da373c] text-white flex items-center justify-center border-2 border-black">
                      <MicOff className="w-3 h-3" />
                    </span>
                  )}
                </div>
              ) : (
                <div className="relative flex items-center justify-center w-20 h-20 sm:w-24 sm:h-24">
                  <div
                    ref={selfHaloRef}
                    aria-hidden="true"
                    className="absolute inset-0 rounded-full border-2 pointer-events-none will-change-transform"
                    style={{ opacity: 0 }}
                  />
                  <div
                    ref={selfCircleRef}
                    className={`relative w-full h-full rounded-full overflow-hidden flex items-center justify-center font-black text-2xl border-2 will-change-transform ${
                      isLight ? 'bg-slate-200 text-slate-900' : 'bg-[#161622] text-white'
                    }`}
                  >
                    {renderAvatar(selfName, selfAvatar)}
                  </div>
                  {isMuted && (
                    <span
                      className={`absolute bottom-0 right-0 z-10 w-6 h-6 rounded-full bg-[#da373c] text-white flex items-center justify-center border-2 ${
                        isLight ? 'border-slate-100' : 'border-[#090a0f]'
                      }`}
                    >
                      <MicOff className="w-3 h-3" />
                    </span>
                  )}
                </div>
              )}

              <span
                className={`text-xs font-semibold truncate max-w-[112px] ${
                  isLight ? 'text-slate-800' : 'text-zinc-200'
                }`}
              >
                {selfName}
              </span>
            </div>

            {/* Friend Participant */}
            <div
              aria-hidden={isWaitingReconnect || undefined}
              className={`flex flex-col items-center gap-2 min-w-0 transition-all duration-300 ease-out origin-center ${
                isWaitingReconnect
                  ? 'max-w-0 ml-0 opacity-0 scale-50 pointer-events-none overflow-hidden'
                  : 'max-w-[240px] ml-5 sm:ml-7 opacity-100 scale-100'
              }`}
            >
              {remoteCameraStream ? (
                <div
                  className="w-44 sm:w-52 aspect-[4/3] rounded-2xl overflow-hidden border-2 bg-black relative shadow-lg transition-colors"
                  style={{
                    borderColor:
                      isFriendConnected && isFriendSpeaking
                        ? DISCORD_VOICE_GREEN
                        : isPlaying && isFriendConnected
                        ? accentColor
                        : isLight
                        ? 'rgba(15,23,42,0.18)'
                        : 'rgba(255,255,255,0.2)',
                  }}
                >
                  <video
                    ref={(el) => {
                      if (el && el.srcObject !== remoteCameraStream) {
                        el.srcObject = remoteCameraStream;
                        el.play().catch(() => {});
                      }
                    }}
                    autoPlay
                    playsInline
                    className="w-full h-full object-cover"
                    aria-label={`${friendName} camera`}
                  />
                </div>
              ) : (
                <div className="relative flex items-center justify-center w-20 h-20 sm:w-24 sm:h-24">
                  <div
                    ref={friendHaloRef}
                    aria-hidden="true"
                    className="absolute inset-0 rounded-full border-2 pointer-events-none will-change-transform"
                    style={{ opacity: 0 }}
                  />
                  <div
                    ref={friendCircleRef}
                    className={`relative w-full h-full rounded-full overflow-hidden flex items-center justify-center font-black text-2xl border-2 will-change-transform ${
                      isLight ? 'bg-slate-200 text-slate-900' : 'bg-[#161622] text-white'
                    }`}
                  >
                    {renderAvatar(friendName, friendAvatar)}
                  </div>
                  {friendStatusBadge}
                </div>
              )}

              <span
                className={`text-xs font-semibold truncate max-w-[112px] ${
                  isLight ? 'text-slate-800' : 'text-zinc-200'
                }`}
              >
                {friendName}
              </span>
            </div>
          </div>
        </div>
      )}

      {middleSlot}

      {/* Discord-style Grouped Control Bar */}
      <div className="flex items-center justify-center flex-wrap gap-2.5">
        {/* Pill 1: Mic, Deafen, Camera */}
        <div className={`rounded-2xl p-1.5 border flex items-center gap-1 ${pillSurfaceClass}`}>
          <button
            type="button"
            onClick={onToggleMute}
            className={`w-10 h-10 rounded-xl flex items-center justify-center cursor-pointer transition-colors ${
              isMuted
                ? 'bg-[#da373c] hover:bg-[#ef4444] text-white'
                : neutralBtnClass
            }`}
            title={muteTitle}
            aria-label={muteTitle}
          >
            {isMuted ? <MicOff className="w-[18px] h-[18px]" /> : <Mic className="w-[18px] h-[18px]" />}
          </button>

          <button
            type="button"
            onClick={onToggleDeafen}
            className={`w-10 h-10 rounded-xl flex items-center justify-center cursor-pointer transition-colors ${
              isDeafened
                ? 'bg-[#da373c] hover:bg-[#ef4444] text-white'
                : neutralBtnClass
            }`}
            title={deafenTitle}
            aria-label={deafenTitle}
          >
            {isDeafened ? (
              <VolumeX className="w-[18px] h-[18px]" />
            ) : (
              <Headphones className="w-[18px] h-[18px]" />
            )}
          </button>

          <button
            type="button"
            onClick={onToggleCamera}
            className={`w-10 h-10 rounded-xl flex items-center justify-center cursor-pointer transition-colors ${
              isCameraOn
                ? 'bg-white hover:bg-zinc-200 text-black'
                : neutralBtnClass
            }`}
            title={cameraTitle}
            aria-label={cameraTitle}
          >
            {isCameraOn ? (
              <Video className="w-[18px] h-[18px]" />
            ) : (
              <VideoOff className="w-[18px] h-[18px]" />
            )}
          </button>
        </div>

        {/* Pill 2: Screen Share, Watch Party, Recall (when waiting), Audio Settings */}
        <div className={`rounded-2xl p-1.5 border flex items-center gap-1 ${pillSurfaceClass}`}>
          {isWaitingReconnect && onRecallFriend && (
            <button
              type="button"
              onClick={onRecallFriend}
              className="w-10 h-10 rounded-xl bg-[#23a55a] hover:bg-[#1e924f] text-white flex items-center justify-center cursor-pointer transition-colors"
              title={recallLabel}
              aria-label={recallLabel}
            >
              <PhoneCall className="w-[18px] h-[18px]" />
            </button>
          )}
          {(canShareScreen || isScreenSharing) && (
            <button
              type="button"
              onClick={onToggleScreenShare}
              className={`w-10 h-10 rounded-xl flex items-center justify-center cursor-pointer transition-colors ${
                isScreenSharing
                  ? 'bg-white hover:bg-zinc-200 text-black'
                  : neutralBtnClass
              }`}
              title={screenTitle}
              aria-label={screenTitle}
            >
              {isScreenSharing ? (
                <MonitorOff className="w-[18px] h-[18px]" />
              ) : (
                <Monitor className="w-[18px] h-[18px]" />
              )}
            </button>
          )}

          <button
            type="button"
            onClick={onToggleWatchParty}
            className={`w-10 h-10 rounded-xl flex items-center justify-center cursor-pointer transition-colors ${
              isWatchPartyActive
                ? 'bg-white hover:bg-zinc-200 text-black'
                : neutralBtnClass
            }`}
            title={watchPartyTitle}
            aria-label={watchPartyTitle}
          >
            <Tv className="w-[18px] h-[18px]" />
          </button>

          <button
            type="button"
            onClick={onOpenAudioSettings}
            className={`w-10 h-10 rounded-xl flex items-center justify-center cursor-pointer transition-colors ${neutralBtnClass}`}
            title={audioSettingsTitle}
            aria-label={audioSettingsTitle}
          >
            <Sliders className="w-[18px] h-[18px]" />
          </button>
        </div>

        {/* Pill 3: Discord Red Hang-Up Button */}
        <button
          type="button"
          onClick={onHangUp}
          className="h-[52px] px-6 rounded-2xl bg-[#da373c] hover:bg-[#ef4444] text-white shadow-lg flex items-center justify-center cursor-pointer transition-colors"
          title={hangUpTitle}
          aria-label={hangUpTitle}
        >
          <PhoneOff className="w-5 h-5" />
        </button>
      </div>
    </div>
  );
};
