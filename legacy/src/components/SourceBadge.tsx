import React from 'react';

export type SourceBadgeKind = 'live' | 'youtube' | 'soundcloud' | 'audius' | 'spytify' | 'lossless';

export interface SourceBadgeProps {
  kind: SourceBadgeKind;
  /** Override the default label (LIVE, YT, SC, AUDIUS, SPYTIFY, LOSSLESS). */
  label?: string;
  icon?: React.ReactNode;
  title?: string;
  onClick?: () => void;
  /** Renders the animated pulsing dot (defaults to true for LIVE). */
  dot?: boolean;
  /** Active/pressed state for toggleable badges (e.g. YT STREAM with MV open). */
  pressed?: boolean;
  size?: 'xs' | 'sm';
  className?: string;
}

const DEFAULT_LABELS: Record<SourceBadgeKind, string> = {
  live: 'LIVE',
  youtube: 'YT',
  soundcloud: 'SC',
  audius: 'AUDIUS',
  spytify: 'SPYTIFY',
  lossless: 'LOSSLESS',
};

/**
 * Unified, theme-aware playback badge used by the player bar, track tables,
 * queue and AI mix lists. The dot, border, icon and label all follow the app
 * accent color (and its readable light-theme variant) via `.spy-badge` CSS.
 */
export const SourceBadge: React.FC<SourceBadgeProps> = ({
  kind,
  label,
  icon,
  title,
  onClick,
  dot,
  pressed,
  size = 'xs',
  className = '',
}) => {
  const showDot = dot ?? kind === 'live';
  const content = (
    <>
      {showDot && <span className="spy-badge-dot" aria-hidden="true" />}
      {icon}
      <span className="whitespace-nowrap">{label ?? DEFAULT_LABELS[kind]}</span>
    </>
  );
  const classes = `spy-badge${size === 'sm' ? ' spy-badge--sm' : ''}${className ? ` ${className}` : ''}`;

  if (onClick) {
    return (
      <button type="button" onClick={onClick} title={title} aria-pressed={pressed} className={classes}>
        {content}
      </button>
    );
  }

  return (
    <span title={title} className={classes}>
      {content}
    </span>
  );
};
