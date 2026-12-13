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

function getGlassLogoTileStyle(isLight: boolean): React.CSSProperties {
  return {
    background: isLight ? 'rgba(255, 255, 255, 0.58)' : 'rgba(255, 255, 255, 0.08)',
    border: isLight ? '1px solid rgba(255, 255, 255, 0.85)' : '1px solid rgba(255, 255, 255, 0.20)',
    boxShadow: isLight
      ? 'inset 0 1px 0 rgba(255, 255, 255, 0.96), 0 16px 36px rgba(15, 23, 42, 0.12)'
      : 'inset 0 1px 0 rgba(255, 255, 255, 0.28), 0 18px 40px rgba(0, 0, 0, 0.45)',
    backdropFilter: 'blur(20px) saturate(180%)',
    WebkitBackdropFilter: 'blur(20px) saturate(180%)',
  };
}

function readStoredLiquidGlass(explicit?: boolean): boolean {
  if (typeof explicit === 'boolean') {
    return explicit;
  }
  try {
    if (typeof localStorage !== 'undefined') {
      return localStorage.getItem('spytify_liquid_glass') === '1';
    }
  } catch {}
  return false;
}

function resolveSplashPalette(
  themeMode: 'dark' | 'light',
  seasonalTheme: SeasonalThemeMode,
  accentColor: string,
  variant: 'app' | 'spyjam',
  liquidGlass = false
) {
  const isLight = themeMode === 'light';
  const isChristmas = seasonalTheme === 'christmas';

  if (variant === 'spyjam' && liquidGlass && !isChristmas) {
    return isLight
      ? {
          isLight,
          isChristmas: false,
          isGlass: true,
          bgColor: 'var(--lg-loading-bg, rgba(232, 239, 250, 0.56))',
          bgImage:
            'radial-gradient(ellipse 68% 50% at 24% 20%, rgba(56, 189, 248, 0.22), transparent 64%), radial-gradient(ellipse 62% 48% at 78% 80%, rgba(168, 85, 247, 0.14), transparent 64%)',
          haloBg:
            'radial-gradient(circle, rgba(56, 189, 248, 0.26) 0%, rgba(255, 255, 255, 0.65) 48%, transparent 72%)',
          backdropFilter: 'blur(26px) saturate(185%)',
          titleColor: '#0f172a',
          subtitleColor: '#475569',
          trackColor: 'rgba(15, 23, 42, 0.12)',
          barBackground: accentColor,
          dotPrimary: 'transparent',
          dotWarm: 'transparent',
        }
      : {
          isLight,
          isChristmas: false,
          isGlass: true,
          bgColor: 'var(--lg-loading-bg, rgba(8, 11, 20, 0.46))',
          bgImage:
            'radial-gradient(ellipse 68% 50% at 24% 20%, rgba(56, 189, 248, 0.16), transparent 64%), radial-gradient(ellipse 62% 48% at 78% 80%, rgba(168, 85, 247, 0.14), transparent 64%)',
          haloBg:
            'radial-gradient(circle, rgba(56, 189, 248, 0.30) 0%, rgba(168, 85, 247, 0.16) 48%, transparent 72%)',
          backdropFilter: 'blur(26px) saturate(185%)',
          titleColor: '#f8fafc',
          subtitleColor: '#94a3b8',
          trackColor: 'rgba(255, 255, 255, 0.14)',
          barBackground: accentColor,
          dotPrimary: 'transparent',
          dotWarm: 'transparent',
        };
  }

  if (variant === 'spyjam') {
    return {
      isLight,
      isChristmas: false,
      isGlass: false,
      bgColor: isLight ? '#f8fafc' : '#050505',
      bgImage: undefined,
      haloBg: undefined,
      backdropFilter: undefined,
      titleColor: isLight ? '#0f172a' : '#f4f4f5',
      subtitleColor: isLight ? '#64748b' : '#71717a',
      trackColor: isLight ? '#e2e8f0' : 'rgba(255, 255, 255, 0.08)',
      barBackground: accentColor,
      dotPrimary: 'transparent',
      dotWarm: 'transparent',
    };
  }

  if (liquidGlass && !isChristmas && isLight) {
    return {
      isLight,
      isChristmas: false,
      isGlass: true,
      bgColor: '#e8effa',
      bgImage:
        'radial-gradient(ellipse 70% 48% at 25% 15%, rgba(56, 189, 248, 0.24), transparent 65%), radial-gradient(ellipse 65% 45% at 80% 80%, rgba(168, 85, 247, 0.16), transparent 65%)',
      haloBg:
        'radial-gradient(circle, rgba(56, 189, 248, 0.28) 0%, rgba(255, 255, 255, 0.6) 45%, transparent 72%)',
      backdropFilter: undefined,
      titleColor: '#0f172a',
      subtitleColor: '#475569',
      trackColor: 'rgba(15, 23, 42, 0.12)',
      barBackground: `linear-gradient(90deg, #38bdf8, ${accentColor}, #a855f7)`,
      dotPrimary: 'transparent',
      dotWarm: 'transparent',
    };
  }

  if (liquidGlass && !isChristmas && !isLight) {
    return {
      isLight,
      isChristmas: false,
      isGlass: true,
      bgColor: '#080b14',
      bgImage:
        'radial-gradient(ellipse 70% 48% at 22% 18%, rgba(56, 189, 248, 0.20), transparent 65%), radial-gradient(ellipse 65% 45% at 78% 82%, rgba(168, 85, 247, 0.18), transparent 65%)',
      haloBg:
        'radial-gradient(circle, rgba(56, 189, 248, 0.28) 0%, rgba(168, 85, 247, 0.16) 48%, transparent 72%)',
      backdropFilter: undefined,
      titleColor: '#f8fafc',
      subtitleColor: '#94a3b8',
      trackColor: 'rgba(255, 255, 255, 0.14)',
      barBackground: `linear-gradient(90deg, #38bdf8, ${accentColor}, #c084fc)`,
      dotPrimary: 'transparent',
      dotWarm: 'transparent',
    };
  }

  if (isChristmas && isLight) {
    return {
      isLight,
      isChristmas,
      isGlass: false,
      bgColor: '#edf2f8',
      bgImage:
        'radial-gradient(ellipse 75% 42% at 50% 0%, rgba(125, 160, 196, 0.22), rgba(220, 38, 38, 0.06) 55%, transparent 80%)',
      haloBg:
        'radial-gradient(circle, rgba(16, 185, 129, 0.16) 0%, rgba(220, 38, 38, 0.1) 48%, transparent 72%)',
      backdropFilter: undefined,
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
      isGlass: false,
      bgColor: '#06110d',
      bgImage:
        'radial-gradient(ellipse 75% 42% at 50% 0%, rgba(16, 185, 129, 0.14), rgba(220, 38, 38, 0.08) 52%, transparent 80%)',
      haloBg:
        'radial-gradient(circle, rgba(16, 185, 129, 0.22) 0%, rgba(220, 38, 38, 0.12) 48%, transparent 72%)',
      backdropFilter: undefined,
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
    isGlass: false,
    bgColor: isLight ? '#ffffff' : '#09090d',
    bgImage: undefined,
    haloBg: undefined,
    backdropFilter: undefined,
    titleColor: isLight ? '#0f172a' : '#ffffff',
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
  liquidGlass?: boolean;
  accentColor?: string;
  isSpyJamOnly?: boolean;
}

export const SplashScreen: React.FC<SplashScreenProps> = ({
  onFinish,
  themeMode,
  seasonalTheme,
  liquidGlass,
  accentColor,
  isSpyJamOnly = false,
}) => {
  const effectiveTheme =
    themeMode || ((localStorage.getItem('spytify_theme_mode') as 'dark' | 'light') || 'dark');
  const effectiveSeasonal = readStoredSeasonalTheme(seasonalTheme);
  const effectiveLiquidGlass = effectiveSeasonal !== 'christmas' && readStoredLiquidGlass(liquidGlass);
  const effectiveAccent =
    accentColor || localStorage.getItem('spytify_accent_color') || '#ff2a55';
  const palette = resolveSplashPalette(
    effectiveTheme,
    effectiveSeasonal,
    effectiveAccent,
    'app',
    effectiveLiquidGlass
  );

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
        <div
          className={palette.isGlass ? 'relative p-2.5 rounded-[28px]' : 'relative'}
          style={palette.isGlass ? getGlassLogoTileStyle(effectiveTheme === 'light') : undefined}
        >
          <SpytifyBrandLogo
            accentColor={effectiveAccent}
            themeMode={effectiveTheme}
            className="relative w-24 h-24 rounded-3xl"
          />
        </div>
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
  liquidGlass?: boolean;
  accentColor?: string;
  fadingOut?: boolean;
  ready?: boolean;
  overlay?: boolean;
  title?: string;
}

/**
 * Branded loading screen shown while Spy Jam or Spytify Artist lazily loads or mounts.
 */
export const SpyJamLoadingScreen: React.FC<SpyJamLoadingScreenProps> = ({
  themeMode = 'dark',
  seasonalTheme,
  liquidGlass,
  accentColor = '#ff2a55',
  fadingOut = false,
  overlay = false,
  title = 'Spy Jam',
}) => {
  const effectiveSeasonal = readStoredSeasonalTheme(seasonalTheme);
  const effectiveLiquidGlass = effectiveSeasonal !== 'christmas' && readStoredLiquidGlass(liquidGlass);
  const palette = resolveSplashPalette(
    themeMode,
    effectiveSeasonal,
    accentColor,
    'spyjam',
    effectiveLiquidGlass
  );

  return (
    <div
      style={{
        backgroundColor: palette.bgColor,
        backgroundImage: palette.bgImage,
        ...(palette.backdropFilter
          ? {
              backdropFilter: palette.backdropFilter,
              WebkitBackdropFilter: palette.backdropFilter,
            }
          : {}),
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
        <div
          className={palette.isGlass ? 'relative p-2.5 rounded-[26px]' : 'relative'}
          style={palette.isGlass ? getGlassLogoTileStyle(themeMode === 'light') : undefined}
        >
          <SpytifyBrandLogo
            accentColor={accentColor}
            themeMode={themeMode}
            className="relative w-20 h-20 rounded-3xl"
          />
        </div>
      </div>

      <h2
        style={{ color: palette.titleColor }}
        className="relative mt-3.5 text-base font-sans font-bold tracking-tight"
      >
        {title}
      </h2>
    </div>
  );
};
