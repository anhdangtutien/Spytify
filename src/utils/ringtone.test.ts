import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
// @ts-expect-error -- @types/node is not installed in workspace dependencies
import { statSync } from 'node:fs';

interface MockAudioInstance {
  src: string;
  loop: boolean;
  preload: string;
  volume: number;
  currentTime: number;
  paused: boolean;
  play: ReturnType<typeof vi.fn>;
  pause: ReturnType<typeof vi.fn>;
}

describe('Call ringtone playback', () => {
  let instances: MockAudioInstance[] = [];
  let mod: typeof import('./ringtone');

  beforeEach(async () => {
    vi.resetModules();
    instances = [];
    vi.stubGlobal('window', {
      addEventListener: vi.fn(),
      removeEventListener: vi.fn(),
    });
    vi.stubGlobal(
      'Audio',
      vi.fn().mockImplementation(function MockAudio(this: MockAudioInstance, src: string) {
        this.src = src;
        this.loop = false;
        this.preload = '';
        this.volume = 1;
        this.currentTime = 0;
        this.paused = true;
        this.play = vi.fn(() => {
          this.paused = false;
          return Promise.resolve();
        });
        this.pause = vi.fn(() => {
          this.paused = true;
        });
        instances.push(this);
        return this;
      })
    );
    mod = await import('./ringtone');
  });

  afterEach(() => {
    mod?.stopIncomingRingtone();
    vi.unstubAllGlobals();
  });

  it('bundles a non-empty custom call-ringtone.mp3 asset on disk', () => {
    const assetPath = new URL('../assets/call-ringtone.mp3', import.meta.url);
    const stats = statSync(assetPath);
    expect(stats.size).toBeGreaterThan(10_000);
    expect(mod.CALL_RINGTONE_URL).toContain('call-ringtone');
  });

  it('plays the custom MP3 at incoming volume (0.85) with looping enabled for dm calls', () => {
    mod.startIncomingRingtone('dm', 'app');

    expect(instances).toHaveLength(1);
    const audio = instances[0];
    expect(audio.src).toBe(mod.CALL_RINGTONE_URL);
    expect(audio.loop).toBe(true);
    expect(audio.volume).toBe(0.85);
    expect(audio.play).toHaveBeenCalledTimes(1);
  });

  it('plays the custom MP3 at softer ringback volume (0.55) for outgoing calls', () => {
    mod.startIncomingRingtone('outgoing', 'dm_outgoing');

    expect(instances).toHaveLength(1);
    const audio = instances[0];
    expect(audio.loop).toBe(true);
    expect(audio.volume).toBe(0.55);
    expect(audio.play).toHaveBeenCalledTimes(1);
  });

  it('does not reset currentTime or double-restart when called repeatedly with the same variant & owner', () => {
    mod.startIncomingRingtone('voice', 'community');
    const audio = instances[0];
    audio.currentTime = 4.25;

    mod.startIncomingRingtone('voice', 'community');

    expect(audio.play).toHaveBeenCalledTimes(1);
    expect(audio.currentTime).toBe(4.25);
  });

  it('isolates stop calls by owner and pauses/resets when matching owner stops ringing', () => {
    mod.startIncomingRingtone('dm', 'app');
    const audio = instances[0];
    audio.currentTime = 2.5;

    mod.stopIncomingRingtone('other_owner');
    expect(audio.pause).not.toHaveBeenCalled();
    expect(audio.currentTime).toBe(2.5);

    mod.stopIncomingRingtone('app');
    expect(audio.pause).toHaveBeenCalledTimes(1);
    expect(audio.currentTime).toBe(0);
  });

  it('pre-primes HTMLAudioElement silently on first pointerdown user gesture before any call arrives', async () => {
    const pointerDownHandler = (
      window.addEventListener as unknown as ReturnType<typeof vi.fn>
    ).mock.calls.find(call => call[0] === 'pointerdown')?.[1] as (() => void) | undefined;

    expect(typeof pointerDownHandler).toBe('function');
    pointerDownHandler?.();

    expect(instances).toHaveLength(1);
    const audio = instances[0];
    expect(audio.play).toHaveBeenCalledTimes(1);
    await Promise.resolve();
    expect(audio.pause).toHaveBeenCalledTimes(1);
  });

  it('keeps ringing across dual owners (community + app) until all active owners stop', () => {
    mod.startIncomingRingtone('dm', 'app');
    const audio = instances[0];
    audio.currentTime = 3.1;

    mod.startIncomingRingtone('dm', 'community');
    expect(audio.play).toHaveBeenCalledTimes(1);
    expect(audio.currentTime).toBe(3.1);

    mod.stopIncomingRingtone('app');
    expect(audio.pause).not.toHaveBeenCalled();

    mod.stopIncomingRingtone('community');
    expect(audio.pause).toHaveBeenCalledTimes(1);
    expect(audio.currentTime).toBe(0);
  });
});
