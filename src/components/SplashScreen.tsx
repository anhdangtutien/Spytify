import React, { useEffect, useState } from 'react';
import { SpytifyBrandLogo } from './Icons';

interface SplashScreenProps {
  onFinish: () => void;
  themeMode?: 'dark' | 'light';
  accentColor?: string;
  isSpyJamOnly?: boolean;
}

export const SplashScreen: React.FC<SplashScreenProps> = ({
  onFinish,
  themeMode,
  accentColor,
  isSpyJamOnly = false,
}) => {
  const effectiveTheme =
    themeMode || ((localStorage.getItem('spytify_theme_mode') as 'dark' | 'light') || 'dark');
  const effectiveAccent =
    accentColor || localStorage.getItem('spytify_accent_color') || '#ff2a55';
  const isLight = effectiveTheme === 'light';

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
        backgroundColor: isLight ? '#ffffff' : '#09090d',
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
      `}</style>

      {/* Minimalist Discord-style centered breathing logo */}
      <div
        style={{
          animation: 'spytifyDiscordPulse 1.2s ease-in-out infinite',
        }}
        className="relative flex flex-col items-center justify-center"
      >
        <SpytifyBrandLogo
          accentColor={effectiveAccent}
          themeMode={effectiveTheme}
          className="w-24 h-24 rounded-3xl"
        />
      </div>

      {/* Simple clean brand label below */}
      {isSpyJamOnly ? (
        <p
          style={{
            color: isLight ? '#64748b' : '#94a3b8',
          }}
          className="mt-3.5 text-[11px] font-mono font-semibold tracking-widest uppercase"
        >
          Spytify Community
        </p>
      ) : (
        <h1
          style={{
            color: isLight ? '#0f172a' : '#ffffff',
          }}
          className="mt-3 text-lg font-extrabold tracking-widest uppercase"
        >
          Spytify
        </h1>
      )}
    </div>
  );
};

interface SpyJamLoadingScreenProps {
  themeMode?: 'dark' | 'light';
  accentColor?: string;
  fadingOut?: boolean;
  overlay?: boolean;
}

/**
 * Branded loading screen shown while Spy Jam lazily loads or mounts for the first time.
 */
export const SpyJamLoadingScreen: React.FC<SpyJamLoadingScreenProps> = ({
  themeMode = 'dark',
  accentColor = '#ff2a55',
  fadingOut = false,
  overlay = false,
}) => {
  const isLight = themeMode === 'light';

  return (
    <div
      style={{ backgroundColor: isLight ? '#f8fafc' : '#09090d' }}
      className={`${
        overlay ? 'absolute inset-0 z-50' : 'flex-1 w-full h-full'
      } flex flex-col items-center justify-center select-none transition-all duration-250 ease-out ${
        fadingOut ? 'opacity-0 scale-[1.03] pointer-events-none' : 'opacity-100 scale-100'
      }`}
    >
      <style>{`
        @keyframes spyjamLogoBreathe {
          0%, 100% { transform: scale(1) translateY(0px); }
          50% { transform: scale(1.06) translateY(-3px); }
        }
        @keyframes spyjamBarSlide {
          0% { transform: translateX(-100%); }
          100% { transform: translateX(220%); }
        }
      `}</style>

      <div style={{ animation: 'spyjamLogoBreathe 1.4s ease-in-out infinite' }}>
        <SpytifyBrandLogo
          accentColor={accentColor}
          themeMode={themeMode}
          className="w-20 h-20 rounded-3xl"
        />
      </div>

      <h2
        className={`mt-3.5 text-base font-sans font-bold tracking-tight ${
          isLight ? 'text-slate-900' : 'text-zinc-100'
        }`}
      >
        Spy Jam
      </h2>

      <div
        className={`mt-3 w-28 h-[2px] rounded-full overflow-hidden ${
          isLight ? 'bg-slate-200' : 'bg-white/[0.08]'
        }`}
      >
        <div
          className="w-12 h-full rounded-full"
          style={{
            backgroundColor: accentColor,
            animation: 'spyjamBarSlide 1.1s cubic-bezier(0.22, 1, 0.36, 1) infinite',
          }}
        />
      </div>
    </div>
  );
};
