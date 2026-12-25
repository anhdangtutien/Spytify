export interface DevicePlatformInput {
  userAgent: string;
  platform?: string;
  platformVersion?: string;
  architecture?: string;
  bitness?: string;
  isDesktop?: boolean;
}

function isTauriDesktopRuntime(): boolean {
  if (typeof window === 'undefined') return false;
  return '__TAURI_INTERNALS__' in window || '__TAURI__' in window;
}

function detectWindowsVersion(platformVersion?: string): string {
  const major = Number.parseInt(String(platformVersion || '').split('.')[0] || '', 10);
  if (Number.isFinite(major) && major > 0) {
    return major >= 13 ? 'Windows 11' : 'Windows 10';
  }
  return 'Windows';
}

function detectWindowsArch(ua: string, architecture?: string, bitness?: string): string {
  const cleanArch = String(architecture || '').toLowerCase();
  if (cleanArch.includes('arm') || /\bARM64\b/i.test(ua)) return 'ARM64';
  if (
    cleanArch.includes('x64') ||
    (cleanArch.includes('x86') && String(bitness || '') === '64') ||
    /\b(Win64|x64|WOW64)\b/i.test(ua)
  ) {
    return 'x64';
  }
  if (cleanArch.includes('x86') && String(bitness || '') === '32') return 'x86';
  return '';
}

function resolveOsLabel(input: DevicePlatformInput): string {
  const ua = String(input.userAgent || '');
  const plat = String(input.platform || '');
  const cleanArch = String(input.architecture || '').toLowerCase();

  if (/Android/i.test(ua)) return 'Android';
  if (/\b(iPhone|iPad|iPod)\b/i.test(ua)) return 'iOS';

  if (/Windows/i.test(ua) || /^Win/i.test(plat)) {
    const winName = detectWindowsVersion(input.platformVersion);
    const arch = detectWindowsArch(ua, input.architecture, input.bitness);
    return arch ? `${winName} (${arch})` : winName;
  }

  if (/Mac OS X|Macintosh/i.test(ua) || /^Mac/i.test(plat)) {
    const macArch = cleanArch.includes('arm')
      ? 'ARM64'
      : cleanArch.includes('x86')
      ? 'Intel'
      : '';
    return macArch ? `macOS (${macArch})` : 'macOS';
  }

  if (/Linux/i.test(ua) || /Linux/i.test(plat)) {
    const linuxArch = cleanArch.includes('arm') || /\baarch64|arm64\b/i.test(ua)
      ? 'ARM64'
      : /\bx86_64|x64\b/i.test(ua)
      ? 'x64'
      : '';
    return linuxArch ? `Linux (${linuxArch})` : 'Linux';
  }

  return 'Unknown OS';
}

function resolveRuntimeLabel(ua: string, osLabel: string, isDesktop: boolean): string {
  const edgeMajor = ua.match(/\bEdgA?\/(\d+)/)?.[1];
  const chromeMajor = ua.match(/\bChrome\/(\d+)/)?.[1];
  const firefoxMajor = ua.match(/\bFirefox\/(\d+)/)?.[1];
  const safariMajor = ua.match(/\bVersion\/(\d+)[^)]*\bSafari\//)?.[1];

  if (isDesktop) {
    if (osLabel.startsWith('Windows') && edgeMajor) {
      return `Spytify Desktop (WebView2 ${edgeMajor})`;
    }
    return 'Spytify Desktop';
  }

  if (edgeMajor) return `Web (Edge ${edgeMajor})`;
  if (chromeMajor) return `Web (Chrome ${chromeMajor})`;
  if (firefoxMajor) return `Web (Firefox ${firefoxMajor})`;
  if (safariMajor) return `Web (Safari ${safariMajor})`;
  return 'Web';
}

/**
 * Formats OS, architecture, and runtime/engine into a concise single-line device string
 * without four-part IP-like version numbers (avoiding Gmail auto-linking quirks).
 */
export function formatDevicePlatform(input: DevicePlatformInput): string {
  const ua = String(input.userAgent || '');
  const isDesktop = typeof input.isDesktop === 'boolean' ? input.isDesktop : isTauriDesktopRuntime();
  const osLabel = resolveOsLabel(input);
  const runtimeLabel = resolveRuntimeLabel(ua, osLabel, isDesktop);
  return `${osLabel} • ${runtimeLabel}`.slice(0, 120);
}

export function getReadableDevicePlatformSync(): string {
  if (typeof navigator === 'undefined') return 'Desktop';
  return formatDevicePlatform({
    userAgent: navigator.userAgent || '',
    platform: navigator.platform || '',
    isDesktop: isTauriDesktopRuntime(),
  });
}

export async function detectReadableDevicePlatform(): Promise<string> {
  if (typeof navigator === 'undefined') return 'Desktop';
  const ua = navigator.userAgent || '';
  const platform = navigator.platform || '';
  const isDesktop = isTauriDesktopRuntime();
  let platformVersion: string | undefined;
  let architecture: string | undefined;
  let bitness: string | undefined;

  try {
    const uad = (navigator as Navigator & {
      userAgentData?: {
        platform?: string;
        getHighEntropyValues?: (hints: string[]) => Promise<{
          platformVersion?: string;
          architecture?: string;
          bitness?: string;
        }>;
      };
    }).userAgentData;
    if (uad?.getHighEntropyValues) {
      const high = await uad.getHighEntropyValues(['platformVersion', 'architecture', 'bitness']);
      platformVersion = high?.platformVersion;
      architecture = high?.architecture;
      bitness = high?.bitness;
    }
  } catch {}

  return formatDevicePlatform({
    userAgent: ua,
    platform,
    platformVersion,
    architecture,
    bitness,
    isDesktop,
  });
}
