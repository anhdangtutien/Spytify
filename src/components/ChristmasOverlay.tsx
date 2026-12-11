import React, { useEffect, useRef } from 'react';
import { getPerformanceProfile, PERFORMANCE_MODE_EVENT } from '../utils/performanceMode';
import {
  DEFAULT_MAX_FLOOR_SNOW_PX,
  DEFAULT_MAX_LEDGE_SNOW_PX,
  SNOW_BUCKET_PX,
  SnowLedgeRect,
  brushSnowAt,
  createSnowHeightmap,
  dedupeSnowLedges,
  depositSnow,
  meltSnowHeights,
  relaxSnowHeights,
  resampleSnowHeightmap,
  sampleSnowBurstPoints,
} from '../utils/snowAccumulation';

interface ChristmasOverlayProps {
  themeMode: 'dark' | 'light';
  showSnow: boolean;
  snowMeltEnabled?: boolean;
}

interface SnowflakeParticle {
  x: number;
  y: number;
  r: number;
  speedY: number;
  driftPhase: number;
  driftSpeed: number;
  driftAmp: number;
  alpha: number;
  isGoldSparkle: boolean;
  isStar: boolean;
}

interface ScatterFlake {
  x: number;
  y: number;
  vx: number;
  vy: number;
  r: number;
  life: number;
  maxLife: number;
}

interface ActiveLedge extends SnowLedgeRect {
  el: Element | null;
  heights: Float32Array;
  landingChance: number;
  isFloor?: boolean;
}

const FAIRY_BULB_COLORS = [
  '#ef4444', // crimson
  '#facc15', // warm gold
  '#34d399', // evergreen emerald
  '#60a5fa', // frost blue
] as const;

const LEDGE_SELECTOR = 'footer[data-tour="playerbar"]';

function drawFourPointStar(
  ctx: CanvasRenderingContext2D,
  cx: number,
  cy: number,
  outerR: number,
  fillStyle: string
) {
  const innerR = outerR * 0.36;
  ctx.beginPath();
  for (let i = 0; i < 8; i += 1) {
    const angle = (i * Math.PI) / 4;
    const radius = i % 2 === 0 ? outerR : innerR;
    const px = cx + Math.cos(angle) * radius;
    const py = cy + Math.sin(angle) * radius;
    if (i === 0) ctx.moveTo(px, py);
    else ctx.lineTo(px, py);
  }
  ctx.closePath();
  ctx.fillStyle = fillStyle;
  ctx.fill();
}

function renderSnowdrift(
  ctx: CanvasRenderingContext2D,
  ledge: ActiveLedge,
  isLight: boolean
) {
  const spanWidth = ledge.right - ledge.inset - (ledge.left + ledge.inset);
  if (spanWidth <= 8 || ledge.heights.length < 2) return;

  const baseY = ledge.isFloor ? ledge.top : ledge.top + 0.75;
  const startX = ledge.left + ledge.inset;
  const heights = ledge.heights;
  const len = heights.length;
  const stepX = spanWidth / Math.max(1, len - 1);

  let maxH = 0;
  for (let i = 0; i < len; i += 1) {
    if (heights[i] > maxH) maxH = heights[i];
  }
  if (maxH < 0.25) return;

  ctx.beginPath();
  ctx.moveTo(startX, baseY);
  ctx.lineTo(startX, baseY - heights[0]);

  for (let i = 0; i < len - 1; i += 1) {
    const x1 = startX + i * stepX;
    const y1 = baseY - heights[i];
    const x2 = startX + (i + 1) * stepX;
    const y2 = baseY - heights[i + 1];
    const midX = (x1 + x2) * 0.5;
    const midY = (y1 + y2) * 0.5;
    ctx.quadraticCurveTo(x1, y1, midX, midY);
  }

  const endX = startX + spanWidth;
  ctx.lineTo(endX, baseY - heights[len - 1]);
  ctx.lineTo(endX, baseY);
  ctx.closePath();

  const gradient = ctx.createLinearGradient(0, baseY - maxH - 1, 0, baseY + 1);
  if (isLight) {
    gradient.addColorStop(0, 'rgba(255, 255, 255, 0.97)');
    gradient.addColorStop(1, 'rgba(224, 242, 254, 0.85)');
  } else {
    gradient.addColorStop(0, 'rgba(255, 255, 255, 0.95)');
    gradient.addColorStop(1, 'rgba(219, 234, 254, 0.74)');
  }
  ctx.fillStyle = gradient;
  ctx.fill();

  // Crisp top snow ridge highlight (icy blue outline in Light Mode for contrast)
  ctx.beginPath();
  ctx.moveTo(startX, baseY - heights[0]);
  for (let i = 0; i < len - 1; i += 1) {
    const x1 = startX + i * stepX;
    const y1 = baseY - heights[i];
    const x2 = startX + (i + 1) * stepX;
    const y2 = baseY - heights[i + 1];
    ctx.quadraticCurveTo(x1, y1, (x1 + x2) * 0.5, (y1 + y2) * 0.5);
  }
  ctx.lineTo(endX, baseY - heights[len - 1]);
  ctx.lineWidth = isLight ? 1.05 : 0.85;
  ctx.strokeStyle = isLight ? 'rgba(125, 175, 224, 0.52)' : 'rgba(255, 255, 255, 0.92)';
  ctx.stroke();
}

