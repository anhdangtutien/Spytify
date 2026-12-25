import { invoke } from '@tauri-apps/api/core';

export type PerformanceMode = 'high' | 'medium' | 'low';

export interface PerformanceProfile {
  mode: PerformanceMode;
  visualizerFps: number;
  timelineFps: number;
  christmasFps: number;
  lowPowerCss: boolean;
}

export const PERFORMANCE_MODE_STORAGE_KEY = 'spytify_performance_mode';
export const LEGACY_LOW_POWER_STORAGE_KEY = 'spytify_low_power_mode';
export const PERFORMANCE_MODE_EVENT = 'spytify:performance-mode-changed';

// Every tier keeps a high refresh floor: 120 / 90 / 60 FPS. Even the lowest
// tier must never feel choppy, so it still renders the visualizer and progress
// bar at (at least) 60fps.
const PERFORMANCE_PROFILES: Record<PerformanceMode, PerformanceProfile> = {
  high: {
    mode: 'high',
    visualizerFps: 120,
    timelineFps: 60,
    christmasFps: 60,
    lowPowerCss: false,
  },
  medium: {
    mode: 'medium',
    visualizerFps: 90,
    timelineFps: 60,
    christmasFps: 60,
    lowPowerCss: false,
  },
  low: {
    mode: 'low',
    visualizerFps: 60,
    timelineFps: 45,
    christmasFps: 45,
    lowPowerCss: true,
  },
};

/** FPS advertised in the settings UI for each tier. */
export const PERFORMANCE_TIER_FPS: Record<PerformanceMode, number> = {
  high: 120,
  medium: 90,
  low: 60,
};

function isDesktopTauriRuntime(): boolean {
  return (
    typeof window !== 'undefined' &&
    '__TAURI_INTERNALS__' in window &&
    !(window as unknown as { __TAURI_WEB_SHIM__?: boolean }).__TAURI_WEB_SHIM__
  );
}

export function normalizePerformanceMode(raw?: string | null): PerformanceMode | null {
  if (raw === 'high' || raw === 'medium' || raw === 'low') {
    return raw;
  }
  return null;
}

export function getPerformanceMode(): PerformanceMode {
  try {
    if (typeof localStorage === 'undefined') return 'medium';
    const saved = normalizePerformanceMode(localStorage.getItem(PERFORMANCE_MODE_STORAGE_KEY));
    if (saved) return saved;
    if (localStorage.getItem(LEGACY_LOW_POWER_STORAGE_KEY) === 'true') {
      return 'low';
    }
  } catch {}
  return 'medium';
}

export function getPerformanceProfile(mode?: PerformanceMode): PerformanceProfile {
  const resolved = mode ?? getPerformanceMode();
  return PERFORMANCE_PROFILES[resolved];
}

export function applyPerformanceModeToDom(mode: PerformanceMode): void {
  if (typeof document === 'undefined' || !document.documentElement) return;
  document.documentElement.classList.toggle('low-power-mode', PERFORMANCE_PROFILES[mode].lowPowerCss);
}

export function setPerformanceMode(mode: PerformanceMode): void {
  const safeMode = normalizePerformanceMode(mode) ?? 'medium';
  try {
    if (typeof localStorage !== 'undefined') {
      localStorage.setItem(PERFORMANCE_MODE_STORAGE_KEY, safeMode);
      localStorage.setItem(LEGACY_LOW_POWER_STORAGE_KEY, safeMode === 'low' ? 'true' : 'false');
    }
  } catch {}

  applyPerformanceModeToDom(safeMode);

  if (typeof window !== 'undefined') {
    window.dispatchEvent(new CustomEvent(PERFORMANCE_MODE_EVENT, { detail: { mode: safeMode } }));
    if (isDesktopTauriRuntime()) {
      invoke('set_performance_mode', { mode: safeMode }).catch(() => {});
    }
  }
}
