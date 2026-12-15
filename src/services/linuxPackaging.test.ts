import { describe, expect, it } from 'vitest';
import libSource from '../../src-tauri/src/lib.rs?raw';
import workflowSource from '../../.github/workflows/build-release.yml?raw';
import hideWorkflowSource from '../../.github/workflows/hide-old-releases.yml?raw';
import checksumWorkflowSource from '../../.github/workflows/release-checksums.yml?raw';
import packageJson from '../../package.json?raw';
import tauriConf from '../../src-tauri/tauri.conf.json?raw';
import cargoToml from '../../src-tauri/Cargo.toml?raw';
import updaterSource from '../services/updater.ts?raw';

describe('Linux 1.5.7 packaging fixes', () => {
  it('disables the WebKitGTK DMA-BUF renderer by default for every Linux package (not only AppImage)', () => {
    expect(libSource).toContain('this now applies to EVERY Linux package (AppImage, .deb, portable tar)');
    expect(libSource).not.toContain('let is_appimage = std::env::var_os("APPIMAGE").is_some();');
    const linuxBlock = libSource.slice(libSource.indexOf('#[cfg(target_os = "linux")]', libSource.indexOf('pub fn run()')));
    expect(linuxBlock).toContain('if std::env::var_os("WEBKIT_DISABLE_DMABUF_RENDERER").is_none() {');
    expect(linuxBlock).toContain('std::env::set_var("WEBKIT_DISABLE_DMABUF_RENDERER", "1");');
  });

  it('ships a FUSE-free portable Linux tarball alongside AppImage and .deb', () => {
    expect(workflowSource).toContain('Build portable Linux tarball (no FUSE required)');
    expect(workflowSource).toContain("--appimage-extract");
    expect(workflowSource).toContain('"./$APPIMAGE" --appimage-extract');
    expect(workflowSource).toContain('Spytify-${VERSION}-linux-x64/Spytify.sh');
    expect(workflowSource).toContain('Spytify_${VERSION}_linux-x64-portable.tar.gz');
    expect(workflowSource).toContain('export WEBKIT_DISABLE_DMABUF_RENDERER="${WEBKIT_DISABLE_DMABUF_RENDERER:-1}"');
    expect(workflowSource).toContain('exec "$DIR/AppRun" "$@"');
    expect(workflowSource).toContain('gh release upload');
    expect(workflowSource).toContain('args: --bundles deb,appimage');
    // SHA256SUMS-linux and artifact upload include the portable tarball.
    expect(workflowSource).toContain('if (!/\\.(AppImage|deb)$/i.test(name) && !/linux-x64-portable\\.tar\\.gz$/i.test(name)) continue;');
    expect(workflowSource).toContain('src-tauri/target/release/bundle/appimage/*portable.tar.gz');
    expect(checksumWorkflowSource).toContain("'SHA256SUMS-linux.txt': /\\.(AppImage|deb|tar\\.gz)$/i,");
  });

  it('keeps v1.5.7 as the fallback release while protecting v1.5.8 from pruning', () => {
    expect(hideWorkflowSource).toContain("const PROTECTED_TAGS = new Set(['v1.5.7', 'v1.5.8']);");
    expect(workflowSource).toContain("const PROTECTED_TAGS = new Set(['v1.5.7', 'v1.5.8']);");
    expect(workflowSource).toContain('Fix triệt để Linux');
  });

  it('bumps every runtime version source to 1.5.8', () => {
    expect(packageJson).toContain('"version": "1.5.8"');
    expect(tauriConf).toContain('"version": "1.5.8"');
    expect(cargoToml).toMatch(/^version = "1\.5\.8"$/m);
    expect(updaterSource).toContain("export const CURRENT_VERSION = '1.5.8';");
  });
});
