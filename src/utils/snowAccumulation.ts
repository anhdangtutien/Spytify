export const SNOW_BUCKET_PX = 4;
export const DEFAULT_MAX_LEDGE_SNOW_PX = 10;
export const DEFAULT_MAX_FLOOR_SNOW_PX = 13;

export interface SnowLedgeRect {
  left: number;
  right: number;
  top: number;
  inset: number;
  maxHeight: number;
  priority: number;
}

const EDGE_TAPER_WEIGHTS = [0.12, 0.45, 0.8] as const;

export function taperEdgeHeights(heights: Float32Array): void {
  const len = heights.length;
  if (len === 0) return;
  const edgeCount = Math.min(EDGE_TAPER_WEIGHTS.length, Math.floor(len / 2));
  for (let i = 0; i < edgeCount; i += 1) {
    const cap = EDGE_TAPER_WEIGHTS[i];
    if (heights[i] > 0) {
      heights[i] = Math.min(heights[i], heights[Math.min(len - 1, edgeCount)] * cap + 0.65 * cap);
    }
    const rightIdx = len - 1 - i;
    if (heights[rightIdx] > 0) {
      heights[rightIdx] = Math.min(
        heights[rightIdx],
        heights[Math.max(0, len - 1 - edgeCount)] * cap + 0.65 * cap
      );
    }
  }
}

export function createSnowHeightmap(widthPx: number, seedDusting = true): Float32Array {
  const buckets = Math.max(4, Math.ceil(Math.max(SNOW_BUCKET_PX * 4, widthPx) / SNOW_BUCKET_PX));
  const heights = new Float32Array(buckets);
  if (!seedDusting) return heights;

  for (let i = 0; i < buckets; i += 1) {
    const norm = buckets > 1 ? i / (buckets - 1) : 0.5;
    const wave =
      0.5 +
      0.3 * Math.sin(norm * Math.PI * 5.2) +
      0.2 * Math.cos(norm * Math.PI * 11.4);
    heights[i] = Math.max(0.35, Math.min(1.6, 0.45 + wave * 0.95));
  }
  taperEdgeHeights(heights);
  return heights;
}

export function resampleSnowHeightmap(prev: Float32Array, newWidthPx: number): Float32Array {
  const targetLen = Math.max(4, Math.ceil(Math.max(SNOW_BUCKET_PX * 4, newWidthPx) / SNOW_BUCKET_PX));
  if (prev.length === targetLen) return prev;
  if (prev.length === 0) return createSnowHeightmap(newWidthPx, true);

  const next = new Float32Array(targetLen);
  const srcLast = prev.length - 1;
  const dstLast = Math.max(1, targetLen - 1);

  for (let i = 0; i < targetLen; i += 1) {
    const srcPos = (i / dstLast) * srcLast;
    const lo = Math.floor(srcPos);
    const hi = Math.min(srcLast, lo + 1);
    const t = srcPos - lo;
    next[i] = prev[lo] * (1 - t) + prev[hi] * t;
  }
  taperEdgeHeights(next);
  return next;
}

export function depositSnow(
  heights: Float32Array,
  localX: number,
  amount: number,
  maxHeight: number
): void {
  const len = heights.length;
  if (len === 0 || amount <= 0 || maxHeight <= 0) return;
  const center = Math.max(0, Math.min(len - 1, Math.floor(localX / SNOW_BUCKET_PX)));
  const kernel = [
    [0, 1],
    [-1, 0.65],
    [1, 0.65],
    [-2, 0.25],
    [2, 0.25],
  ] as const;

  for (const [offset, weight] of kernel) {
    const idx = center + offset;
    if (idx < 0 || idx >= len) continue;
    heights[idx] = Math.min(maxHeight, Math.max(0, heights[idx] + amount * weight));
  }
  taperEdgeHeights(heights);
}

export function relaxSnowHeights(heights: Float32Array, maxSlope = 1.35): void {
  const len = heights.length;
  if (len < 2) return;

  for (let i = 0; i < len - 1; i += 1) {
    const diff = heights[i] - heights[i + 1];
    if (diff > maxSlope) {
      const shift = (diff - maxSlope) * 0.45;
      heights[i] -= shift;
      heights[i + 1] += shift;
    }
  }
  for (let i = len - 1; i > 0; i -= 1) {
    const diff = heights[i] - heights[i - 1];
    if (diff > maxSlope) {
      const shift = (diff - maxSlope) * 0.45;
      heights[i] -= shift;
      heights[i - 1] += shift;
    }
  }
  taperEdgeHeights(heights);
}

