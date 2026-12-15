import React from 'react';
import spyJamIconUrl from '../assets/spy-jam-icon.png';
import spyJamBrandLogoUrl from '../assets/spy-jam-brand-logo.png';
import { getReadableAccentColor } from '../utils/trackUtils';

export const YoutubeIcon: React.FC<{ className?: string }> = ({ className = 'w-4 h-4' }) => (
  <svg viewBox="0 0 24 24" fill="currentColor" className={className}>
    <path d="M23.498 6.186a3.016 3.016 0 0 0-2.122-2.136C19.505 3.545 12 3.545 12 3.545s-7.505 0-9.377.505A3.017 3.017 0 0 0 .502 6.186C0 8.07 0 12 0 12s0 3.93.502 5.814a3.016 3.016 0 0 0 2.122 2.136c1.871.505 9.376.505 9.376.505s7.505 0 9.377-.505a3.015 3.015 0 0 0 2.122-2.136C24 15.93 24 12 24 12s0-3.93-.502-5.814zM9.545 15.568V8.432L15.818 12l-6.273 3.568z" />
  </svg>
);

export const SoundCloudIcon: React.FC<{ className?: string }> = ({ className = 'w-4 h-4' }) => (
  <svg viewBox="0 0 24 24" fill="currentColor" className={className}>
    <path d="M1.175 12.225c-.051 0-.094.046-.101.1l-.233 2.154.233 2.105c.007.058.05.098.101.098.05 0 .09-.04.099-.098l.255-2.105-.27-2.154a.1.1 0 0 0-.099-.1zm-.899.828c-.06 0-.091.037-.104.094L0 15.045l.172 1.805c.013.06.045.097.104.097.059 0 .091-.037.103-.097L.593 15.045l-.22-1.998a.097.097 0 0 0-.097-.094zm1.818-.453c-.075 0-.131.055-.132.13l-.22 2.315.22 2.195c.001.074.057.129.132.129.073 0 .13-.055.132-.129l.244-2.195-.244-2.315c-.002-.075-.059-.13-.132-.13zm.9-.195c-.09 0-.16.07-.163.158l-.206 2.51.206 2.397c.003.09.073.159.163.159.088 0 .158-.069.161-.159l.231-2.397-.231-2.51c-.003-.088-.073-.158-.161-.158zm.898-.102c-.11 0-.196.085-.196.195l-.196 2.612.196 2.56c0 .11.086.195.196.195.108 0 .196-.085.196-.195l.22-2.56-.22-2.612c0-.11-.088-.195-.196-.195zm.9.078c-.123 0-.221.098-.221.22l-.182 2.534.182 2.63c0 .123.098.221.221.221.121 0 .22-.098.22-.221l.205-2.63-.205-2.534c0-.122-.099-.22-.22-.22zm.898-.29c-.134 0-.244.11-.244.245l-.168 2.824.168 2.683c0 .135.11.245.244.245.135 0 .245-.11.245-.245l.19-2.683-.19-2.824c0-.135-.11-.245-.245-.245zm.898.52c-.148 0-.27.12-.27.27l-.146 2.304.146 2.712c0 .148.122.27.27.27.148 0 .27-.122.27-.27l.167-2.712-.167-2.304c0-.15-.122-.27-.27-.27zm1.822-1.57c-.11 0-.198.088-.198.197l-.134 3.874.134 2.654c0 .109.088.197.198.197.109 0 .197-.088.197-.197l.153-2.654-.153-3.874c0-.109-.088-.197-.197-.197zm.898-.195c-.122 0-.22.098-.22.22l-.12 4.07.12 2.715c0 .121.098.22.22.22.12 0 .22-.099.22-.22l.136-2.715-.136-4.07c0-.122-.1-.22-.22-.22zm1.822-.196c-.134 0-.243.108-.243.242l-.108 4.267.108 2.69c0 .135.109.243.243.243.133 0 .243-.108.243-.243l.122-2.69-.122-4.267c0-.134-.11-.242-.243-.242zm1.797 1.14c-.16 0-.29.129-.29.289l-.09 3.127.09 2.65c0 .159.13.289.29.289.158 0 .289-.13.289-.289l.103-2.65-.103-3.127c0-.16-.131-.289-.29-.289zm.892-.452c-.173 0-.316.14-.316.315l-.076 3.58.076 2.636c0 .175.143.316.316.316.172 0 .314-.141.314-.316l.087-2.636-.087-3.58c0-.175-.142-.315-.314-.315zm.9-.104c-.19 0-.34.15-.34.34l-.062 3.684.062 2.63c0 .188.15.338.34.338.19 0 .34-.15.34-.338l.069-2.63-.069-3.684c0-.19-.15-.34-.34-.34zm4.337-2.044c-.11 0-.22.015-.325.04a4.44 4.44 0 0 0-4.408-3.95c-.507 0-1.001.09-1.46.264-.165.063-.21.13-.211.19v7.858c.001.065.055.117.12.117h6.284c.651 0 1.178-.527 1.178-1.178v-1.163c0-1.19-.965-2.178-2.178-2.178z"/>
  </svg>
);

