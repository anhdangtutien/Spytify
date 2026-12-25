export type SpyAvatarId = 'agent' | 'vinyl' | 'pulse' | 'phantom' | 'nova' | 'mono';

export interface SpyAvatarPreset {
  id: SpyAvatarId;
  name: string;
  svg: string;
}

interface PresetPalette {
  bg: string;
  surface: string;
  ring: string;
  accent: string;
  ink: string;
  muted: string;
}

const PRESET_METADATA: ReadonlyArray<{ id: SpyAvatarId; name: string }> = [
  { id: 'agent', name: 'Spytify Agent' },
  { id: 'vinyl', name: 'Studio Vinyl' },
  { id: 'pulse', name: 'Equalizer Pulse' },
  { id: 'phantom', name: 'Phantom Visor' },
  { id: 'nova', name: 'Sonic Compass' },
  { id: 'mono', name: 'Monochrome Wave' },
];

const LIGHT_PALETTES: Record<SpyAvatarId, PresetPalette> = {
  agent: {
    bg: '#FBF1F3',
    surface: '#F6DDE3',
    ring: '#E8BFC8',
    accent: '#D91B49',
    ink: '#1F242D',
    muted: '#FCECF0',
  },
  vinyl: {
    bg: '#EEF4FF',
    surface: '#DCE7FE',
    ring: '#BDCEF8',
    accent: '#2563EB',
    ink: '#1E293B',
    muted: '#FFFFFF',
  },
  pulse: {
    bg: '#ECF8F3',
    surface: '#D5EFE3',
    ring: '#B0DEC9',
    accent: '#059669',
    ink: '#0F2E24',
    muted: '#ECFDF5',
  },
  phantom: {
    bg: '#F4EFFD',
    surface: '#E4D8FA',
    ring: '#CBB7F5',
    accent: '#7C3AED',
    ink: '#241B35',
    muted: '#F5F3FF',
  },
  nova: {
    bg: '#FDF5E8',
    surface: '#FAE6C8',
    ring: '#EECF9E',
    accent: '#D97706',
    ink: '#2E2110',
    muted: '#FFFBEB',
  },
  mono: {
    bg: '#F0EDE6',
    surface: '#E3DEC9',
    ring: '#CBC4B5',
    accent: '#1F242D',
    ink: '#1F242D',
    muted: '#FAF9F5',
  },
};

const DARK_PALETTES: Record<SpyAvatarId, PresetPalette> = {
  agent: {
    bg: '#151015',
    surface: '#241620',
    ring: '#3E2231',
    accent: '#FF3B66',
    ink: '#F8FAFC',
    muted: '#1B1117',
  },
  vinyl: {
    bg: '#0F141E',
    surface: '#172235',
    ring: '#253856',
    accent: '#60A5FA',
    ink: '#0B101A',
    muted: '#E2E8F0',
  },
  pulse: {
    bg: '#0E1614',
    surface: '#152722',
    ring: '#224239',
    accent: '#34D399',
    ink: '#ECFDF5',
    muted: '#10221D',
  },
  phantom: {
    bg: '#14101D',
    surface: '#211833',
    ring: '#372657',
    accent: '#C084FC',
    ink: '#F5F3FF',
    muted: '#191326',
  },
  nova: {
    bg: '#19140E',
    surface: '#291F12',
    ring: '#45341B',
    accent: '#FBBF24',
    ink: '#FFFBEB',
    muted: '#1E1810',
  },
  mono: {
    bg: '#141418',
    surface: '#202026',
    ring: '#32323B',
    accent: '#F4F4F5',
    ink: '#F4F4F5',
    muted: '#18181D',
  },
};

