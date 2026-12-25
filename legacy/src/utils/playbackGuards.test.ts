import { describe, expect, it } from 'vitest';
import { adjustVolumeByKey } from './trackUtils';
import appSource from '../App.tsx?raw';
import playerBarSource from '../components/PlayerBar.tsx?raw';
import miniBarSource from '../components/DesktopMiniBar.tsx?raw';

describe('adjustVolumeByKey', () => {
  it('adjusts volume by 0.05 for Arrow keys and 0.01 when Shift is held', () => {
    expect(adjustVolumeByKey(0.5, 'ArrowUp')).toBe(0.55);
    expect(adjustVolumeByKey(0.5, 'ArrowRight')).toBe(0.55);
    expect(adjustVolumeByKey(0.5, 'ArrowDown')).toBe(0.45);
    expect(adjustVolumeByKey(0.5, 'ArrowLeft')).toBe(0.45);

    expect(adjustVolumeByKey(0.5, 'ArrowUp', true)).toBe(0.51);
    expect(adjustVolumeByKey(0.5, 'ArrowDown', true)).toBe(0.49);
  });

  it('handles PageUp, PageDown, Home, End, clamping, and non-volume keys', () => {
    expect(adjustVolumeByKey(0.5, 'PageUp')).toBe(0.6);
    expect(adjustVolumeByKey(0.5, 'PageDown')).toBe(0.4);
    expect(adjustVolumeByKey(0.5, 'Home')).toBe(0);
    expect(adjustVolumeByKey(0.5, 'End')).toBe(1);

    expect(adjustVolumeByKey(0.98, 'ArrowUp')).toBe(1);
    expect(adjustVolumeByKey(0.02, 'ArrowDown')).toBe(0);

    expect(adjustVolumeByKey(0.5, 'a')).toBeNull();
    expect(adjustVolumeByKey(0.5, 'Enter')).toBeNull();
  });
});

describe('Dual-audio prevention guards', () => {
  it('gates visibility handover behind mobile-web host check and unmounts YT iframes', () => {
    const visMatch = appSource.match(/const handleVisibilityState = \(\) => \{([\s\S]*?)\n    \};/);
    expect(visMatch).not.toBeNull();
    const visBlock = visMatch![1];
    expect(visBlock).toContain('isMobileWebHost');
    expect(visBlock).toContain('unmountAllYtIframes()');
    expect(visBlock).toContain('trackUsesHtmlAudio');
  });

  it('unmounts YouTube iframes on non-crossfade YouTube Music stream fallback', () => {
    const fbMatch = appSource.match(/const fallbackToYoutubeMusicStream = async \([\s\S]*?\n  \};/);
    expect(fbMatch).not.toBeNull();
    expect(fbMatch![0]).toContain('unmountAllYtIframes()');
  });

  it('guards handleYtIframeLoad against inactive channels and paused playback', () => {
    const loadMatch = appSource.match(/const handleYtIframeLoad = \(channel: 1 \| 2\) => \{([\s\S]*?)\n  \};/);
    expect(loadMatch).not.toBeNull();
    const loadBlock = loadMatch![1];
    expect(loadBlock).toContain('activeYtChannelRef.current !== channel');
    expect(loadBlock).toContain('!isPlayingRef.current');
    expect(loadBlock).toContain('userInitiatedPauseRef.current');
  });

  it('wires adjustVolumeByKey into PlayerBar and DesktopMiniBar keyboard handlers', () => {
    expect(playerBarSource).toContain('adjustVolumeByKey');
    expect(playerBarSource).toContain('onKeyDown={handleVolumeKeyDown}');
    expect(miniBarSource).toContain('adjustVolumeByKey');
    expect(miniBarSource).toContain('onKeyDown={handleVolumeKeyDown}');
  });
});
