import React, { useEffect, useState } from 'react';
import { SpytifyBrandLogo } from './Icons';

export type SeasonalThemeMode = 'none' | 'christmas';

function readStoredSeasonalTheme(explicit?: SeasonalThemeMode): SeasonalThemeMode {
  if (explicit === 'none' || explicit === 'christmas') {
    return explicit;
  }
  try {
    if (typeof localStorage !== 'undefined') {
      const saved = localStorage.getItem('spytify_seasonal_theme');
      if (saved === 'none' || saved === 'christmas') {
        return saved;
      }
    }
  } catch {}
  return 'christmas';
}

function resolveSplashPalette(
  themeMode: 'dark' | 'light',
  seasonalTheme: SeasonalThemeMode,
  accentColor: string,
  variant: 'app' | 'spyjam'
) {
  const isLight = themeMode === 'light';
  const isChristmas = seasonalTheme === 'christmas';

  if (isChristmas && isLight) {
    return {
      isLight,
      isChristmas,
      bgColor: '#edf2f8',
      bgImage:
        'radial-gradient(ellipse 75% 42% at 50% 0%, rgba(125, 160, 196, 0.22), rgba(220, 38, 38, 0.06) 55%, transparent 80%)',
      haloBg:
        'radial-gradient(circle, rgba(16, 185, 129, 0.16) 0%, rgba(220, 38, 38, 0.1) 48%, transparent 72%)',
      titleColor: '#14222c',
      subtitleColor: '#4c677f',
      trackColor: '#ccd9e7',
      barBackground: `linear-gradient(90deg, #059669, ${accentColor}, #d97706)`,
      dotPrimary: 'rgba(125, 160, 196, 0.55)',
      dotWarm: 'rgba(217, 119, 6, 0.45)',
    };
  }

  if (isChristmas && !isLight) {
    return {
      isLight,
      isChristmas,
      bgColor: '#06110d',
      bgImage:
        'radial-gradient(ellipse 75% 42% at 50% 0%, rgba(16, 185, 129, 0.14), rgba(220, 38, 38, 0.08) 52%, transparent 80%)',
      haloBg:
        'radial-gradient(circle, rgba(16, 185, 129, 0.22) 0%, rgba(220, 38, 38, 0.12) 48%, transparent 72%)',
      titleColor: '#e6f0eb',
      subtitleColor: '#86b59f',
      trackColor: '#173025',
      barBackground: `linear-gradient(90deg, #10b981, ${accentColor}, #fbbf24)`,
      dotPrimary: 'rgba(255, 255, 255, 0.45)',
      dotWarm: 'rgba(251, 191, 36, 0.45)',
    };
  }

  return {
    isLight,
    isChristmas: false,
    bgColor: isLight ? (variant === 'spyjam' ? '#f8fafc' : '#ffffff') : '#09090d',
    bgImage: undefined,
    haloBg: undefined,
    titleColor: isLight ? '#0f172a' : variant === 'spyjam' ? '#f4f4f5' : '#ffffff',
    subtitleColor: isLight ? '#64748b' : '#94a3b8',
    trackColor: isLight ? '#e2e8f0' : 'rgba(255, 255, 255, 0.08)',
    barBackground: accentColor,
    dotPrimary: 'transparent',
    dotWarm: 'transparent',
  };
}

const CHRISTMAS_STAR_DOTS = [
  { top: '14%', left: '18%', size: 4, delay: '0s', warm: false },
  { top: '20%', right: '22%', size: 5, delay: '0.4s', warm: true },
  { top: '28%', left: '34%', size: 3, delay: '0.9s', warm: true },
  { top: '24%', right: '36%', size: 3, delay: '0.2s', warm: false },
  { bottom: '28%', left: '24%', size: 4, delay: '0.6s', warm: false },
  { bottom: '22%', right: '26%', size: 4, delay: '1.1s', warm: true },
  { bottom: '16%', left: '42%', size: 3, delay: '0.3s', warm: false },
];