export const AudiusIcon: React.FC<{ className?: string; style?: React.CSSProperties }> = ({ className = 'w-4 h-4', style }) => (
  <svg viewBox="0 0 24 24" fill="currentColor" className={className} style={style}>
    <path d="M12 2L2 8.5v7L12 22l10-6.5v-7L12 2zm0 3.3l7 4.55v4.3L12 18.7l-7-4.55v-4.3L12 5.3zm-1 3.7v6l5-3-5-3z" />
  </svg>
);

export const SpotifyIcon: React.FC<{ className?: string }> = ({ className = 'w-4 h-4' }) => (
  <svg viewBox="0 0 24 24" fill="currentColor" className={className}>
    <path d="M12 2a10 10 0 1 0 0 20 10 10 0 0 0 0-20zm4.58 14.42a.62.62 0 0 1-.86.2c-2.35-1.44-5.31-1.76-8.8-.96a.62.62 0 0 1-.28-1.22c3.82-.87 7.09-.5 9.73 1.12.3.18.39.56.21.86zm1.22-2.72a.78.78 0 0 1-1.07.26c-2.69-1.65-6.79-2.13-9.97-1.17a.78.78 0 0 1-.46-1.49c3.63-1.1 8.15-.57 11.24 1.33.37.22.49.7.26 1.07zm.11-2.83c-3.23-1.92-8.55-2.09-11.63-1.16a.94.94 0 1 1-.54-1.79c3.54-1.07 9.42-.87 13.13 1.34a.94.94 0 0 1-.96 1.61z" />
  </svg>
);

export const SpyJamIcon: React.FC<{ className?: string; style?: React.CSSProperties }> = ({ className = 'w-4 h-4', style }) => (
  <span
    aria-hidden="true"
    className={`inline-block flex-shrink-0 bg-current ${className}`}
    style={{
      WebkitMaskImage: `url(${spyJamIconUrl})`,
      maskImage: `url(${spyJamIconUrl})`,
      WebkitMaskSize: 'contain',
      maskSize: 'contain',
      WebkitMaskRepeat: 'no-repeat',
      maskRepeat: 'no-repeat',
      WebkitMaskPosition: 'center',
      maskPosition: 'center',
      ...style,
    }}
  />
);

