import { describe, expect, it } from 'vitest';
import christmasOverlaySource from '../components/ChristmasOverlay.tsx?raw';
import {
  DEFAULT_MAX_LEDGE_SNOW_PX,
  SNOW_BUCKET_PX,
  brushSnowAt,
  createSnowHeightmap,
  dedupeSnowLedges,
  depositSnow,
  meltSnowHeights,
  relaxSnowHeights,
  resampleSnowHeightmap,
  sampleSnowBurstPoints,
} from './snowAccumulation';

describe('snowAccumulation snowdrift helpers', () => {
  it('initializes heightmap with subtle edge-tapered dusting when seeded and zeroes when unseeded', () => {
    const empty = createSnowHeightmap(160, false);
    expect(empty.length).toBe(Math.ceil(160 / SNOW_BUCKET_PX));
    expect(Array.from(empty).every((v) => v === 0)).toBe(true);

    const seeded = createSnowHeightmap(160, true);
    expect(seeded.length).toBe(Math.ceil(160 / SNOW_BUCKET_PX));
    expect(seeded[Math.floor(seeded.length / 2)]).toBeGreaterThan(0.2);
    expect(seeded[0]).toBeLessThanOrEqual(seeded[3]);
    expect(seeded[seeded.length - 1]).toBeLessThanOrEqual(seeded[seeded.length - 4]);
  });

  it('deposits snow into center and neighboring buckets within maxHeight and keeps edge tapering', () => {
    const heights = createSnowHeightmap(120, false);
    depositSnow(heights, 60, 4, DEFAULT_MAX_LEDGE_SNOW_PX);

    const mid = Math.floor(60 / SNOW_BUCKET_PX);
    expect(heights[mid]).toBeCloseTo(4, 3);
    expect(heights[mid - 1]).toBeGreaterThan(2);
    expect(heights[mid + 1]).toBeGreaterThan(2);
    expect(heights[mid - 2]).toBeGreaterThan(0.5);

    depositSnow(heights, 60, 50, DEFAULT_MAX_LEDGE_SNOW_PX);
    for (const h of heights) {
      expect(h).toBeLessThanOrEqual(DEFAULT_MAX_LEDGE_SNOW_PX);
      expect(h).toBeGreaterThanOrEqual(0);
    }

    depositSnow(heights, 12, 6, DEFAULT_MAX_LEDGE_SNOW_PX);
    depositSnow(heights, 0, 10, DEFAULT_MAX_LEDGE_SNOW_PX);
    expect(heights[0]).toBeLessThan(1.0);
    expect(heights[0]).toBeLessThan(heights[3]);
  });

  it('relaxes sharp spikes into smooth organic snowdrift slopes obeying maxSlope', () => {
    const heights = new Float32Array(20);
    heights[10] = 10;

    for (let pass = 0; pass < 12; pass += 1) {
      relaxSnowHeights(heights, 1.35);
    }

    for (let i = 0; i < heights.length - 1; i += 1) {
      expect(Math.abs(heights[i] - heights[i + 1])).toBeLessThanOrEqual(1.36);
    }
    expect(heights[9]).toBeGreaterThan(1);
    expect(heights[11]).toBeGreaterThan(1);
  });

  it('brushes snow cleanly around cursor x and returns cleared volume', () => {
    const heights = new Float32Array(25).fill(6);
    const brushed = brushSnowAt(heights, 50, 20, 3);
    expect(brushed).toBeGreaterThan(0);

    const mid = Math.floor(50 / SNOW_BUCKET_PX);
    expect(heights[mid]).toBeLessThan(4);
    expect(heights[0]).toBe(6);
    expect(heights[heights.length - 1]).toBe(6);
  });

  it('resamples snow heightmap smoothly when container width changes', () => {
    const prev = new Float32Array(20);
    for (let i = 0; i < prev.length; i += 1) {
      prev[i] = 4;
    }
    const wider = resampleSnowHeightmap(prev, 240);
    expect(wider.length).toBe(Math.ceil(240 / SNOW_BUCKET_PX));
    expect(wider[Math.floor(wider.length / 2)]).toBeGreaterThan(3.5);
  });

  it('dedupes overlapping ledges by keeping higher priority surfaces and capping count', () => {
    const ledges = dedupeSnowLedges(
      [
        { left: 20, right: 600, top: 400, inset: 8, maxHeight: 10, priority: 1 },
        { left: 0, right: 900, top: 405, inset: 0, maxHeight: 10, priority: 3 },
        { left: 20, right: 600, top: 180, inset: 8, maxHeight: 10, priority: 2 },
      ],
      14
    );

    expect(ledges).toHaveLength(2);
    expect(ledges[0].priority).toBe(3);
    expect(ledges[1].top).toBe(180);
  });

  it('melts snow rapidly when rateMultiplier > 1 and samples burst points where snow exists', () => {
    const slow = new Float32Array(20).fill(5);
    const fast = new Float32Array(20).fill(5);

    meltSnowHeights(slow, 0.5, DEFAULT_MAX_LEDGE_SNOW_PX, 1);
    meltSnowHeights(fast, 0.5, DEFAULT_MAX_LEDGE_SNOW_PX, 26);

    expect(slow[0]).toBeGreaterThan(4.9);
    expect(fast[0]).toBeLessThan(slow[0] - 0.3);

    const sparse = new Float32Array(30);
    sparse[5] = 4;
    sparse[15] = 7;
    sparse[25] = 3;
    const bursts = sampleSnowBurstPoints(sparse, 100, 300, 12);
    expect(bursts.length).toBeGreaterThanOrEqual(2);
    expect(bursts.every((p) => p.x >= 100 && p.x <= 400 && p.height > 0.6)).toBe(true);
  });

  it('integrates accumulated snowdrift physics, cursor brushing, and performance guards in ChristmasOverlay', () => {
    expect(christmasOverlaySource).toContain('depositSnow(');
    expect(christmasOverlaySource).toContain('relaxSnowHeights(');
    expect(christmasOverlaySource).toContain('brushSnowAt(');
    expect(christmasOverlaySource).toContain('dedupeSnowLedges(');
    expect(christmasOverlaySource).toContain('new WeakMap<Element, Float32Array>()');
    expect(christmasOverlaySource).toContain('prefers-reduced-motion: reduce');
    expect(christmasOverlaySource).toContain('app-minimized');
    expect(christmasOverlaySource).toContain("const LEDGE_SELECTOR = 'footer[data-tour=\"playerbar\"]';");
    expect(christmasOverlaySource).not.toContain('tracktable-toolbar');
    expect(christmasOverlaySource).toContain('dedupeSnowLedges(candidates, 1)');
    expect(christmasOverlaySource).toContain('ResizeObserver');
    expect(christmasOverlaySource).toContain('playerBarMeltUntil');
    expect(christmasOverlaySource).toContain('sampleSnowBurstPoints(');
    expect(christmasOverlaySource).toContain('snowMeltEnabled');
    expect(christmasOverlaySource).toContain("window.addEventListener('pointerdown', handlePointerDown");
    expect(christmasOverlaySource).not.toContain('getComputedStyle');
    expect(christmasOverlaySource).not.toContain('elementFromPoint');
  });
});
