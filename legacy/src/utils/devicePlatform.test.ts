import { describe, expect, it } from 'vitest';
import { formatDevicePlatform } from './devicePlatform';

describe('formatDevicePlatform', () => {
  it('formats Windows 11 x64 Tauri WebView2 concisely without 4-part dotted browser versions', () => {
    const out = formatDevicePlatform({
      userAgent:
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/158.0.0.0 Safari/537.36 Edg/158.0.0.0',
      platform: 'Win32',
      platformVersion: '15.0.0',
      architecture: 'x86',
      bitness: '64',
      isDesktop: true,
    });
    expect(out).toBe('Windows 11 (x64) • Spytify Desktop (WebView2 158)');
    expect(out).not.toContain('158.0.0.0');
    expect(out).not.toContain('Win32');
  });

  it('formats Windows 10 x64 Web Chrome accurately', () => {
    const out = formatDevicePlatform({
      userAgent:
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/158.0.0.0 Safari/537.36',
      platform: 'Win32',
      platformVersion: '10.0.0',
      architecture: 'x86',
      bitness: '64',
      isDesktop: false,
    });
    expect(out).toBe('Windows 10 (x64) • Web (Chrome 158)');
  });

  it('formats macOS ARM64 Desktop and Linux Web Firefox cleanly', () => {
    expect(
      formatDevicePlatform({
        userAgent:
          'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.1 Safari/605.1.15',
        platform: 'MacIntel',
        architecture: 'arm',
        isDesktop: true,
      })
    ).toBe('macOS (ARM64) • Spytify Desktop');

    expect(
      formatDevicePlatform({
        userAgent: 'Mozilla/5.0 (X11; Linux x86_64; rv:132.0) Gecko/20100101 Firefox/132.0',
        platform: 'Linux x86_64',
        isDesktop: false,
      })
    ).toBe('Linux (x64) • Web (Firefox 132)');
  });
});