export function meltSnowHeights(
  heights: Float32Array,
  dtSec: number,
  maxHeight: number,
  rateMultiplier = 1
): void {
  if (dtSec <= 0 || rateMultiplier <= 0) return;
  const nearCap = Math.max(0, maxHeight * 0.8);
  const scale = rateMultiplier;
  const fastMelt = 0.05 * scale * dtSec;
  const slowMelt = (scale > 1 ? 0.035 * scale : 0.015) * dtSec;

  for (let i = 0; i < heights.length; i += 1) {
    const val = heights[i];
    if (val <= 0) continue;
    const rate = val >= nearCap ? fastMelt : slowMelt;
    heights[i] = Math.max(0, val - rate);
  }
}

export function sampleSnowBurstPoints(
  heights: Float32Array,
  startX: number,
  spanWidth: number,
  maxPoints = 18
): Array<{ x: number; height: number }> {
  const len = heights.length;
  if (len === 0 || spanWidth <= 0 || maxPoints <= 0) return [];

  const activeIndices: number[] = [];
  for (let i = 0; i < len; i += 1) {
    if (heights[i] > 0.6) activeIndices.push(i);
  }
  if (activeIndices.length === 0) return [];

  const count = Math.min(maxPoints, activeIndices.length);
  const stride = activeIndices.length / count;
  const denom = Math.max(1, len - 1);
  const points: Array<{ x: number; height: number }> = [];

  for (let k = 0; k < count; k += 1) {
    const idx = activeIndices[Math.min(activeIndices.length - 1, Math.floor(k * stride))];
    points.push({
      x: startX + (idx / denom) * spanWidth,
      height: heights[idx],
    });
  }
  return points;
}

export function brushSnowAt(
  heights: Float32Array,
  localX: number,
  radiusPx = 26,
  strength = 1.8
): number {
  const len = heights.length;
  if (len === 0 || radiusPx <= 0 || strength <= 0) return 0;

  const center = localX / SNOW_BUCKET_PX;
  const radiusBuckets = Math.max(1, radiusPx / SNOW_BUCKET_PX);
  const start = Math.max(0, Math.floor(center - radiusBuckets));
  const end = Math.min(len - 1, Math.ceil(center + radiusBuckets));

  let brushedTotal = 0;
  for (let i = start; i <= end; i += 1) {
    const dist = Math.abs(i - center);
    if (dist > radiusBuckets) continue;
    const falloff = Math.max(0, 1 - dist / radiusBuckets);
    const prev = heights[i];
    if (prev <= 0) continue;
    const next = Math.max(0, prev - strength * falloff);
    brushedTotal += prev - next;
    heights[i] = next;
  }
  return brushedTotal;
}

export function dedupeSnowLedges<T extends SnowLedgeRect>(
  candidates: T[],
  maxLedges = 14
): T[] {
  const sorted = [...candidates].sort((a, b) => {
    if (b.priority !== a.priority) return b.priority - a.priority;
    return b.right - b.left - (a.right - a.left);
  });

  const accepted: T[] = [];
  for (const cand of sorted) {
    if (accepted.length >= maxLedges) break;
    const candLeft = cand.left + cand.inset;
    const candRight = cand.right - cand.inset;
    const candWidth = candRight - candLeft;
    if (candWidth <= 8) continue;

    const overlapsExisting = accepted.some((existing) => {
      if (Math.abs(existing.top - cand.top) >= 16) return false;
      const exLeft = existing.left + existing.inset;
      const exRight = existing.right - existing.inset;
      const overlapWidth = Math.max(0, Math.min(exRight, candRight) - Math.max(exLeft, candLeft));
      if (overlapWidth <= 0) return false;
      const minWidth = Math.max(1, Math.min(exRight - exLeft, candWidth));
      return overlapWidth / minWidth > 0.35;
    });

    if (!overlapsExisting) {
      accepted.push(cand);
    }
  }
  return accepted;
}
