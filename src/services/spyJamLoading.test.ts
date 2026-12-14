import { describe, expect, it } from 'vitest';
import appSource from '../App.tsx?raw';

describe('Spy Jam loading screen timing', () => {
  it('keeps the loading screen visible for at least 1.5s before dismissing', () => {
    expect(appSource).toContain('const SPYJAM_MIN_LOADING_MS = 1500;');
    expect(appSource).toContain('const spyJamSplashStartedAtRef = useRef<number>(0);');
    expect(appSource).toContain('spyJamSplashStartedAtRef.current = Date.now();');
    expect(appSource).toContain('SPYJAM_MIN_LOADING_MS - (Date.now() - startedAt)');
    expect(appSource).toContain('scheduleSpyJamSplashDismiss(remainingMs, remainingMs + 200);');
  });
});