export const ChristmasOverlay: React.FC<ChristmasOverlayProps> = React.memo(({
  themeMode,
  showSnow,
  snowMeltEnabled = true,
}) => {
  const isLight = themeMode === 'light';
  const canvasRef = useRef<HTMLCanvasElement | null>(null);

  useEffect(() => {
    if (!showSnow) return;
    const canvas = canvasRef.current;
    if (!canvas) return;
    const ctx = canvas.getContext('2d');
    if (!ctx) return;

    const prefersReducedMotion =
      typeof window !== 'undefined' &&
      typeof window.matchMedia === 'function' &&
      window.matchMedia('(prefers-reduced-motion: reduce)').matches;
    if (prefersReducedMotion) return;

    let width = window.innerWidth || 1280;
    let height = window.innerHeight || 720;
    let dpr = 1;

    const ledgeHeightmaps = new WeakMap<Element, Float32Array>();
    let floorHeights = createSnowHeightmap(width, true);
    let activeLedges: ActiveLedge[] = [];
    let hasPlayerBarLedge = false;
    let needsRescan = true;
    let lastScanAt = 0;

    let observedPlayerBar: Element | null = null;
    let lastPlayerBarTop: number | null = null;
    let playerBarTrackUntil = 0;
    let playerBarMeltUntil = 0;
    let playerBarObserver: ResizeObserver | null = null;

    const findFooterLedge = (): ActiveLedge | undefined =>
      activeLedges.find((l) => l.el && l.el.tagName.toLowerCase() === 'footer');

    const scatterFlakes: ScatterFlake[] = [];
    const MAX_SCATTER_FLAKES = 28;
    const spawnBrushScatter = (x: number, y: number, count = 3) => {
      for (let i = 0; i < count; i += 1) {
        if (scatterFlakes.length >= MAX_SCATTER_FLAKES) break;
        scatterFlakes.push({
          x: x + (Math.random() - 0.5) * 16,
          y: y - 1 - Math.random() * 4,
          vx: (Math.random() - 0.5) * 38,
          vy: -16 - Math.random() * 24,
          r: 0.9 + Math.random() * 1.1,
          life: 0,
          maxLife: 0.45 + Math.random() * 0.32,
        });
      }
    };

    const spawnMeltCascade = (ledge: ActiveLedge, originTop: number, downward: boolean) => {
      const startX = ledge.left + ledge.inset;
      const spanWidth = ledge.right - ledge.inset - startX;
      const points = sampleSnowBurstPoints(ledge.heights, startX, spanWidth, 16);
      for (const pt of points) {
        if (scatterFlakes.length >= MAX_SCATTER_FLAKES) break;
        scatterFlakes.push({
          x: pt.x + (Math.random() - 0.5) * 8,
          y: originTop - Math.min(4, pt.height * 0.5),
          vx: (Math.random() - 0.5) * 26,
          vy: downward ? 8 + Math.random() * 20 : -14 - Math.random() * 20,
          r: 1.0 + Math.random() * 1.2,
          life: 0,
          maxLife: 0.5 + Math.random() * 0.35,
        });
      }
    };

    const handlePlayerBarDelta = (newTop: number) => {
      const now = performance.now();
      playerBarTrackUntil = now + 550;
      if (snowMeltEnabled && lastPlayerBarTop !== null) {
        const delta = newTop - lastPlayerBarTop;
        const footerLedge = findFooterLedge();
        if (delta > 2) {
          playerBarMeltUntil = now + 700;
          if (footerLedge) {
            spawnMeltCascade(footerLedge, lastPlayerBarTop, true);
          }
        } else if (delta < -2 && footerLedge) {
          spawnMeltCascade(footerLedge, lastPlayerBarTop, false);
        }
      }
      lastPlayerBarTop = newTop;
    };

    if (typeof ResizeObserver !== 'undefined') {
      playerBarObserver = new ResizeObserver(() => {
        if (!observedPlayerBar || !observedPlayerBar.isConnected) return;
        const rect = observedPlayerBar.getBoundingClientRect();
        handlePlayerBarDelta(rect.top);
      });
    }

    const resize = () => {
      width = window.innerWidth || 1280;
      height = window.innerHeight || 720;
      dpr = 1;
      canvas.width = Math.round(width * dpr);
      canvas.height = Math.round(height * dpr);
      ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
      floorHeights = resampleSnowHeightmap(floorHeights, width);
      needsRescan = true;
    };
    resize();

    const scanLedges = () => {
      const candidates: Array<SnowLedgeRect & { el: Element; landingChance: number }> = [];
      const nodes = document.querySelectorAll(LEDGE_SELECTOR);
      hasPlayerBarLedge = false;
      let nextFooterEl: Element | null = null;

      nodes.forEach((el) => {
        const rect = el.getBoundingClientRect();
        if (rect.width < 120 || rect.height < 20) return;
        if (rect.top < 46 || rect.top > height - 10) return;
        if (rect.right <= 8 || rect.left >= width - 8) return;

        const isFooter = el.tagName.toLowerCase() === 'footer';
        if (isFooter) {
          hasPlayerBarLedge = true;
          nextFooterEl = el;
          if (lastPlayerBarTop === null) {
            lastPlayerBarTop = rect.top;
          }
        }

        const inset = isFooter ? 0 : 10;
        const usableWidth = rect.right - inset - (rect.left + inset);
        if (usableWidth < 40) return;

        candidates.push({
          el,
          left: Math.max(0, rect.left),
          right: Math.min(width, rect.right),
          top: rect.top,
          inset,
          maxHeight: DEFAULT_MAX_LEDGE_SNOW_PX,
          priority: isFooter ? 3 : 2,
          landingChance: isFooter ? 0.9 : 0.55,
        });
      });

      if (nextFooterEl !== observedPlayerBar) {
        playerBarObserver?.disconnect();
        observedPlayerBar = nextFooterEl;
        if (observedPlayerBar) {
          playerBarObserver?.observe(observedPlayerBar);
        }
      }

      const deduped = dedupeSnowLedges(candidates, 1);
      activeLedges = deduped.map((item) => {
        const spanWidth = item.right - item.inset - (item.left + item.inset);
        const existing = ledgeHeightmaps.get(item.el);
        const heights = existing
          ? resampleSnowHeightmap(existing, spanWidth)
          : createSnowHeightmap(spanWidth, true);
        ledgeHeightmaps.set(item.el, heights);
        return {
          ...item,
          heights,
        };
      });
      lastScanAt = performance.now();
      needsRescan = false;
    };

    scanLedges();

    const FLAKE_COUNT = 20;
    const flakes: SnowflakeParticle[] = Array.from({ length: FLAKE_COUNT }, (_, idx) => ({
      x: Math.random() * width,
      y: Math.random() * height,
      r: idx % 5 === 0 ? 1.8 + Math.random() * 0.7 : 1.0 + Math.random() * 1.4,
      speedY: 16 + Math.random() * 24,
      driftPhase: Math.random() * Math.PI * 2,
      driftSpeed: 0.7 + Math.random() * 0.9,
      driftAmp: 10 + Math.random() * 14,
      alpha: 0.4 + Math.random() * 0.45,
      isGoldSparkle: idx % 9 === 0,
      isStar: idx % 11 === 0,
    }));

    const interactAtPointer = (px: number, py: number, radiusPx: number, strength: number, burstCount: number) => {
      for (const ledge of activeLedges) {
        if (Math.abs(py - ledge.top) > 26) continue;
        const startX = ledge.left + ledge.inset;
        const endX = ledge.right - ledge.inset;
        if (px < startX - 20 || px > endX + 20) continue;
        const brushed = brushSnowAt(ledge.heights, px - startX, radiusPx, strength);
        if (brushed > 0.3) {
          relaxSnowHeights(ledge.heights);
          spawnBrushScatter(px, ledge.top, burstCount);
        }
      }
      if (!hasPlayerBarLedge && height - py < 28) {
        const brushedFloor = brushSnowAt(floorHeights, px, radiusPx, strength);
        if (brushedFloor > 0.3) {
          relaxSnowHeights(floorHeights);
          spawnBrushScatter(px, height - 2, burstCount);
        }
      }
    };

    const handlePointerMove = (e: PointerEvent) => {
      if (!snowMeltEnabled) return;
      interactAtPointer(e.clientX, e.clientY, 30, 2.1, 3);
    };

    const handlePointerDown = (e: PointerEvent) => {
      if (!snowMeltEnabled) return;
      interactAtPointer(e.clientX, e.clientY, 42, 4.2, 6);
    };

    let rafId = 0;
    let lastTime = performance.now();
    let frameFps = getPerformanceProfile().christmasFps;
    let frameInterval = frameFps > 0 ? 1000 / frameFps : Number.POSITIVE_INFINITY;
    let isWindowBlurred = typeof document !== 'undefined' ? !document.hasFocus() : false;
    const isPaused = () =>
      frameFps <= 0 ||
      document.hidden ||
      isWindowBlurred ||
      document.documentElement.classList.contains('app-minimized') ||
      document.documentElement.classList.contains('low-power-mode');

    const stopLoop = () => {
      if (rafId) {
        cancelAnimationFrame(rafId);
        rafId = 0;
      }
    };

    const tick = (now: number) => {
      if (isPaused()) {
        rafId = 0;
        return;
      }
      rafId = requestAnimationFrame(tick);
      if (now - lastTime < frameInterval) return;
      const dt = Math.min((now - lastTime) / 1000, 0.1);
      lastTime = now;

      if (needsRescan || now - lastScanAt > 4000) {
        scanLedges();
      }

      if (now < playerBarTrackUntil && observedPlayerBar && observedPlayerBar.isConnected) {
        const rect = observedPlayerBar.getBoundingClientRect();
        const footerLedge = findFooterLedge();
        if (footerLedge) {
          if (snowMeltEnabled && rect.top - footerLedge.top > 2 && now > playerBarMeltUntil - 500) {
            playerBarMeltUntil = now + 700;
            spawnMeltCascade(footerLedge, footerLedge.top, true);
          }
          footerLedge.left = Math.max(0, rect.left);
          footerLedge.right = Math.min(width, rect.right);
          footerLedge.top = rect.top;
          lastPlayerBarTop = rect.top;
        }
      }

      ctx.clearRect(0, 0, width, height);

      if (!hasPlayerBarLedge) {
        meltSnowHeights(floorHeights, dt, DEFAULT_MAX_FLOOR_SNOW_PX);
      }
      const isFooterMelting = snowMeltEnabled && now < playerBarMeltUntil;
      for (const ledge of activeLedges) {
        const isFooter = Boolean(ledge.el && ledge.el.tagName.toLowerCase() === 'footer');
        const meltRate = isFooter && isFooterMelting ? 26 : 1;
        meltSnowHeights(ledge.heights, dt, ledge.maxHeight, meltRate);
        if (meltRate > 1) {
          relaxSnowHeights(ledge.heights);
        }
      }

      const floorLedge: ActiveLedge | null = hasPlayerBarLedge
        ? null
        : {
            el: null,
            left: 0,
            right: width,
            top: height,
            inset: 0,
            maxHeight: DEFAULT_MAX_FLOOR_SNOW_PX,
            priority: 3,
            heights: floorHeights,
            landingChance: 0.9,
            isFloor: true,
          };
      const collisionLedges = floorLedge ? [...activeLedges, floorLedge] : activeLedges;

      for (const f of flakes) {
        const prevY = f.y;
        f.y += f.speedY * dt;
        f.driftPhase += f.driftSpeed * dt;
        const drawX = (f.x + Math.sin(f.driftPhase) * f.driftAmp + width) % width;

        let landed = false;
        for (const ledge of collisionLedges) {
          const startX = ledge.left + ledge.inset;
          const endX = ledge.right - ledge.inset;
          if (drawX < startX || drawX > endX) continue;

          const localX = drawX - startX;
          const bucketIdx = Math.max(
            0,
            Math.min(ledge.heights.length - 1, Math.floor(localX / SNOW_BUCKET_PX))
          );
          const surfaceY = ledge.top - ledge.heights[bucketIdx];
          if (prevY <= surfaceY + 4 && f.y >= surfaceY) {
            if (ledge.isFloor || Math.random() < ledge.landingChance) {
              depositSnow(ledge.heights, localX, 0.75 + f.r * 0.55, ledge.maxHeight);
              relaxSnowHeights(ledge.heights);
              landed = true;
              break;
            }
          }
        }

        if (landed || f.y - f.r > height) {
          f.y = -f.r - Math.random() * 24;
          f.x = Math.random() * width;
          continue;
        }

        if (f.isStar && !isLight) {
          drawFourPointStar(
            ctx,
            drawX,
            f.y,
            f.r * 1.45,
            `rgba(255, 255, 255, ${(f.alpha * 0.9).toFixed(3)})`
          );
          continue;
        }

        ctx.beginPath();
        ctx.arc(drawX, f.y, f.r, 0, Math.PI * 2);
        if (isLight) {
          ctx.fillStyle = `rgba(116, 158, 204, ${(f.alpha * 0.75).toFixed(3)})`;
          ctx.fill();
          ctx.beginPath();
          ctx.arc(drawX, f.y, Math.max(0.6, f.r * 0.55), 0, Math.PI * 2);
          ctx.fillStyle = `rgba(255, 255, 255, ${(f.alpha * 0.9).toFixed(3)})`;
          ctx.fill();
        } else {
          ctx.fillStyle = f.isGoldSparkle
            ? `rgba(253, 224, 71, ${(f.alpha * 0.55).toFixed(3)})`
            : `rgba(255, 255, 255, ${f.alpha.toFixed(3)})`;
          ctx.fill();
        }
      }

      // Draw accumulated snowdrifts ("vũng tuyết") on TrackTable toolbar / PlayerBar (or floor fallback)
      for (const ledge of activeLedges) {
        if (ledge.el && ledge.el.isConnected && ledge.top >= 46 && ledge.top <= height - 10) {
          renderSnowdrift(ctx, ledge, isLight);
        }
      }
      if (floorLedge) {
        renderSnowdrift(ctx, floorLedge, isLight);
      }

      // Update & draw gentle cursor-brushed scatter flakes
      for (let i = scatterFlakes.length - 1; i >= 0; i -= 1) {
        const sf = scatterFlakes[i];
        sf.life += dt;
        if (sf.life >= sf.maxLife) {
          scatterFlakes.splice(i, 1);
          continue;
        }
        sf.vy += 45 * dt;
        sf.x += sf.vx * dt;
        sf.y += sf.vy * dt;
        const opacity = Math.max(0, 1 - sf.life / sf.maxLife);
        ctx.beginPath();
        ctx.arc(sf.x, sf.y, sf.r, 0, Math.PI * 2);
        ctx.fillStyle = isLight
          ? `rgba(125, 175, 224, ${(opacity * 0.85).toFixed(3)})`
          : `rgba(255, 255, 255, ${(opacity * 0.9).toFixed(3)})`;
        ctx.fill();
      }
    };

    const startLoop = () => {
      if (rafId || isPaused()) return;
      lastTime = performance.now();
      rafId = requestAnimationFrame(tick);
    };

    const syncPauseState = () => {
      if (isPaused()) {
        stopLoop();
        if (document.documentElement.classList.contains('low-power-mode')) {
          ctx.clearRect(0, 0, width, height);
        }
      } else {
        lastTime = performance.now();
        startLoop();
      }
    };

    const handleBlur = () => {
      isWindowBlurred = true;
      syncPauseState();
    };

    const handleFocus = () => {
      isWindowBlurred = false;
      syncPauseState();
    };

    const handlePerformanceModeChange = () => {
      frameFps = getPerformanceProfile().christmasFps;
      frameInterval = frameFps > 0 ? 1000 / frameFps : Number.POSITIVE_INFINITY;
      syncPauseState();
    };

    let classObserver: MutationObserver | null = null;
    if (typeof MutationObserver !== 'undefined') {
      classObserver = new MutationObserver(syncPauseState);
      classObserver.observe(document.documentElement, {
        attributes: true,
        attributeFilter: ['class'],
      });
    }

    startLoop();
    document.addEventListener('visibilitychange', syncPauseState);
    window.addEventListener('blur', handleBlur);
    window.addEventListener('focus', handleFocus);
    window.addEventListener(PERFORMANCE_MODE_EVENT, handlePerformanceModeChange);
    window.addEventListener('resize', resize);
    window.addEventListener('pointermove', handlePointerMove, { passive: true });
    window.addEventListener('pointerdown', handlePointerDown, { passive: true });

    return () => {
      stopLoop();
      classObserver?.disconnect();
      document.removeEventListener('visibilitychange', syncPauseState);
      window.removeEventListener('blur', handleBlur);
      window.removeEventListener('focus', handleFocus);
      window.removeEventListener(PERFORMANCE_MODE_EVENT, handlePerformanceModeChange);
      playerBarObserver?.disconnect();
      window.removeEventListener('resize', resize);
      window.removeEventListener('pointermove', handlePointerMove);
      window.removeEventListener('pointerdown', handlePointerDown);
      canvas.width = 0;
      canvas.height = 0;
    };
  }, [showSnow, isLight, snowMeltEnabled]);

  return (
    <>
      {/* Delicate Top Edge Fairy Lights Garland */}
      <div
        aria-hidden="true"
        data-spytify-christmas-overlay="true"
        className={`fixed top-0 inset-x-0 z-[90] h-3 pointer-events-none select-none overflow-hidden transition-opacity ${
          isLight ? 'opacity-75' : 'opacity-85'
        }`}
      >
        <div
          className="w-full h-[1px]"
          style={{
            background: isLight
              ? 'linear-gradient(90deg, transparent, rgba(22, 101, 52, 0.3), rgba(220, 38, 38, 0.35), rgba(37, 99, 235, 0.3), transparent)'
              : 'linear-gradient(90deg, transparent, rgba(52, 211, 153, 0.35), rgba(248, 113, 113, 0.4), rgba(250, 204, 21, 0.35), transparent)',
          }}
        />
        <div className="w-full max-w-6xl mx-auto flex items-start justify-between px-8 sm:px-16">
          {Array.from({ length: 14 }, (_, idx) => {
            const color = FAIRY_BULB_COLORS[idx % FAIRY_BULB_COLORS.length];
            const delay = `${(idx * 0.28).toFixed(2)}s`;
            return (
              <span
                key={idx}
                className="spytify-fairy-bulb block w-1.5 h-1.5 rounded-full -mt-[1px]"
                style={{
                  backgroundColor: color,
                  boxShadow: isLight ? `0 0 6px ${color}99` : `0 0 8px ${color}`,
                  animationDelay: delay,
                }}
              />
            );
          })}
        </div>
      </div>

      {/* Gentle Snowfall & TrackTable Snowdrifts Canvas */}
      {showSnow && (
        <canvas
          ref={canvasRef}
          aria-hidden="true"
          data-spytify-christmas-overlay="true"
          className="fixed inset-0 w-full h-full z-[85] pointer-events-none"
        />
      )}
    </>
  );
});
