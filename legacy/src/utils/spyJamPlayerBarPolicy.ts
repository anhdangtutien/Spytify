export const SPY_JAM_AUTO_MINIMIZE_PLAYERBAR_KEY = 'spytify_spyjam_auto_minimize_playerbar';

export interface SpyJamPlayerBarState {
  isMinimized: boolean;
  autoMinimizeInSpyJam: boolean;
  manuallyMinimizedOutsideSpyJam: boolean;
}

function getDefaultStorage(): Pick<Storage, 'getItem' | 'setItem'> | null {
  try {
    return typeof localStorage !== 'undefined' ? localStorage : null;
  } catch {
    return null;
  }
}

/**
 * Load whether entering Spy Jam should auto-minimize the bottom PlayerBar.
 * Defaults to true until the user explicitly expands it while inside Spy Jam.
 */
export function loadSpyJamAutoMinimizePreference(
  storage: Pick<Storage, 'getItem'> | null = getDefaultStorage()
): boolean {
  try {
    if (!storage) return true;
    return storage.getItem(SPY_JAM_AUTO_MINIMIZE_PLAYERBAR_KEY) !== 'false';
  } catch {
    return true;
  }
}

/**
 * Persist the user's Spy Jam PlayerBar auto-minimize preference.
 */
export function saveSpyJamAutoMinimizePreference(
  enabled: boolean,
  storage: Pick<Storage, 'setItem'> | null = getDefaultStorage()
): void {
  try {
    storage?.setItem(SPY_JAM_AUTO_MINIMIZE_PLAYERBAR_KEY, enabled ? 'true' : 'false');
  } catch {}
}

/**
 * Compute next PlayerBar state when navigating between views (e.g. entering/leaving 'community' / Spy Jam).
 */
export function applySpyJamViewTransition(
  state: SpyJamPlayerBarState,
  prevView: string,
  nextView: string
): SpyJamPlayerBarState {
  if (nextView === 'community') {
    if (state.autoMinimizeInSpyJam) {
      return { ...state, isMinimized: true };
    }
    return { ...state, isMinimized: state.manuallyMinimizedOutsideSpyJam };
  }

  if (prevView === 'community' && nextView !== 'community') {
    if (!state.manuallyMinimizedOutsideSpyJam) {
      return { ...state, isMinimized: false };
    }
    return { ...state, isMinimized: true };
  }

  return state;
}

/**
 * Compute next PlayerBar state when the user manually toggles minimize/expand.
 * Toggling inside Spy Jam ('community') updates the remembered Spy Jam auto-minimize preference;
 * toggling outside Spy Jam only updates the general manual-minimize state.
 */
export function applyManualPlayerBarToggle(
  state: SpyJamPlayerBarState,
  currentView: string
): SpyJamPlayerBarState {
  const nextMinimized = !state.isMinimized;

  if (currentView === 'community') {
    return {
      isMinimized: nextMinimized,
      autoMinimizeInSpyJam: nextMinimized,
      manuallyMinimizedOutsideSpyJam: nextMinimized === false ? false : state.manuallyMinimizedOutsideSpyJam,
    };
  }

  return {
    isMinimized: nextMinimized,
    autoMinimizeInSpyJam: state.autoMinimizeInSpyJam,
    manuallyMinimizedOutsideSpyJam: nextMinimized,
  };
}