const ChristmasAmbientParticles: React.FC<{ dotPrimary: string; dotWarm: string }> = ({
  dotPrimary,
  dotWarm,
}) => (
  <div className="absolute inset-0 pointer-events-none overflow-hidden" aria-hidden="true">
    {CHRISTMAS_STAR_DOTS.map((dot, idx) => (
      <span
        key={idx}
        className="absolute rounded-full"
        style={{
          top: dot.top,
          left: dot.left,
          right: dot.right,
          bottom: dot.bottom,
          width: dot.size,
          height: dot.size,
          backgroundColor: dot.warm ? dotWarm : dotPrimary,
          animation: `spytifySplashTwinkle 2.4s ease-in-out ${dot.delay} infinite`,
        }}
      />
    ))}
  </div>
);

interface SplashScreenProps {
  onFinish: () => void;
  themeMode?: 'dark' | 'light';
  seasonalTheme?: SeasonalThemeMode;
  accentColor?: string;
  isSpyJamOnly?: boolean;
}

export const SplashScreen: React.FC<SplashScreenProps> = ({
  onFinish,
  themeMode,
  seasonalTheme,
  accentColor,
  isSpyJamOnly = false,
}) => {
  const effectiveTheme =
    themeMode || ((localStorage.getItem('spytify_theme_mode') as 'dark' | 'light') || 'dark');
  const effectiveSeasonal = readStoredSeasonalTheme(seasonalTheme);
  const effectiveAccent =
    accentColor || localStorage.getItem('spytify_accent_color') || '#ff2a55';
  const palette = resolveSplashPalette(effectiveTheme, effectiveSeasonal, effectiveAccent, 'app');

  const [fadeout, setFadeout] = useState(false);

  useEffect(() => {
    const t1 = setTimeout(() => {
      setFadeout(true);
    }, 400);

    const t2 = setTimeout(() => {
      onFinish();
    }, 650);

    return () => {
      clearTimeout(t1);
      clearTimeout(t2);
    };
  }, [onFinish]);

  return (
    <div
      style={{
        backgroundColor: palette.bgColor,
        backgroundImage: palette.bgImage,
      }}
      className={`fixed inset-0 z-[9999] flex flex-col items-center justify-center select-none transition-all duration-300 ease-out ${
        fadeout ? 'opacity-0 scale-105 pointer-events-none' : 'opacity-100 scale-100'
      }`}
    >
      <style>{`
        @keyframes spytifyDiscordPulse {
          0%, 100% { transform: scale(1) translateY(0px); }
          50% { transform: scale(1.08) translateY(-4px); }
        }
        @keyframes spytifySplashTwinkle {
          0%, 100% { opacity: 0.25; transform: scale(0.85); }
          50% { opacity: 0.9; transform: scale(1.15); }
        }
      `}</style>

      {palette.isChristmas && (
        <ChristmasAmbientParticles dotPrimary={palette.dotPrimary} dotWarm={palette.dotWarm} />
      )}

      {/* Minimalist Discord-style centered breathing logo */}
      <div
        style={{
          animation: 'spytifyDiscordPulse 1.2s ease-in-out infinite',
        }}
        className="relative flex flex-col items-center justify-center"
      >
        {palette.haloBg && (
          <div
            className="absolute -inset-6 rounded-full blur-2xl pointer-events-none"
            style={{ background: palette.haloBg }}
          />
        )}
        <SpytifyBrandLogo
          accentColor={effectiveAccent}
          themeMode={effectiveTheme}
          className="relative w-24 h-24 rounded-3xl"
        />
      </div>

      {/* Simple clean brand label below */}
      {isSpyJamOnly ? (
        <p
          style={{
            color: palette.subtitleColor,
          }}
          className="relative mt-3.5 text-[11px] font-mono font-semibold tracking-widest uppercase"
        >
          Spytify Community
        </p>
      ) : (
        <h1
          style={{
            color: palette.titleColor,
          }}
          className="relative mt-3 text-lg font-extrabold tracking-widest uppercase"
        >
          Spytify
        </h1>
      )}
    </div>
  );
};