export const ModernHomeIcon: React.FC<{
  className?: string;
  size?: number;
  active?: boolean;
  style?: React.CSSProperties;
}> = ({ className = 'w-4 h-4', size, active = false, style }) => (
  <svg
    viewBox="0 0 24 24"
    fill={active ? 'currentColor' : 'none'}
    stroke="currentColor"
    strokeWidth={active ? '0' : '2'}
    strokeLinecap="round"
    strokeLinejoin="round"
    className={className}
    width={size}
    height={size}
    style={style}
  >
    {active ? (
      <path d="M12.71 2.29a1 1 0 0 0-1.42 0l-7.79 7.79A2 2 0 0 0 3 11.5v7.5A2.5 2.5 0 0 0 5.5 21.5h3a1 1 0 0 0 1-1v-4.5a1.5 1.5 0 0 1 3 0v4.5a1 1 0 0 0 1 1h3a2.5 2.5 0 0 0 2.5-2.5v-7.5a2 2 0 0 0-.5-1.42l-7.79-7.79Z" />
    ) : (
      <>
        <path d="M3 10.5V19a2.5 2.5 0 0 0 2.5 2.5h3a1 1 0 0 0 1-1v-4.5a2.5 2.5 0 0 1 5 0v4.5a1 1 0 0 0 1 1h3a2.5 2.5 0 0 0 2.5-2.5v-8.5" />
        <path d="M1.5 11l8.79-7.71a2.5 2.5 0 0 1 3.42 0L22.5 11" />
      </>
    )}
  </svg>
);

export const SpytifyBrandLogo: React.FC<{
  accentColor?: string;
  themeMode?: 'dark' | 'light';
  seasonalTheme?: 'none' | 'christmas';
  className?: string;
  iconClassName?: string;
  transparent?: boolean;
  liquidGlass?: boolean;
}> = ({
  accentColor = '#ff2a55',
  themeMode = 'dark',
  seasonalTheme = 'none',
  className = 'w-9 h-9 rounded-xl',
  iconClassName = 'w-[74%] h-[74%]',
  transparent = false,
  liquidGlass = false,
}) => {
  const isLight = themeMode === 'light';
  const isChristmas = seasonalTheme === 'christmas';
  // Dùng nền giấy kem dịu đồng bộ theme sáng, nền xanh Noel hoặc xám than tối tinh tế theo theme
  const bgColor = isChristmas
    ? isLight
      ? '#e2ebf4'
      : '#0d2219'
    : isLight
    ? '#e5e1d8'
    : '#14141e';
  const isWhiteAccent = accentColor.toUpperCase() === '#FFFFFF' || accentColor.toLowerCase() === 'white';
  const iconColor = getReadableAccentColor(accentColor, themeMode);
  const useGlassLens = liquidGlass && !transparent;

  return (
    <div
      className={`relative overflow-hidden flex items-center justify-center flex-shrink-0 transition-all border ${className}`}
      style={
        useGlassLens
          ? {
              backgroundColor: 'transparent',
              backgroundImage: isLight
                ? `linear-gradient(145deg, rgba(255, 255, 255, 0.92) 0%, rgba(255, 255, 255, 0.56) 52%, ${isWhiteAccent ? 'rgba(15, 23, 42, 0.08)' : `${accentColor}22`} 100%)`
                : `linear-gradient(145deg, rgba(255, 255, 255, 0.20) 0%, rgba(255, 255, 255, 0.05) 48%, ${isWhiteAccent ? 'rgba(255, 255, 255, 0.14)' : `${accentColor}26`} 100%)`,
              borderColor: isLight ? 'rgba(255, 255, 255, 0.96)' : 'rgba(255, 255, 255, 0.34)',
              boxShadow: isLight
                ? `inset 0 1.5px 0 rgba(255, 255, 255, 1), inset 0 -1.5px 0 rgba(15, 23, 42, 0.08), 0 16px 36px rgba(15, 23, 42, 0.14), 0 0 22px ${isWhiteAccent ? 'rgba(15, 23, 42, 0.10)' : `${accentColor}28`}`
                : `inset 0 1.5px 0 rgba(255, 255, 255, 0.48), inset 0 -1.5px 0 rgba(255, 255, 255, 0.08), 0 18px 42px rgba(0, 0, 0, 0.45), 0 0 28px ${isWhiteAccent ? 'rgba(255, 255, 255, 0.24)' : `${accentColor}38`}`,
              backdropFilter: 'blur(24px) saturate(200%)',
              WebkitBackdropFilter: 'blur(24px) saturate(200%)',
            }
          : {
              backgroundColor: transparent ? 'transparent' : bgColor,
              borderColor: transparent
                ? 'transparent'
                : isLight
                ? isChristmas
                  ? '#c5d6e8'
                  : '#d8d3c8'
                : isWhiteAccent
                ? 'rgba(255, 255, 255, 0.4)'
                : isChristmas
                ? 'rgba(52, 211, 153, 0.28)'
                : `${accentColor}50`,
              boxShadow: transparent
                ? 'none'
                : isLight
                ? '0 2px 8px rgba(31, 36, 45, 0.10)'
                : `0 0 14px ${isWhiteAccent ? 'rgba(255, 255, 255, 0.25)' : `${accentColor}40`}`,
            }
      }
    >
      {useGlassLens && (
        <span
          aria-hidden="true"
          className="pointer-events-none absolute inset-x-0 top-0 h-[52%] rounded-b-[48%]"
          style={{
            background: isLight
              ? 'linear-gradient(180deg, rgba(255, 255, 255, 0.78) 0%, rgba(255, 255, 255, 0.05) 100%)'
              : 'linear-gradient(180deg, rgba(255, 255, 255, 0.28) 0%, rgba(255, 255, 255, 0.02) 100%)',
          }}
        />
      )}
      <SpyJamIcon
        className={`relative z-10 ${iconClassName}`}
        style={{
          color: transparent ? 'currentColor' : iconColor,
          backgroundColor: transparent ? 'transparent' : iconColor,
          filter: useGlassLens
            ? isLight
              ? 'drop-shadow(0 2px 6px rgba(15, 23, 42, 0.18))'
              : `drop-shadow(0 3px 10px ${isWhiteAccent ? 'rgba(255,255,255,0.35)' : `${accentColor}55`})`
            : undefined,
        }}
      />
    </div>
  );
};

