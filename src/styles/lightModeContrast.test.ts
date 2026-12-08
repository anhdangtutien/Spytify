import { describe, expect, it } from 'vitest';
// @ts-expect-error -- @types/node is not installed in workspace dependencies
import { readFileSync } from 'node:fs';
import karaokeModalSource from '../components/KaraokeModal.tsx?raw';
import albumsViewSource from '../components/AlbumsView.tsx?raw';
import imageCropModalSource from '../components/ImageCropModal.tsx?raw';
import updateModalSource from '../components/UpdateModal.tsx?raw';
import whatsNewModalSource from '../components/WhatsNewModal.tsx?raw';
import onboardingTourSource from '../components/OnboardingTour.tsx?raw';
import appSource from '../App.tsx?raw';

const indexCss: string = readFileSync(new URL('../index.css', import.meta.url), 'utf8');

describe('Light mode CSS & contrast safeguards', () => {
  it('sets light color-scheme and scopes inversions away from data-keep-dark regions', () => {
    expect(indexCss).toMatch(/html\.light-mode\s*\{[^}]*color-scheme:\s*light/i);
    expect(indexCss).toContain(':where(:not([data-keep-dark="true"], [data-keep-dark="true"] *))');
  });

  it('places white-text protection rules AFTER general .light-mode .text-white override', () => {
    const generalTextWhiteIdx = indexCss.indexOf('.light-mode .text-white:where(');
    expect(generalTextWhiteIdx).toBeGreaterThan(-1);

    const protectedSelectors = [
      '.light-mode .bg-slate-900.text-white',
      '.light-mode .bg-red-600.text-white',
      '.light-mode .bg-red-500.text-white',
      '.light-mode .bg-rose-500.text-white',
      '.light-mode .bg-emerald-600.text-white',
      '.light-mode .bg-black\\/80.text-white',
    ];

    for (const selector of protectedSelectors) {
      const idx = indexCss.indexOf(selector);
      expect(idx, `Missing white-text guard for ${selector}`).toBeGreaterThan(generalTextWhiteIdx);
    }
  });

  it('overrides dark-mode-only zinc text and surfaces without substring hover collisions or blanket backdrop whitening', () => {
    expect(indexCss).toContain('.light-mode .text-zinc-100:where(');
    expect(indexCss).toContain('.light-mode .text-zinc-200:where(');
    expect(indexCss).toContain('.light-mode .text-zinc-300:where(');
    expect(indexCss).toContain('.light-mode .text-white\\/90:where(');
    expect(indexCss).toContain('.light-mode .bg-zinc-950:where(');
    expect(indexCss).toContain('bg-zinc-900/');

    // Must not use substring match without token boundary or invert all .bg-black/80 modal backdrops
    expect(indexCss).not.toContain('.light-mode [class*="bg-[#0"]');
    expect(indexCss).not.toMatch(/\.light-mode\s+\.bg-black\\\/80\s*[,{]/);
  });

  it('marks dark media canvases with data-keep-dark="true" and avoids hardcoded dark inline colors in modals', () => {
    expect(karaokeModalSource).toContain('data-keep-dark="true"');
    expect(albumsViewSource).toContain('data-keep-dark="true"');
    expect(imageCropModalSource).toContain('data-keep-dark="true"');
    expect(appSource).toContain('data-keep-dark="true"');

    expect(updateModalSource).not.toContain('#e4e4e7');
    expect(whatsNewModalSource).toContain('getContrastTextColor(accentColor)');
    expect(onboardingTourSource).not.toContain('rgba(255,255,255,0.22)');
  });

  it('uses a soft warm off-white palette while keeping inverted dark CTAs higher-precedence', () => {
    expect(indexCss).toContain('--light-bg-canvas: #ece9e2;');
    expect(indexCss).toContain('--light-bg-surface: #f4f2ec;');

    const bgWhiteIdx = indexCss.indexOf('.light-mode .bg-white:where(');
    const darkCtaIdx = indexCss.indexOf('.light-mode button.bg-white.text-black:where(');
    expect(bgWhiteIdx).toBeGreaterThan(-1);
    expect(darkCtaIdx).toBeGreaterThan(bgWhiteIdx);
  });
});