interface SpyJamLoadingScreenProps {
  themeMode?: 'dark' | 'light';
  seasonalTheme?: SeasonalThemeMode;
  accentColor?: string;
  fadingOut?: boolean;
  ready?: boolean;
  overlay?: boolean;
}

/**
 * Branded loading screen shown while Spy Jam lazily loads or mounts for the first time.
 */
export const SpyJamLoadingScreen: React.FC<SpyJamLoadingScreenProps> = ({
  themeMode = 'dark',
  seasonalTheme,
  accentColor = '#ff2a55',
  fadingOut = false,
  ready = false,
  overlay = false,
}) => {
  const effectiveSeasonal = readStoredSeasonalTheme(seasonalTheme);
  const palette = resolveSplashPalette(themeMode, effectiveSeasonal, accentColor, 'spyjam');
  const [progress, setProgress] = useState<number>(0.08);

  useEffect(() => {
    if (ready || fadingOut) {
      setProgress(1);
      return;
    }
    const rafId = requestAnimationFrame(() => {
      setProgress((prev) => (prev < 0.78 ? 0.78 : prev));
    });
    return () => cancelAnimationFrame(rafId);
  }, [ready, fadingOut]);

  const effectiveProgress = ready || fadingOut ? 1 : progress;

  return (
    <div
      style={{
        backgroundColor: palette.bgColor,
        backgroundImage: palette.bgImage,
      }}
      className={`${
        overlay ? 'absolute inset-0 z-50' : 'relative flex-1 w-full h-full'
      } flex flex-col items-center justify-center select-none transition-all duration-250 ease-out overflow-hidden ${
        fadingOut ? 'opacity-0 scale-[1.03] pointer-events-none' : 'opacity-100 scale-100'
      }`}
    >
      <style>{`
        @keyframes spyjamLogoBreathe {
          0%, 100% { transform: scale(1) translateY(0px); }
          50% { transform: scale(1.06) translateY(-3px); }
        }
        @keyframes spytifySplashTwinkle {
          0%, 100% { opacity: 0.25; transform: scale(0.85); }
          50% { opacity: 0.9; transform: scale(1.15); }
        }
      `}</style>

      {palette.isChristmas && (
        <ChristmasAmbientParticles dotPrimary={palette.dotPrimary} dotWarm={palette.dotWarm} />
      )}

      <div className="relative" style={{ animation: 'spyjamLogoBreathe 1.4s ease-in-out infinite' }}>
        {palette.haloBg && (
          <div
            className="absolute -inset-6 rounded-full blur-2xl pointer-events-none"
            style={{ background: palette.haloBg }}
          />
        )}
        <SpytifyBrandLogo
          accentColor={accentColor}
          themeMode={themeMode}
          className="relative w-20 h-20 rounded-3xl"
        />
      </div>

      <h2
        style={{ color: palette.titleColor }}
        className="relative mt-3.5 text-base font-sans font-bold tracking-tight"
      >
        Spy Jam
      </h2>

      <div
        style={{ backgroundColor: palette.trackColor }}
        className="relative mt-3 w-28 h-[2px] rounded-full overflow-hidden"
      >
        <div
          className="w-full h-full rounded-full"
          style={{
            background: palette.barBackground,
            transform: `scaleX(${effectiveProgress})`,
            transformOrigin: 'left center',
            transition:
              ready || fadingOut
                ? 'transform 220ms cubic-bezier(0.22, 1, 0.36, 1)'
                : 'transform 550ms cubic-bezier(0.16, 1, 0.3, 1)',
          }}
        />
      </div>
    </div>
  );
};
