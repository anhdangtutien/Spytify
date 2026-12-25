import { describe, expect, it } from 'vitest';
import {
  SPY_JAM_AUTO_MINIMIZE_PLAYERBAR_KEY,
  SpyJamPlayerBarState,
  applyManualPlayerBarToggle,
  applySpyJamViewTransition,
  loadSpyJamAutoMinimizePreference,
  saveSpyJamAutoMinimizePreference,
} from './spyJamPlayerBarPolicy';

function createMemoryStorage(seed: Record<string, string> = {}) {
  const map = new Map<string, string>(Object.entries(seed));
  return {
    getItem: (key: string) => (map.has(key) ? map.get(key)! : null),
    setItem: (key: string, value: string) => {
      map.set(key, String(value));
    },
  };
}

describe('spyJamPlayerBarPolicy', () => {
  it('defaults to auto-minimizing on Spy Jam entry and restores on exit', () => {
    const storage = createMemoryStorage();
    expect(loadSpyJamAutoMinimizePreference(storage)).toBe(true);

    let state: SpyJamPlayerBarState = {
      isMinimized: false,
      autoMinimizeInSpyJam: loadSpyJamAutoMinimizePreference(storage),
      manuallyMinimizedOutsideSpyJam: false,
    };

    state = applySpyJamViewTransition(state, 'home', 'community');
    expect(state.isMinimized).toBe(true);

    state = applySpyJamViewTransition(state, 'community', 'home');
    expect(state.isMinimized).toBe(false);
  });

  it('stops auto-minimizing on future Spy Jam visits once the user expands it inside Spy Jam', () => {
    const storage = createMemoryStorage();
    let state: SpyJamPlayerBarState = {
      isMinimized: false,
      autoMinimizeInSpyJam: true,
      manuallyMinimizedOutsideSpyJam: false,
    };

    // Enter Spy Jam -> auto-minimized
    state = applySpyJamViewTransition(state, 'home', 'community');
    expect(state.isMinimized).toBe(true);

    // User expands PlayerBar inside Spy Jam
    state = applyManualPlayerBarToggle(state, 'community');
    expect(state.isMinimized).toBe(false);
    expect(state.autoMinimizeInSpyJam).toBe(false);
    saveSpyJamAutoMinimizePreference(state.autoMinimizeInSpyJam, storage);

    // Leave to Home and re-enter Spy Jam -> stays expanded
    state = applySpyJamViewTransition(state, 'community', 'home');
    expect(state.isMinimized).toBe(false);

    state = applySpyJamViewTransition(state, 'home', 'community');
    expect(state.isMinimized).toBe(false);

    // Reloading persisted preference preserves false
    expect(loadSpyJamAutoMinimizePreference(storage)).toBe(false);
  });

  it('does NOT change the Spy Jam auto-minimize preference when toggled outside Spy Jam', () => {
    let state: SpyJamPlayerBarState = {
      isMinimized: false,
      autoMinimizeInSpyJam: false,
      manuallyMinimizedOutsideSpyJam: false,
    };

    // Minimize outside Spy Jam (home), then expand again outside
    state = applyManualPlayerBarToggle(state, 'home');
    expect(state.isMinimized).toBe(true);
    expect(state.manuallyMinimizedOutsideSpyJam).toBe(true);
    expect(state.autoMinimizeInSpyJam).toBe(false);

    state = applyManualPlayerBarToggle(state, 'home');
    expect(state.isMinimized).toBe(false);
    expect(state.manuallyMinimizedOutsideSpyJam).toBe(false);
    expect(state.autoMinimizeInSpyJam).toBe(false);

    // Entering Spy Jam still respects autoMinimizeInSpyJam = false
    state = applySpyJamViewTransition(state, 'home', 'community');
    expect(state.isMinimized).toBe(false);
  });

  it('re-enables auto-minimize for future Spy Jam visits when the user collapses it inside Spy Jam', () => {
    const storage = createMemoryStorage({ [SPY_JAM_AUTO_MINIMIZE_PLAYERBAR_KEY]: 'false' });
    let state: SpyJamPlayerBarState = {
      isMinimized: false,
      autoMinimizeInSpyJam: loadSpyJamAutoMinimizePreference(storage),
      manuallyMinimizedOutsideSpyJam: false,
    };

    // Enter Spy Jam -> does not auto-minimize yet
    state = applySpyJamViewTransition(state, 'home', 'community');
    expect(state.isMinimized).toBe(false);

    // User manually collapses PlayerBar inside Spy Jam
    state = applyManualPlayerBarToggle(state, 'community');
    expect(state.isMinimized).toBe(true);
    expect(state.autoMinimizeInSpyJam).toBe(true);
    expect(state.manuallyMinimizedOutsideSpyJam).toBe(false);
    saveSpyJamAutoMinimizePreference(state.autoMinimizeInSpyJam, storage);

    // Leaving Spy Jam restores PlayerBar on Home (was not manually minimized outside)
    state = applySpyJamViewTransition(state, 'community', 'home');
    expect(state.isMinimized).toBe(false);

    // Re-entering Spy Jam auto-minimizes again
    state = applySpyJamViewTransition(state, 'home', 'community');
    expect(state.isMinimized).toBe(true);
    expect(loadSpyJamAutoMinimizePreference(storage)).toBe(true);
  });

  it('keeps PlayerBar minimized across entering and leaving Spy Jam if user manually minimized it outside Spy Jam', () => {
    let state: SpyJamPlayerBarState = {
      isMinimized: false,
      autoMinimizeInSpyJam: false,
      manuallyMinimizedOutsideSpyJam: false,
    };

    // User minimizes while on Home
    state = applyManualPlayerBarToggle(state, 'home');
    expect(state.isMinimized).toBe(true);
    expect(state.manuallyMinimizedOutsideSpyJam).toBe(true);

    // Entering and leaving Spy Jam preserves minimized state
    state = applySpyJamViewTransition(state, 'home', 'community');
    expect(state.isMinimized).toBe(true);
    state = applySpyJamViewTransition(state, 'community', 'home');
    expect(state.isMinimized).toBe(true);

    // Expanding inside Spy Jam clears both flags
    state = applySpyJamViewTransition(state, 'home', 'community');
    state = applyManualPlayerBarToggle(state, 'community');
    expect(state.isMinimized).toBe(false);
    expect(state.autoMinimizeInSpyJam).toBe(false);
    expect(state.manuallyMinimizedOutsideSpyJam).toBe(false);
  });

  it('round-trips loadSpyJamAutoMinimizePreference and saveSpyJamAutoMinimizePreference', () => {
    const storage = createMemoryStorage();
    expect(loadSpyJamAutoMinimizePreference(storage)).toBe(true);

    saveSpyJamAutoMinimizePreference(false, storage);
    expect(storage.getItem(SPY_JAM_AUTO_MINIMIZE_PLAYERBAR_KEY)).toBe('false');
    expect(loadSpyJamAutoMinimizePreference(storage)).toBe(false);

    saveSpyJamAutoMinimizePreference(true, storage);
    expect(storage.getItem(SPY_JAM_AUTO_MINIMIZE_PLAYERBAR_KEY)).toBe('true');
    expect(loadSpyJamAutoMinimizePreference(storage)).toBe(true);
  });
});