function renderPresetInnerSvg(id: SpyAvatarId, p: PresetPalette): string {
  switch (id) {
    case 'agent':
      return [
        `<circle cx="50" cy="50" r="42" fill="none" stroke="${p.ring}" stroke-width="1.5"/>`,
        `<path d="M31 38 C32 23 68 23 69 38 Z" fill="${p.ink}"/>`,
        `<path d="M32 34 Q50 32 68 34" stroke="${p.accent}" stroke-width="3" fill="none" stroke-linecap="round"/>`,
        `<rect x="19" y="36" width="62" height="5" rx="2.5" fill="${p.accent}"/>`,
        `<circle cx="40" cy="53" r="6.5" fill="${p.surface}" stroke="${p.ink}" stroke-width="2.5"/>`,
        `<circle cx="60" cy="53" r="6.5" fill="${p.surface}" stroke="${p.ink}" stroke-width="2.5"/>`,
        `<line x1="46.5" y1="53" x2="53.5" y2="53" stroke="${p.ink}" stroke-width="2.2" stroke-linecap="round"/>`,
        `<path d="M34 73 Q50 82 66 73" fill="none" stroke="${p.ink}" stroke-width="3" stroke-linecap="round"/>`,
        `<circle cx="50" cy="70" r="2.6" fill="${p.accent}"/>`,
      ].join('');

    case 'vinyl':
      return [
        `<circle cx="50" cy="50" r="35" fill="${p.surface}" stroke="${p.ring}" stroke-width="1.5"/>`,
        `<circle cx="50" cy="50" r="29" fill="none" stroke="${p.accent}" stroke-width="1.4" stroke-opacity="0.35"/>`,
        `<circle cx="50" cy="50" r="23" fill="none" stroke="${p.accent}" stroke-width="1.4" stroke-opacity="0.5"/>`,
        `<path d="M25 38 A28 28 0 0 1 46 22" fill="none" stroke="${p.muted}" stroke-width="2.5" stroke-linecap="round" stroke-opacity="0.75"/>`,
        `<circle cx="50" cy="50" r="14" fill="${p.accent}"/>`,
        `<circle cx="50" cy="50" r="5" fill="${p.bg}"/>`,
      ].join('');

    case 'pulse':
      return [
        `<circle cx="50" cy="50" r="42" fill="none" stroke="${p.ring}" stroke-width="1.5"/>`,
        `<path d="M27 52 A23 23 0 0 1 73 52" fill="none" stroke="${p.ink}" stroke-width="4" stroke-linecap="round"/>`,
        `<rect x="22" y="47" width="8" height="17" rx="4" fill="${p.accent}"/>`,
        `<rect x="70" y="47" width="8" height="17" rx="4" fill="${p.accent}"/>`,
        `<rect x="37" y="47" width="4" height="14" rx="2" fill="${p.ink}" fill-opacity="0.85"/>`,
        `<rect x="44" y="41" width="4" height="24" rx="2" fill="${p.accent}"/>`,
        `<rect x="52" y="44" width="4" height="20" rx="2" fill="${p.ink}" fill-opacity="0.85"/>`,
        `<rect x="59" y="48" width="4" height="12" rx="2" fill="${p.accent}"/>`,
      ].join('');

    case 'phantom':
      return [
        `<circle cx="50" cy="50" r="42" fill="none" stroke="${p.ring}" stroke-width="1.5"/>`,
        `<path d="M26 78 C26 42 35 23 50 23 C65 23 74 42 74 78 Z" fill="${p.surface}" stroke="${p.accent}" stroke-width="2.2" stroke-linejoin="round"/>`,
        `<rect x="32" y="43" width="36" height="14" rx="7" fill="${p.ink}"/>`,
        `<circle cx="42" cy="50" r="2.6" fill="${p.accent}"/>`,
        `<circle cx="58" cy="50" r="2.6" fill="${p.accent}"/>`,
        `<path d="M40 67 L50 62 L60 67" fill="none" stroke="${p.accent}" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/>`,
      ].join('');

    case 'nova':
      return [
        `<circle cx="50" cy="50" r="42" fill="none" stroke="${p.ring}" stroke-width="1.5"/>`,
        `<circle cx="50" cy="50" r="28" fill="${p.surface}" stroke="${p.accent}" stroke-width="2" stroke-dasharray="6 4"/>`,
        `<path d="M50 25 L56.5 43.5 L75 50 L56.5 56.5 L50 75 L43.5 56.5 L25 50 L43.5 43.5 Z" fill="${p.accent}"/>`,
        `<circle cx="50" cy="50" r="6" fill="${p.bg}"/>`,
      ].join('');

    case 'mono':
      return [
        `<circle cx="50" cy="50" r="42" fill="none" stroke="${p.ring}" stroke-width="1.5"/>`,
        `<circle cx="50" cy="50" r="29" fill="${p.surface}"/>`,
        `<path d="M27 50 Q35 33 43 50 T59 50 T73 50" fill="none" stroke="${p.accent}" stroke-width="4" stroke-linecap="round"/>`,
        `<circle cx="50" cy="30" r="2.5" fill="${p.accent}"/>`,
        `<circle cx="50" cy="70" r="2.5" fill="${p.accent}"/>`,
      ].join('');
  }
}

/**
 * Build a clean SVG data URI preset avatar tailored for Light Mode or Dark Mode backgrounds.
 */
export function buildSpyAvatarSvg(id: SpyAvatarId, themeMode: 'light' | 'dark' = 'light'): string {
  const palette = themeMode === 'light' ? LIGHT_PALETTES[id] : DARK_PALETTES[id];
  const svgMarkup =
    `<svg xmlns="http://www.w3.org/2000/svg" data-spytify-preset="${id}" viewBox="0 0 100 100">` +
    `<rect width="100" height="100" fill="${palette.bg}"/>` +
    renderPresetInnerSvg(id, palette) +
    `</svg>`;
  return `data:image/svg+xml;utf8,${svgMarkup.replace(/#/g, '%23')}`;
}

/**
 * Return the 6 minimalist Spytify preset avatars adapted to the active theme mode.
 */
export function getSpyAvatars(themeMode: 'light' | 'dark' = 'light'): SpyAvatarPreset[] {
  return PRESET_METADATA.map((meta) => ({
    id: meta.id,
    name: meta.name,
    svg: buildSpyAvatarSvg(meta.id, themeMode),
  }));
}

export const SPY_AVATARS: SpyAvatarPreset[] = getSpyAvatars('light');

/**
 * Extract the preset ID from a Spytify preset SVG data URL, or null for custom/Google photos.
 */
export function getSpyAvatarPresetId(avatar: string | null | undefined): SpyAvatarId | null {
  if (!avatar || !avatar.startsWith('data:image/svg+xml')) return null;
  const match = avatar.match(/data-spytify-preset="(agent|vinyl|pulse|phantom|nova|mono)"/);
  return match ? (match[1] as SpyAvatarId) : null;
}

/**
 * Re-theme an active Spytify preset avatar for the current theme mode while preserving uploaded/Google photos.
 */
export function resolveThemedPresetAvatar(
  avatar: string | null | undefined,
  themeMode: 'light' | 'dark'
): string | null | undefined {
  const presetId = getSpyAvatarPresetId(avatar);
  if (!presetId) return avatar;
  return buildSpyAvatarSvg(presetId, themeMode);
}