export const SpyJamNavIcon: React.FC<{ className?: string; style?: React.CSSProperties }> = ({
  className = 'w-4 h-4',
  style,
}) => (
  <span
    aria-hidden="true"
    className={`relative inline-flex items-start justify-start shrink-0 ${className}`}
    style={style}
  >
    <SpyJamIcon className="w-[82%] h-[82%]" />
    <svg
      viewBox="0 0 12 12"
      fill="none"
      className="absolute -right-[2px] -bottom-[2px] w-[50%] h-[50%] drop-shadow-[0_0_2px_rgba(0,0,0,0.85)]"
    >
      <path
        d="M2.5 7.8V4.6M5.8 9.6V2.4M9.1 7.8V4.6"
        stroke="currentColor"
        strokeWidth="1.9"
        strokeLinecap="round"
      />
    </svg>
  </span>
);

export const SpytifyArtistIcon: React.FC<{
  className?: string;
  color?: string;
  style?: React.CSSProperties;
}> = ({
  className = 'w-4 h-4',
  color,
  style,
}) => (
  <span
    aria-hidden="true"
    className={`relative inline-flex items-start justify-start shrink-0 ${className}`}
    style={color ? { color, ...style } : style}
  >
    <SpyJamIcon className="w-[80%] h-[80%]" />
    <svg
      viewBox="0 0 14 14"
      fill="none"
      className="absolute -right-[2px] -bottom-[2px] w-[54%] h-[54%] drop-shadow-[0_0_2.5px_rgba(0,0,0,0.92)]"
    >
      <circle cx="7" cy="7" r="5.5" stroke="currentColor" strokeWidth="1.75" />
      <path
        d="M4.6 5.2C5.2 4.35 6.1 3.9 7.15 3.9"
        stroke="currentColor"
        strokeWidth="1.25"
        strokeLinecap="round"
      />
      <circle cx="7" cy="7" r="1.65" fill="currentColor" />
    </svg>
  </span>
);

