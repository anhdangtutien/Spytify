use crate::models::{Track, TrackSource};
use base64::engine::general_purpose::STANDARD as BASE64;
use base64::Engine;

pub const PLAYER_JS: &str = r##"
(function () {
  if (window.__spytifyPlayer) return;

  var mvVisible = false;
  var mvCorner = 'br';
  var mvTitle = 'YouTube MV';
  var mvArtist = '';
  var mvHeaderBuilt = false;

  function applyCornerClass(dock) {
    dock.classList.remove('mv-pos-tl', 'mv-pos-tr', 'mv-pos-bl', 'mv-pos-br');
    dock.classList.add('mv-pos-' + mvCorner);
    dock.style.left = '';
    dock.style.top = '';
    dock.style.right = '';
    dock.style.bottom = '';
    var sqs = dock.querySelectorAll('.mv-corner-sq');
    for (var i = 0; i < sqs.length; i++) {
      var c = sqs[i].getAttribute('data-corner');
      if (c === mvCorner) sqs[i].classList.add('active');
      else sqs[i].classList.remove('active');
    }
  }

  function refreshMvLabel() {
    var lbl = document.getElementById('spytify-mv-label');
    if (!lbl) return;
    lbl.textContent = mvArtist ? (mvTitle + ' • ' + mvArtist) : mvTitle;
  }

  function ensureDock() {
    var dock = document.getElementById('spytify-media-dock');
    if (!dock) {
      dock = document.createElement('div');
      dock.id = 'spytify-media-dock';
      (document.body || document.documentElement).appendChild(dock);
    }
    var stage = document.getElementById('spytify-yt-stage');
    if (!stage) {
      stage = document.createElement('div');
      stage.id = 'spytify-yt-stage';
      dock.appendChild(stage);
    }
    if (!mvHeaderBuilt) {
      mvHeaderBuilt = true;
      var header = document.createElement('div');
      header.id = 'spytify-mv-header';
      header.title = 'Kéo để di chuyển sang 4 góc màn hình';

      var left = document.createElement('div');
      left.className = 'mv-header-left';
      left.innerHTML = '<svg width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="#a1a1aa" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="9" r="1"/><circle cx="19" cy="9" r="1"/><circle cx="5" cy="9" r="1"/><circle cx="12" cy="15" r="1"/><circle cx="19" cy="15" r="1"/><circle cx="5" cy="15" r="1"/></svg><span class="mv-live-dot"></span>';

      var labelSpan = document.createElement('span');
      labelSpan.id = 'spytify-mv-label';
      labelSpan.className = 'mv-header-title';
      labelSpan.textContent = 'YouTube MV';
      left.appendChild(labelSpan);

      var right = document.createElement('div');
      right.className = 'mv-header-right';

      var grid = document.createElement('div');
      grid.className = 'mv-corner-grid';
      ['tl', 'tr', 'bl', 'br'].forEach(function (cid) {
        var b = document.createElement('button');
        b.type = 'button';
        b.className = 'mv-corner-sq' + (cid === mvCorner ? ' active' : '');
        b.setAttribute('data-corner', cid);
        b.title = cid.toUpperCase();
        b.onclick = function (ev) {
          ev.stopPropagation();
          mvCorner = cid;
          applyCornerClass(dock);
        };
        grid.appendChild(b);
      });

      var closeBtn = document.createElement('button');
      closeBtn.type = 'button';
      closeBtn.id = 'spytify-mv-close';
      closeBtn.title = 'Đóng Video MV';
      closeBtn.innerHTML = '<svg width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="M18 6 6 18"/><path d="m6 6 12 12"/></svg>';
      closeBtn.onclick = function (ev) {
        ev.stopPropagation();
        if (window.__spytifyPlayer) {
          window.__spytifyPlayer.setMvVisible(false);
        }
      };

      right.appendChild(grid);
      right.appendChild(closeBtn);
      header.appendChild(left);
      header.appendChild(right);
      dock.appendChild(header);

      header.addEventListener('pointerdown', function (e) {
        if (e.button !== 0) return;
        if (e.target && e.target.closest && e.target.closest('button')) return;
        e.preventDefault();
        var rect = dock.getBoundingClientRect();
        var startX = e.clientX;
        var startY = e.clientY;
        var startLeft = rect.left;
        var startTop = rect.top;
        var w = rect.width || 360;
        var h = rect.height || 202;
        var moved = false;

        function onMove(me) {
          var dx = me.clientX - startX;
          var dy = me.clientY - startY;
          if (!moved && Math.abs(dx) < 4 && Math.abs(dy) < 4) return;
          if (!moved) {
            moved = true;
            dock.classList.add('mv-dragging');
          }
          var nx = Math.max(8, Math.min((window.innerWidth || 1240) - w - 8, startLeft + dx));
          var ny = Math.max(48, Math.min((window.innerHeight || 780) - h - 76, startTop + dy));
          dock.style.left = nx + 'px';
          dock.style.top = ny + 'px';
          dock.style.right = 'auto';
          dock.style.bottom = 'auto';
        }

        function onUp() {
          window.removeEventListener('pointermove', onMove);
          window.removeEventListener('pointerup', onUp);
          dock.classList.remove('mv-dragging');
          if (moved) {
            var r = dock.getBoundingClientRect();
            var cx = r.left + r.width / 2;
            var cy = r.top + r.height / 2;
            var isRight = cx >= (window.innerWidth || 1240) / 2;
            var isBottom = cy >= (window.innerHeight || 780) / 2;
            mvCorner = (isBottom ? 'b' : 't') + (isRight ? 'r' : 'l');
          }
          applyCornerClass(dock);
        }

        window.addEventListener('pointermove', onMove);
        window.addEventListener('pointerup', onUp);
      });
    }
    return dock;
  }

  function ensureStage() {
    ensureDock();
    return document.getElementById('spytify-yt-stage') || ensureDock();
  }

  var state = {
    source: 'none',
    isPlaying: false,
    currentTime: 0,
    duration: 0,
    endedSeq: 0,
    error: ''
  };

  var volumePct = 80;
  var keyQueue = [];
  var pastedImages = [];
  var cropSources = [];

  function loadCropSourceFile(file, kind, targetId) {
    if (!file || typeof FileReader === 'undefined') return;
    var reader = new FileReader();
    reader.onload = function () {
      var rawUrl = String(reader.result || '');
      if (!rawUrl) return;
      var img = new Image();
      img.onload = function () {
        try {
          cropSources.push({
            kind: kind || 'avatar',
            targetId: targetId || '',
            dataUrl: rawUrl,
            naturalW: img.naturalWidth || img.width || 512,
            naturalH: img.naturalHeight || img.height || 512
          });
          if (cropSources.length > 2) cropSources.shift();
        } catch (_) {}
      };
      img.src = rawUrl;
    };
    try { reader.readAsDataURL(file); } catch (_) {}
  }

  function compressChatImageFile(file, target) {
    if (!file || typeof FileReader === 'undefined') return;
    var reader = new FileReader();
    reader.onload = function () {
      var rawUrl = String(reader.result || '');
      if (!rawUrl) return;
      var img = new Image();
      img.onload = function () {
        try {
          var maxDim = 960;
          var w = img.naturalWidth || img.width || 640;
          var h = img.naturalHeight || img.height || 480;
          if (w > maxDim || h > maxDim) {
            var scale = maxDim / Math.max(w, h);
            w = Math.max(1, Math.round(w * scale));
            h = Math.max(1, Math.round(h * scale));
          }
          var cvs = document.createElement('canvas');
          cvs.width = w;
          cvs.height = h;
          var ctx = cvs.getContext('2d');
          if (!ctx) return;
          ctx.drawImage(img, 0, 0, w, h);
          var outUrl = cvs.toDataURL('image/jpeg', 0.82);
          pastedImages.push({ target: target || 'server', dataUrl: outUrl });
          if (pastedImages.length > 4) pastedImages.shift();
        } catch (_) {}
      };
      img.src = rawUrl;
    };
    try { reader.readAsDataURL(file); } catch (_) {}
  }

  window.addEventListener('paste', function (e) {
    var active = document.activeElement;
    var target = active && active.getAttribute ? active.getAttribute('data-chat-paste') : null;
    if (!target) return;
    var cb = e.clipboardData;
    if (!cb || !cb.items) return;
    for (var i = 0; i < cb.items.length; i++) {
      var item = cb.items[i];
      if (item && item.type && item.type.indexOf('image/') === 0) {
        var file = item.getAsFile ? item.getAsFile() : null;
        if (file) {
          var txt = '';
          try { txt = cb.getData('text/plain') || ''; } catch (_) {}
          if (!txt.trim()) e.preventDefault();
          compressChatImageFile(file, target);
          return;
        }
      }
    }
  });
  var playbackRate = 1.0;
  var eqEnabled = true;
  var vocalCut = false;
  var eqGains = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0];
  var eqFreqs = [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000];
  var audioCtx = null;
  var eqSource = null;
  var eqFilters = [];
  var analyser = null;
  var freqBuf = null;
  var vizLocalTarget = new Array(24).fill(0);
  var vizDisplay = new Array(24).fill(0);
  var vizLocalPlaying = false;
  var vizSourceOverride = '';
  var vizRafStarted = false;
  var vizEnergy = 0.08;
  var vizBass = 0.05;
  var vizTreble = 0.05;
  var vizPhase = 0;
  var vizLastTime = (typeof performance !== 'undefined' && performance.now) ? performance.now() : Date.now();
  var snowConfig = { seasonal: false, enabled: false, melt: true, light: false };
  var snowCanvas = null;
  var snowGarlandEl = null;
  var snowFlakes = [];
  var snowScatter = [];
  var snowFloorHeights = null;
  var snowLedgeMap = typeof WeakMap !== 'undefined' ? new WeakMap() : null;
  var snowActiveLedges = [];
  var snowHasFooterLedge = false;
  var snowNeedsRescan = true;
  var snowLastScanAt = 0;
  var snowObservedFooter = null;
  var snowLastFooterTop = null;
  var snowFooterTrackUntil = 0;
  var snowFooterMeltUntil = 0;
  var snowFooterObserver = null;
  var snowListenersBound = false;
  var snowRafId = 0;
  var snowLastTick = 0;
  var SNOW_BUCKET_PX = 4;
  var MAX_LEDGE_SNOW = 10;
  var MAX_FLOOR_SNOW = 13;
  var EDGE_TAPER = [0.12, 0.45, 0.8];

  function taperSnowEdge(h) {
    var len = h.length;
    if (!len) return;
    var ec = Math.min(EDGE_TAPER.length, Math.floor(len / 2));
    for (var i = 0; i < ec; i++) {
      var cap = EDGE_TAPER[i];
      if (h[i] > 0) h[i] = Math.min(h[i], h[Math.min(len - 1, ec)] * cap + 0.65 * cap);
      var ri = len - 1 - i;
      if (h[ri] > 0) h[ri] = Math.min(h[ri], h[Math.max(0, len - 1 - ec)] * cap + 0.65 * cap);
    }
  }

  function createSnowHeightmap(widthPx, seedDusting) {
    var buckets = Math.max(4, Math.ceil(Math.max(SNOW_BUCKET_PX * 4, widthPx) / SNOW_BUCKET_PX));
    var h = new Float32Array(buckets);
    if (!seedDusting) return h;
    for (var i = 0; i < buckets; i++) {
      var norm = buckets > 1 ? i / (buckets - 1) : 0.5;
      var wave = 0.5 + 0.3 * Math.sin(norm * Math.PI * 5.2) + 0.2 * Math.cos(norm * Math.PI * 11.4);
      h[i] = Math.max(0.35, Math.min(1.6, 0.45 + wave * 0.95));
    }
    taperSnowEdge(h);
    return h;
  }

  function resampleSnowHeightmap(prev, newWidthPx) {
    var targetLen = Math.max(4, Math.ceil(Math.max(SNOW_BUCKET_PX * 4, newWidthPx) / SNOW_BUCKET_PX));
    if (!prev || !prev.length) return createSnowHeightmap(newWidthPx, true);
    if (prev.length === targetLen) return prev;
    var next = new Float32Array(targetLen);
    var srcLast = prev.length - 1;
    var dstLast = Math.max(1, targetLen - 1);
    for (var i = 0; i < targetLen; i++) {
      var pos = (i / dstLast) * srcLast;
      var lo = Math.floor(pos);
      var hi = Math.min(srcLast, lo + 1);
      var t = pos - lo;
      next[i] = prev[lo] * (1 - t) + prev[hi] * t;
    }
    taperSnowEdge(next);
    return next;
  }

  function depositSnow(h, localX, amount, maxH) {
    var len = h.length;
    if (!len || amount <= 0 || maxH <= 0) return;
    var center = Math.max(0, Math.min(len - 1, Math.floor(localX / SNOW_BUCKET_PX)));
    var kernel = [[0, 1], [-1, 0.65], [1, 0.65], [-2, 0.25], [2, 0.25]];
    for (var k = 0; k < kernel.length; k++) {
      var idx = center + kernel[k][0];
      if (idx < 0 || idx >= len) continue;
      h[idx] = Math.min(maxH, Math.max(0, h[idx] + amount * kernel[k][1]));
    }
    taperSnowEdge(h);
  }

  function relaxSnowHeights(h) {
    var len = h.length;
    var maxSlope = 1.35;
    if (len < 2) return;
    for (var i = 0; i < len - 1; i++) {
      var d = h[i] - h[i + 1];
      if (d > maxSlope) {
        var s = (d - maxSlope) * 0.45;
        h[i] -= s;
        h[i + 1] += s;
      }
    }
    for (var j = len - 1; j > 0; j--) {
      var d2 = h[j] - h[j - 1];
      if (d2 > maxSlope) {
        var s2 = (d2 - maxSlope) * 0.45;
        h[j] -= s2;
        h[j - 1] += s2;
      }
    }
    taperSnowEdge(h);
  }

  function meltSnowHeights(h, dtSec, maxH, rateMult) {
    if (dtSec <= 0 || rateMult <= 0) return;
    var nearCap = Math.max(0, maxH * 0.8);
    var scale = rateMult || 1;
    var fastMelt = 0.05 * scale * dtSec;
    var slowMelt = (scale > 1 ? 0.035 * scale : 0.015) * dtSec;
    for (var i = 0; i < h.length; i++) {
      var v = h[i];
      if (v <= 0) continue;
      h[i] = Math.max(0, v - (v >= nearCap ? fastMelt : slowMelt));
    }
  }

  function brushSnowAt(h, localX, radiusPx, strength) {
    var len = h.length;
    if (!len || radiusPx <= 0 || strength <= 0) return 0;
    var center = localX / SNOW_BUCKET_PX;
    var rb = Math.max(1, radiusPx / SNOW_BUCKET_PX);
    var st = Math.max(0, Math.floor(center - rb));
    var en = Math.min(len - 1, Math.ceil(center + rb));
    var total = 0;
    for (var i = st; i <= en; i++) {
      var dist = Math.abs(i - center);
      if (dist > rb) continue;
      var falloff = Math.max(0, 1 - dist / rb);
      var prev = h[i];
      if (prev <= 0) continue;
      var nxt = Math.max(0, prev - strength * falloff);
      total += prev - nxt;
      h[i] = nxt;
    }
    return total;
  }

  function spawnSnowScatter(x, y, count) {
    for (var i = 0; i < count; i++) {
      if (snowScatter.length >= 28) break;
      snowScatter.push({
        x: x + (Math.random() - 0.5) * 16,
        y: y - 1 - Math.random() * 4,
        vx: (Math.random() - 0.5) * 38,
        vy: -16 - Math.random() * 24,
        r: 0.9 + Math.random() * 1.1,
        life: 0,
        maxLife: 0.45 + Math.random() * 0.32
      });
    }
  }

  function spawnMeltCascade(ledge, originTop, downward) {
    if (!ledge || !ledge.heights) return;
    var sx = ledge.left + ledge.inset;
    var sw = ledge.right - ledge.inset - sx;
    var h = ledge.heights;
    if (sw <= 0 || !h.length) return;
    var active = [];
    for (var i = 0; i < h.length; i++) {
      if (h[i] > 0.6) active.push(i);
    }
    if (!active.length) return;
    var cnt = Math.min(16, active.length);
    var stride = active.length / cnt;
    var denom = Math.max(1, h.length - 1);
    for (var k = 0; k < cnt; k++) {
      if (snowScatter.length >= 28) break;
      var idx = active[Math.min(active.length - 1, Math.floor(k * stride))];
      var px = sx + (idx / denom) * sw;
      snowScatter.push({
        x: px + (Math.random() - 0.5) * 8,
        y: originTop - Math.min(4, h[idx] * 0.5),
        vx: (Math.random() - 0.5) * 26,
        vy: downward ? 8 + Math.random() * 20 : -14 - Math.random() * 20,
        r: 1.0 + Math.random() * 1.2,
        life: 0,
        maxLife: 0.5 + Math.random() * 0.35
      });
    }
  }

  function drawFourPointStar(ctx, cx, cy, outerR, fillStyle) {
    var innerR = outerR * 0.36;
    ctx.beginPath();
    for (var i = 0; i < 8; i++) {
      var angle = (i * Math.PI) / 4;
      var radius = i % 2 === 0 ? outerR : innerR;
      var px = cx + Math.cos(angle) * radius;
      var py = cy + Math.sin(angle) * radius;
      if (i === 0) ctx.moveTo(px, py);
      else ctx.lineTo(px, py);
    }
    ctx.closePath();
    ctx.fillStyle = fillStyle;
    ctx.fill();
  }

  function renderSnowdrift(ctx, ledge, isLight) {
    var sw = ledge.right - ledge.inset - (ledge.left + ledge.inset);
    var h = ledge.heights;
    if (sw <= 8 || !h || h.length < 2) return;
    var baseY = ledge.isFloor ? ledge.top : ledge.top + 0.75;
    var sx = ledge.left + ledge.inset;
    var len = h.length;
    var stepX = sw / Math.max(1, len - 1);
    var maxH = 0;
    for (var i = 0; i < len; i++) {
      if (h[i] > maxH) maxH = h[i];
    }
    if (maxH < 0.25) return;

    ctx.beginPath();
    ctx.moveTo(sx, baseY);
    ctx.lineTo(sx, baseY - h[0]);
    for (var j = 0; j < len - 1; j++) {
      var x1 = sx + j * stepX;
      var y1 = baseY - h[j];
      var x2 = sx + (j + 1) * stepX;
      var y2 = baseY - h[j + 1];
      ctx.quadraticCurveTo(x1, y1, (x1 + x2) * 0.5, (y1 + y2) * 0.5);
    }
    var ex = sx + sw;
    ctx.lineTo(ex, baseY - h[len - 1]);
    ctx.lineTo(ex, baseY);
    ctx.closePath();

    var grad = ctx.createLinearGradient(0, baseY - maxH - 1, 0, baseY + 1);
    if (isLight) {
      grad.addColorStop(0, 'rgba(255, 255, 255, 0.97)');
      grad.addColorStop(1, 'rgba(224, 242, 254, 0.85)');
    } else {
      grad.addColorStop(0, 'rgba(255, 255, 255, 0.95)');
      grad.addColorStop(1, 'rgba(219, 234, 254, 0.74)');
    }
    ctx.fillStyle = grad;
    ctx.fill();

    ctx.beginPath();
    ctx.moveTo(sx, baseY - h[0]);
    for (var k = 0; k < len - 1; k++) {
      var rx1 = sx + k * stepX;
      var ry1 = baseY - h[k];
      var rx2 = sx + (k + 1) * stepX;
      var ry2 = baseY - h[k + 1];
      ctx.quadraticCurveTo(rx1, ry1, (rx1 + rx2) * 0.5, (ry1 + ry2) * 0.5);
    }
    ctx.lineTo(ex, baseY - h[len - 1]);
    ctx.lineWidth = isLight ? 1.05 : 0.85;
    ctx.strokeStyle = isLight ? 'rgba(125, 175, 224, 0.52)' : 'rgba(255, 255, 255, 0.92)';
    ctx.stroke();
  }

  function findFooterLedge() {
    for (var i = 0; i < snowActiveLedges.length; i++) {
      var l = snowActiveLedges[i];
      if (l.el && l.el.tagName && l.el.tagName.toLowerCase() === 'footer') return l;
    }
    return null;
  }

  function handleFooterDelta(newTop) {
    var now = (typeof performance !== 'undefined' && performance.now) ? performance.now() : Date.now();
    snowFooterTrackUntil = now + 550;
    if (snowConfig.melt && snowLastFooterTop !== null) {
      var delta = newTop - snowLastFooterTop;
      var fl = findFooterLedge();
      if (delta > 2) {
        snowFooterMeltUntil = now + 700;
        if (fl) spawnMeltCascade(fl, snowLastFooterTop, true);
      } else if (delta < -2 && fl) {
        spawnMeltCascade(fl, snowLastFooterTop, false);
      }
    }
    snowLastFooterTop = newTop;
  }

  function scanSnowLedges() {
    var w = window.innerWidth || 1240;
    var h = window.innerHeight || 780;
    var footer = document.querySelector('footer[data-tour="playerbar"]');
    snowHasFooterLedge = false;
    var nextFooterEl = null;
    var nextLedges = [];
    if (footer) {
      var rect = footer.getBoundingClientRect();
      if (rect.width >= 120 && rect.height >= 20 && rect.top >= 46 && rect.top <= h - 10) {
        snowHasFooterLedge = true;
        nextFooterEl = footer;
        if (snowLastFooterTop === null) snowLastFooterTop = rect.top;
        var lft = Math.max(0, rect.left);
        var rgt = Math.min(w, rect.right);
        var span = rgt - lft;
        if (span > 40) {
          var existing = snowLedgeMap ? snowLedgeMap.get(footer) : null;
          var hm = existing ? resampleSnowHeightmap(existing, span) : createSnowHeightmap(span, true);
          if (snowLedgeMap) snowLedgeMap.set(footer, hm);
          nextLedges.push({
            el: footer,
            left: lft,
            right: rgt,
            top: rect.top,
            inset: 0,
            maxHeight: MAX_LEDGE_SNOW,
            heights: hm,
            landingChance: 0.9,
            isFloor: false
          });
        }
      }
    }
    if (nextFooterEl !== snowObservedFooter) {
      if (snowFooterObserver) snowFooterObserver.disconnect();
      snowObservedFooter = nextFooterEl;
      if (snowObservedFooter) {
        if (!snowFooterObserver && typeof ResizeObserver !== 'undefined') {
          snowFooterObserver = new ResizeObserver(function () {
            if (!snowObservedFooter || !snowObservedFooter.isConnected) return;
            handleFooterDelta(snowObservedFooter.getBoundingClientRect().top);
          });
        }
        if (snowFooterObserver) snowFooterObserver.observe(snowObservedFooter);
      }
    }
    snowActiveLedges = nextLedges;
    snowLastScanAt = (typeof performance !== 'undefined' && performance.now) ? performance.now() : Date.now();
    snowNeedsRescan = false;
  }

  function interactSnowAtPointer(px, py, radiusPx, strength, burstCount) {
    if (!snowConfig.melt || !snowConfig.enabled) return;
    var h = window.innerHeight || 780;
    for (var i = 0; i < snowActiveLedges.length; i++) {
      var ledge = snowActiveLedges[i];
      if (Math.abs(py - ledge.top) > 26) continue;
      var sx = ledge.left + ledge.inset;
      var ex = ledge.right - ledge.inset;
      if (px < sx - 20 || px > ex + 20) continue;
      var brushed = brushSnowAt(ledge.heights, px - sx, radiusPx, strength);
      if (brushed > 0.3) {
        relaxSnowHeights(ledge.heights);
        spawnSnowScatter(px, ledge.top, burstCount);
      }
    }
    if (!snowHasFooterLedge && snowFloorHeights && h - py < 28) {
      var bf = brushSnowAt(snowFloorHeights, px, radiusPx, strength);
      if (bf > 0.3) {
        relaxSnowHeights(snowFloorHeights);
        spawnSnowScatter(px, h - 2, burstCount);
      }
    }
  }

  function onSnowResize() { snowNeedsRescan = true; }
  function onSnowMove(e) { interactSnowAtPointer(e.clientX, e.clientY, 30, 2.1, 3); }
  function onSnowDown(e) { interactSnowAtPointer(e.clientX, e.clientY, 42, 4.2, 6); }

  function syncChristmasGarland() {
    if (!snowConfig.seasonal) {
      if (snowGarlandEl && snowGarlandEl.parentNode) {
        try { snowGarlandEl.parentNode.removeChild(snowGarlandEl); } catch (_) {}
      }
      snowGarlandEl = null;
      return;
    }
    if (!snowGarlandEl || !snowGarlandEl.isConnected) {
      var g = document.createElement('div');
      g.id = 'spytify-xmas-garland';
      g.style.cssText = 'position:fixed;top:0;left:0;right:0;height:12px;z-index:90;pointer-events:none;user-select:none;overflow:hidden;';
      var wire = document.createElement('div');
      wire.style.cssText = 'width:100%;height:1px;';
      var row = document.createElement('div');
      row.style.cssText = 'width:100%;max-width:1152px;margin:0 auto;display:flex;align-items:flex-start;justify-content:space-between;padding:0 48px;';
      var bulbs = ['#ef4444', '#facc15', '#34d399', '#60a5fa'];
      for (var i = 0; i < 14; i++) {
        var c = bulbs[i % bulbs.length];
        var b = document.createElement('span');
        b.className = 'spytify-fairy-bulb';
        b.style.cssText = 'display:block;width:6px;height:6px;border-radius:999px;margin-top:-1px;background:' + c + ';box-shadow:0 0 7px ' + c + ';animation-delay:' + (i * 0.28).toFixed(2) + 's;';
        row.appendChild(b);
      }
      g.appendChild(wire);
      g.appendChild(row);
      var host = document.body || document.documentElement;
      if (host) host.appendChild(g);
      snowGarlandEl = g;
    }
    var wireEl = snowGarlandEl.firstChild;
    if (wireEl) {
      wireEl.style.background = snowConfig.light
        ? 'linear-gradient(90deg, transparent, rgba(22,101,52,0.3), rgba(220,38,38,0.35), rgba(37,99,235,0.3), transparent)'
        : 'linear-gradient(90deg, transparent, rgba(52,211,153,0.35), rgba(248,113,113,0.4), rgba(250,204,21,0.35), transparent)';
    }
    snowGarlandEl.style.opacity = snowConfig.light ? '0.78' : '0.88';
  }

  function stopChristmasCanvas() {
    if (snowRafId) {
      cancelAnimationFrame(snowRafId);
      snowRafId = 0;
    }
    if (snowFooterObserver) {
      snowFooterObserver.disconnect();
      snowFooterObserver = null;
    }
    snowObservedFooter = null;
    snowLastFooterTop = null;
    if (snowListenersBound) {
      window.removeEventListener('resize', onSnowResize);
      window.removeEventListener('pointermove', onSnowMove);
      window.removeEventListener('pointerdown', onSnowDown);
      snowListenersBound = false;
    }
    if (snowCanvas && snowCanvas.parentNode) {
      try { snowCanvas.parentNode.removeChild(snowCanvas); } catch (_) {}
    }
    snowCanvas = null;
    snowFlakes = [];
    snowScatter = [];
    snowActiveLedges = [];
    snowFloorHeights = null;
  }

  function stepChristmasSnow(now) {
    if (!snowConfig.enabled || !snowCanvas) {
      snowRafId = 0;
      return;
    }
    snowRafId = requestAnimationFrame(stepChristmasSnow);
    if (document.hidden) return;
    if (snowLastTick && now - snowLastTick < 32) return;
    var dt = snowLastTick ? Math.min((now - snowLastTick) / 1000, 0.1) : 0.033;
    snowLastTick = now;

    var ctx = snowCanvas.getContext('2d');
    if (!ctx) return;

    var w = window.innerWidth || 1240;
    var h = window.innerHeight || 780;
    var dpr = Math.min(window.devicePixelRatio || 1, 2);
    var bw = Math.round(w * dpr);
    var bh = Math.round(h * dpr);
    if (snowCanvas.width !== bw || snowCanvas.height !== bh) {
      snowCanvas.width = bw;
      snowCanvas.height = bh;
      snowFloorHeights = resampleSnowHeightmap(snowFloorHeights, w);
      snowNeedsRescan = true;
    }
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);

    if (snowNeedsRescan || now - snowLastScanAt > 1200) {
      scanSnowLedges();
    }
    if (now < snowFooterTrackUntil && snowObservedFooter && snowObservedFooter.isConnected) {
      var rect = snowObservedFooter.getBoundingClientRect();
      var fl = findFooterLedge();
      if (fl) {
        if (snowConfig.melt && rect.top - fl.top > 2 && now > snowFooterMeltUntil - 500) {
          snowFooterMeltUntil = now + 700;
          spawnMeltCascade(fl, fl.top, true);
        }
        fl.left = Math.max(0, rect.left);
        fl.right = Math.min(w, rect.right);
        fl.top = rect.top;
        snowLastFooterTop = rect.top;
      }
    }

    if (!snowFloorHeights) {
      snowFloorHeights = createSnowHeightmap(w, true);
    }
    if (snowFlakes.length === 0) {
      for (var fi = 0; fi < 36; fi++) {
        snowFlakes.push({
          x: Math.random() * w,
          y: Math.random() * h,
          r: fi % 5 === 0 ? 1.8 + Math.random() * 0.7 : 1.0 + Math.random() * 1.4,
          speedY: 16 + Math.random() * 24,
          driftPhase: Math.random() * Math.PI * 2,
          driftSpeed: 0.7 + Math.random() * 0.9,
          driftAmp: 10 + Math.random() * 14,
          alpha: 0.4 + Math.random() * 0.45,
          isGoldSparkle: fi % 9 === 0,
          isStar: fi % 11 === 0
        });
      }
    }

    ctx.clearRect(0, 0, w, h);

    if (!snowHasFooterLedge) {
      meltSnowHeights(snowFloorHeights, dt, MAX_FLOOR_SNOW, 1);
    }
    var footerMelting = snowConfig.melt && now < snowFooterMeltUntil;
    for (var li = 0; li < snowActiveLedges.length; li++) {
      var al = snowActiveLedges[li];
      var meltRate = (al.el && al.el.tagName && al.el.tagName.toLowerCase() === 'footer' && footerMelting) ? 26 : 1;
      meltSnowHeights(al.heights, dt, al.maxHeight, meltRate);
      if (meltRate > 1) relaxSnowHeights(al.heights);
    }

    var floorLedge = snowHasFooterLedge ? null : {
      el: null,
      left: 0,
      right: w,
      top: h,
      inset: 0,
      maxHeight: MAX_FLOOR_SNOW,
      heights: snowFloorHeights,
      landingChance: 0.9,
      isFloor: true
    };
    var collisions = floorLedge ? snowActiveLedges.concat([floorLedge]) : snowActiveLedges;
    var isLight = snowConfig.light;

    for (var p = 0; p < snowFlakes.length; p++) {
      var f = snowFlakes[p];
      var prevY = f.y;
      f.y += f.speedY * dt;
      f.driftPhase += f.driftSpeed * dt;
      var drawX = (f.x + Math.sin(f.driftPhase) * f.driftAmp + w) % w;

      var landed = false;
      for (var c = 0; c < collisions.length; c++) {
        var col = collisions[c];
        var sx = col.left + col.inset;
        var ex = col.right - col.inset;
        if (drawX < sx || drawX > ex) continue;
        var lx = drawX - sx;
        var bi = Math.max(0, Math.min(col.heights.length - 1, Math.floor(lx / SNOW_BUCKET_PX)));
        var surfY = col.top - col.heights[bi];
        if (prevY <= surfY + 4 && f.y >= surfY) {
          if (col.isFloor || Math.random() < col.landingChance) {
            depositSnow(col.heights, lx, 0.75 + f.r * 0.55, col.maxHeight);
            relaxSnowHeights(col.heights);
            landed = true;
            break;
          }
        }
      }
      if (landed || f.y - f.r > h) {
        f.y = -f.r - Math.random() * 24;
        f.x = Math.random() * w;
        continue;
      }

      if (f.isStar && !isLight) {
        drawFourPointStar(ctx, drawX, f.y, f.r * 1.45, 'rgba(255,255,255,' + (f.alpha * 0.9).toFixed(3) + ')');
        continue;
      }
      ctx.beginPath();
      ctx.arc(drawX, f.y, f.r, 0, Math.PI * 2);
      if (isLight) {
        ctx.fillStyle = 'rgba(116, 158, 204, ' + (f.alpha * 0.75).toFixed(3) + ')';
        ctx.fill();
        ctx.beginPath();
        ctx.arc(drawX, f.y, Math.max(0.6, f.r * 0.55), 0, Math.PI * 2);
        ctx.fillStyle = 'rgba(255, 255, 255, ' + (f.alpha * 0.9).toFixed(3) + ')';
        ctx.fill();
      } else {
        ctx.fillStyle = f.isGoldSparkle
          ? 'rgba(253, 224, 71, ' + (f.alpha * 0.55).toFixed(3) + ')'
          : 'rgba(255, 255, 255, ' + f.alpha.toFixed(3) + ')';
        ctx.fill();
      }
    }

    // Draw accumulated snowdrifts ("vũng tuyết") on top edge of PlayerBar (or floor fallback)
    for (var s = 0; s < snowActiveLedges.length; s++) {
      var ld = snowActiveLedges[s];
      if (ld.el && ld.el.isConnected && ld.top >= 46 && ld.top <= h - 10) {
        renderSnowdrift(ctx, ld, isLight);
      }
    }
    if (floorLedge) {
      renderSnowdrift(ctx, floorLedge, isLight);
    }

    for (var si = snowScatter.length - 1; si >= 0; si--) {
      var sf = snowScatter[si];
      sf.life += dt;
      if (sf.life >= sf.maxLife) {
        snowScatter.splice(si, 1);
        continue;
      }
      sf.vy += 45 * dt;
      sf.x += sf.vx * dt;
      sf.y += sf.vy * dt;
      var op = Math.max(0, 1 - sf.life / sf.maxLife);
      ctx.beginPath();
      ctx.arc(sf.x, sf.y, sf.r, 0, Math.PI * 2);
      ctx.fillStyle = isLight
        ? 'rgba(125, 175, 224, ' + (op * 0.85).toFixed(3) + ')'
        : 'rgba(255, 255, 255, ' + (op * 0.9).toFixed(3) + ')';
      ctx.fill();
    }
  }

  function syncChristmasCanvas() {
    syncChristmasGarland();
    if (!snowConfig.enabled) {
      stopChristmasCanvas();
      return;
    }
    if (!snowCanvas || !snowCanvas.isConnected) {
      var c = document.createElement('canvas');
      c.id = 'spytify-xmas-snow';
      c.style.cssText = 'position:fixed;inset:0;width:100vw;height:100vh;pointer-events:none;z-index:85;';
      var host = document.body || document.documentElement;
      if (host) host.appendChild(c);
      snowCanvas = c;
      snowLastTick = 0;
      scanSnowLedges();
    }
    if (!snowListenersBound) {
      window.addEventListener('resize', onSnowResize);
      window.addEventListener('pointermove', onSnowMove, { passive: true });
      window.addEventListener('pointerdown', onSnowDown, { passive: true });
      snowListenersBound = true;
    }
    if (!snowRafId) {
      snowRafId = requestAnimationFrame(stepChristmasSnow);
    }
  }

  var ytPlayer = null;
  var ytReady = false;
  var pendingYt = null;
  var ytApiLoading = false;

  var scWidget = null;
  var scApiLoading = false;
  var pendingSc = null;

  var htmlAudio = null;

  function ensureEqGraph() {
    if (!htmlAudio) return;
    if (!eqSource) {
      try {
        var AC = window.AudioContext || window.webkitAudioContext;
        if (!AC) return;
        audioCtx = audioCtx || new AC();
        eqSource = audioCtx.createMediaElementSource(htmlAudio);
        eqFilters = eqFreqs.map(function (freq, idx) {
          var f = audioCtx.createBiquadFilter();
          f.type = 'peaking';
          f.frequency.value = freq;
          f.Q.value = 1.2;
          f.gain.value = eqEnabled ? (eqGains[idx] || 0) : 0;
          return f;
        });
        var prev = eqSource;
        eqFilters.forEach(function (f) {
          prev.connect(f);
          prev = f;
        });
        analyser = audioCtx.createAnalyser();
        analyser.fftSize = 256;
        analyser.smoothingTimeConstant = 0.78;
        freqBuf = new Uint8Array(analyser.frequencyBinCount);
        prev.connect(analyser);
        analyser.connect(audioCtx.destination);
      } catch (_) {
        eqSource = null;
        eqFilters = [];
        analyser = null;
        freqBuf = null;
      }
    }
    if (audioCtx && audioCtx.state === 'suspended') {
      try { audioCtx.resume(); } catch (_) {}
    }
    eqFilters.forEach(function (f, idx) {
      try {
        var g = eqEnabled ? (eqGains[idx] || 0) : 0;
        if (vocalCut && idx >= 4 && idx <= 6) {
          g = Math.max(-15, Math.min(15, g - 14));
        }
        f.gain.value = g;
      } catch (_) {}
    });
  }

  function ensureHtmlAudio() {
    if (htmlAudio) return htmlAudio;
    htmlAudio = document.createElement('audio');
    htmlAudio.id = 'spytify-html-audio';
    htmlAudio.crossOrigin = 'anonymous';
    htmlAudio.preload = 'auto';
    htmlAudio.volume = volumePct / 100;
    htmlAudio.playbackRate = playbackRate;
    htmlAudio.addEventListener('playing', function () {
      if (state.source === 'audius') {
        state.isPlaying = true;
        state.error = '';
      }
    });
    htmlAudio.addEventListener('pause', function () {
      if (state.source === 'audius' && !htmlAudio.ended) {
        state.isPlaying = false;
      }
    });
    htmlAudio.addEventListener('ended', function () {
      if (state.source === 'audius') {
        state.isPlaying = false;
        state.endedSeq += 1;
      }
    });
    htmlAudio.addEventListener('error', function () {
      if (state.source === 'audius') {
        state.isPlaying = false;
        state.error = 'Không tải được luồng Audius';
      }
    });
    ensureDock().appendChild(htmlAudio);
    return htmlAudio;
  }

  function loadYtApi() {
    if (ytReady || ytApiLoading) return;
    ytApiLoading = true;
    var prev = window.onYouTubeIframeAPIReady;
    window.onYouTubeIframeAPIReady = function () {
      if (typeof prev === 'function') prev();
      var stage = ensureStage();
      var host = document.getElementById('spytify-yt-host');
      if (!host) {
        host = document.createElement('div');
        host.id = 'spytify-yt-host';
        stage.appendChild(host);
      }
      ytPlayer = new window.YT.Player('spytify-yt-host', {
        height: '202',
        width: '360',
        playerVars: {
          autoplay: 1,
          controls: 1,
          modestbranding: 1,
          rel: 0,
          playsinline: 1,
          origin: window.location.origin
        },
        events: {
          onReady: function () {
            ytReady = true;
            try { ytPlayer.setVolume(volumePct); } catch (_) {}
            try { ytPlayer.setPlaybackRate(playbackRate); } catch (_) {}
            if (pendingYt) {
              var id = pendingYt;
              pendingYt = null;
              try {
                ytPlayer.loadVideoById(id);
                ytPlayer.playVideo();
                try { ytPlayer.setPlaybackRate(playbackRate); } catch (_) {}
                state.isPlaying = true;
              } catch (e) {
                state.error = String(e);
              }
            }
          },
          onStateChange: function (ev) {
            if (state.source !== 'youtube') return;
            if (ev.data === 1) {
              state.isPlaying = true;
              state.error = '';
            } else if (ev.data === 2) {
              state.isPlaying = false;
            } else if (ev.data === 0) {
              state.isPlaying = false;
              state.endedSeq += 1;
            }
          },
          onError: function (ev) {
            if (state.source !== 'youtube') return;
            state.isPlaying = false;
            state.error = 'YouTube error code ' + ev.data;
          }
        }
      });
    };
    var tag = document.createElement('script');
    tag.src = 'https://www.youtube.com/iframe_api';
    document.head.appendChild(tag);
  }

  function loadScApi(cb) {
    if (window.SC && window.SC.Widget) {
      cb();
      return;
    }
    pendingSc = cb;
    if (scApiLoading) return;
    scApiLoading = true;
    var tag = document.createElement('script');
    tag.src = 'https://w.soundcloud.com/player/api.js';
    tag.onload = function () {
      if (pendingSc) {
        var fn = pendingSc;
        pendingSc = null;
        fn();
      }
    };
    document.head.appendChild(tag);
  }

  function stopOthers(exceptSource) {
    if (exceptSource !== 'audius' && htmlAudio) {
      try { htmlAudio.pause(); } catch (_) {}
    }
    if (exceptSource !== 'youtube' && ytPlayer && ytReady) {
      try { ytPlayer.pauseVideo(); } catch (_) {}
    }
    if (exceptSource !== 'soundcloud' && scWidget) {
      try { scWidget.pause(); } catch (_) {}
    }
  }

  window.__spytifyPlayer = {
    play: function (source, urlOrId, vol01) {
      volumePct = Math.max(0, Math.min(100, Math.round((vol01 || 0.8) * 100)));
      state.source = source;
      state.currentTime = 0;
      state.duration = 0;
      state.error = '';
      stopOthers(source);

      if (source === 'audius') {
        var url = urlOrId;
        if (url && !/^https?:\/\//i.test(url)) {
          url = 'https://api.audius.co/v1/tracks/' + encodeURIComponent(url) + '/stream?app_name=Spytify';
        }
        var a = ensureHtmlAudio();
        a.volume = volumePct / 100;
        a.playbackRate = playbackRate;
        ensureEqGraph();
        a.src = url;
        a.play().then(function () {
          state.isPlaying = true;
        }).catch(function (err) {
          state.isPlaying = false;
          state.error = String(err || 'Audio playback blocked');
        });
      } else if (source === 'youtube') {
        var vid = String(urlOrId || '').replace(/^yt_/, '').trim();
        if (vid.indexOf('v=') >= 0) {
          vid = vid.split('v=')[1].split('&')[0];
        }
        if (ytPlayer && ytReady) {
          try {
            ytPlayer.setVolume(volumePct);
            ytPlayer.loadVideoById(vid);
            ytPlayer.playVideo();
            try { ytPlayer.setPlaybackRate(playbackRate); } catch (_) {}
            state.isPlaying = true;
          } catch (e) {
            state.error = String(e);
          }
        } else {
          pendingYt = vid;
          loadYtApi();
        }
      } else if (source === 'soundcloud') {
        var dock = ensureDock();
        var iframe = document.getElementById('spytify-sc-iframe');
        if (!iframe) {
          iframe = document.createElement('iframe');
          iframe.id = 'spytify-sc-iframe';
          iframe.allow = 'autoplay';
          dock.appendChild(iframe);
        }
        var widgetSrc = 'https://w.soundcloud.com/player/?url=' + encodeURIComponent(urlOrId) + '&auto_play=true&visual=false';
        iframe.src = widgetSrc;
        loadScApi(function () {
          scWidget = window.SC.Widget(iframe);
          scWidget.bind(window.SC.Widget.Events.READY, function () {
            scWidget.setVolume(volumePct);
            scWidget.play();
            scWidget.getDuration(function (d) {
              state.duration = (d || 0) / 1000;
            });
          });
          scWidget.bind(window.SC.Widget.Events.PLAY, function () {
            if (state.source === 'soundcloud') state.isPlaying = true;
          });
          scWidget.bind(window.SC.Widget.Events.PAUSE, function () {
            if (state.source === 'soundcloud') state.isPlaying = false;
          });
          scWidget.bind(window.SC.Widget.Events.FINISH, function () {
            if (state.source === 'soundcloud') {
              state.isPlaying = false;
              state.endedSeq += 1;
            }
          });
          scWidget.bind(window.SC.Widget.Events.PLAY_PROGRESS, function (p) {
            if (state.source === 'soundcloud' && p) {
              state.currentTime = (p.currentPosition || 0) / 1000;
            }
          });
        });
      }
    },

    pause: function () {
      state.isPlaying = false;
      if (state.source === 'audius' && htmlAudio) htmlAudio.pause();
      if (state.source === 'youtube' && ytPlayer && ytReady) { try { ytPlayer.pauseVideo(); } catch (_) {} }
      if (state.source === 'soundcloud' && scWidget) { try { scWidget.pause(); } catch (_) {} }
    },

    resume: function () {
      state.isPlaying = true;
      if (state.source === 'audius' && htmlAudio) htmlAudio.play().catch(function () {});
      if (state.source === 'youtube' && ytPlayer && ytReady) { try { ytPlayer.playVideo(); } catch (_) {} }
      if (state.source === 'soundcloud' && scWidget) { try { scWidget.play(); } catch (_) {} }
    },

    stop: function () {
      state.source = 'none';
      state.isPlaying = false;
      state.currentTime = 0;
      state.duration = 0;
      stopOthers('none');
    },

    setVizPlayback: function (playing, source) {
      vizSourceOverride = String(source || '');
      vizLocalPlaying = !!playing;
      if (!vizLocalPlaying && vizSourceOverride === 'local') {
        vizLocalTarget.fill(0);
      }
      startVizLoop();
    },

    pushLocalSpectrum: function (arr) {
      if (!Array.isArray(arr) || arr.length < 24) return;
      for (var i = 0; i < 24; i++) {
        var v = Number(arr[i]);
        vizLocalTarget[i] = isFinite(v) ? Math.max(0, Math.min(1, v)) : 0;
      }
      startVizLoop();
    },

    setChristmasOverlay: function (seasonalOn, showSnow, meltEnabled, isLight) {
      snowConfig.seasonal = !!seasonalOn;
      snowConfig.enabled = !!seasonalOn && !!showSnow;
      snowConfig.melt = !!meltEnabled;
      snowConfig.light = !!isLight;
      syncChristmasCanvas();
    },

    setChristmasSnow: function (enabled, meltEnabled, isLight) {
      snowConfig.seasonal = !!enabled;
      snowConfig.enabled = !!enabled;
      snowConfig.melt = !!meltEnabled;
      snowConfig.light = !!isLight;
      syncChristmasCanvas();
    },

    seek: function (secs) {
      var s = Math.max(0, Number(secs) || 0);
      state.currentTime = s;
      if (state.source === 'audius' && htmlAudio) htmlAudio.currentTime = s;
      if (state.source === 'youtube' && ytPlayer && ytReady) { try { ytPlayer.seekTo(s, true); } catch (_) {} }
      if (state.source === 'soundcloud' && scWidget) { try { scWidget.seekTo(s * 1000); } catch (_) {} }
    },

    setVolume: function (vol01) {
      volumePct = Math.max(0, Math.min(100, Math.round((Number(vol01) || 0) * 100)));
      if (htmlAudio) htmlAudio.volume = volumePct / 100;
      if (ytPlayer && ytReady) { try { ytPlayer.setVolume(volumePct); } catch (_) {} }
      if (scWidget) { try { scWidget.setVolume(volumePct); } catch (_) {} }
    },

    setPlaybackRate: function (rate) {
      var r = Math.max(0.5, Math.min(2.0, Number(rate) || 1.0));
      playbackRate = r;
      if (htmlAudio) {
        try { htmlAudio.playbackRate = r; } catch (_) {}
      }
      if (ytPlayer && ytReady) {
        try { ytPlayer.setPlaybackRate(r); } catch (_) {}
      }
    },

    setEqEnabled: function (enabled) {
      eqEnabled = !!enabled;
      if (eqSource || eqEnabled) {
        ensureEqGraph();
      }
    },

    setEqGains: function (gains) {
      if (Array.isArray(gains) && gains.length === 10) {
        eqGains = gains.map(function (g) {
          return Math.max(-15, Math.min(15, Number(g) || 0));
        });
      } else if (Array.isArray(gains) && gains.length === 5) {
        eqGains = [gains[0], gains[0], gains[1], gains[1], gains[2], gains[2], gains[3], gains[3], gains[4], gains[4]].map(function (g) {
          return Math.max(-15, Math.min(15, Number(g) || 0));
        });
      }
      if (eqGains.some(function (g) { return Math.abs(g) > 0.05; }) || eqSource) {
        ensureEqGraph();
      }
    },

    setVocalCut: function (enabled) {
      vocalCut = !!enabled;
      if (eqSource || vocalCut) {
        ensureEqGraph();
      }
    },

    scrollActiveKaraokeLine: function () {
      try {
        var el = document.querySelector('.karaoke-line.active');
        if (el && el.scrollIntoView) {
          el.scrollIntoView({ behavior: 'smooth', block: 'center' });
        }
      } catch (_) {}
    },

    setMvMeta: function (title, artist) {
      mvTitle = String(title || 'YouTube MV');
      mvArtist = String(artist || '');
      ensureDock();
      refreshMvLabel();
    },

    setMvVisible: function (visible) {
      var dock = ensureDock();
      mvVisible = !!visible;
      if (mvVisible) {
        dock.classList.add('mv-visible');
        applyCornerClass(dock);
        refreshMvLabel();
        if (ytPlayer && ytReady) {
          try { ytPlayer.setSize(360, 202); } catch (_) {}
        }
      } else {
        dock.classList.remove('mv-visible', 'mv-dragging');
        if (ytPlayer && ytReady) {
          try { ytPlayer.setSize(320, 180); } catch (_) {}
        }
      }
    },

    setMvCorner: function (corner) {
      var allowed = ['tl', 'tr', 'bl', 'br'];
      mvCorner = allowed.indexOf(corner) >= 0 ? corner : 'br';
      var dock = ensureDock();
      applyCornerClass(dock);
    },

    popKeys: function () {
      var out = keyQueue.slice();
      keyQueue.length = 0;
      return out;
    },

    pickChatImage: function (target) {
      var inp = document.createElement('input');
      inp.type = 'file';
      inp.accept = 'image/*';
      inp.onchange = function () {
        var file = inp.files && inp.files[0];
        if (file) compressChatImageFile(file, target || 'server');
      };
      inp.click();
    },

    popPastedImages: function () {
      var out = pastedImages.slice();
      pastedImages.length = 0;
      return out;
    },

    pickCropImage: function (kind, targetId) {
      var inp = document.createElement('input');
      inp.type = 'file';
      inp.accept = 'image/*';
      inp.onchange = function () {
        var file = inp.files && inp.files[0];
        if (file) loadCropSourceFile(file, kind || 'avatar', targetId || '');
      };
      inp.click();
    },

    popCropSources: function () {
      var out = cropSources.slice();
      cropSources.length = 0;
      return out;
    },

    exportCroppedImgEl: function (elId, sx, sy, sw, sh, outW, outH) {
      var img = document.getElementById(elId);
      if (!img) return '';
      try {
        var cvs = document.createElement('canvas');
        cvs.width = Math.max(1, outW || 256);
        cvs.height = Math.max(1, outH || 256);
        var ctx = cvs.getContext('2d');
        if (!ctx) return '';
        ctx.imageSmoothingEnabled = true;
        ctx.imageSmoothingQuality = 'high';
        ctx.fillStyle = '#09090b';
        ctx.fillRect(0, 0, cvs.width, cvs.height);
        ctx.drawImage(img, sx, sy, sw, sh, 0, 0, cvs.width, cvs.height);
        return cvs.toDataURL('image/jpeg', 0.88);
      } catch (_) {
        return '';
      }
    },

    measureTourTarget: function (sel, fallbackSel, maxH) {
      var el = sel ? document.querySelector(sel) : null;
      if (!el && fallbackSel) {
        el = document.querySelector(fallbackSel);
      }
      if (!el) return null;
      try {
        el.scrollIntoView({ behavior: 'smooth', block: 'nearest' });
      } catch (_) {}
      var r = el.getBoundingClientRect();
      if (!r || r.width <= 2 || r.height <= 2) return null;
      var h = r.height;
      if (maxH && maxH > 0 && h > maxH) {
        h = maxH;
      }
      return {
        top: r.top,
        left: r.left,
        width: r.width,
        height: h,
        vw: window.innerWidth || 1240,
        vh: window.innerHeight || 780
      };
    },

    getState: function () {
      if (state.source === 'audius' && htmlAudio) {
        state.currentTime = Number(htmlAudio.currentTime || 0);
        if (isFinite(htmlAudio.duration) && htmlAudio.duration > 0) {
          state.duration = Number(htmlAudio.duration);
        }
      } else if (state.source === 'youtube' && ytPlayer && ytReady) {
        try {
          state.currentTime = Number(ytPlayer.getCurrentTime() || 0);
          var yd = Number(ytPlayer.getDuration() || 0);
          if (yd > 0) state.duration = yd;
        } catch (_) {}
      }
      return {
        source: state.source,
        isPlaying: state.isPlaying,
        currentTime: state.currentTime,
        duration: state.duration,
        endedSeq: state.endedSeq,
        mvVisible: mvVisible,
        mvCorner: mvCorner,
        error: state.error
      };
    }
  };

  function parseColorRgba(col, alpha) {
    var s = String(col || '').trim();
    if (s.charAt(0) === '#') {
      var hex = s.slice(1);
      if (hex.length === 3) {
        hex = hex[0] + hex[0] + hex[1] + hex[1] + hex[2] + hex[2];
      }
      if (hex.length >= 6) {
        var r = parseInt(hex.slice(0, 2), 16) || 0;
        var g = parseInt(hex.slice(2, 4), 16) || 0;
        var b = parseInt(hex.slice(4, 6), 16) || 0;
        return 'rgba(' + r + ',' + g + ',' + b + ',' + alpha + ')';
      }
    }
    var m = s.match(/rgba?\((\d+)[,\s]+(\d+)[,\s]+(\d+)/i);
    if (m) {
      return 'rgba(' + m[1] + ',' + m[2] + ',' + m[3] + ',' + alpha + ')';
    }
    return 'rgba(255,42,85,' + alpha + ')';
  }

  function tickViz(now) {
    requestAnimationFrame(tickViz);
    var canvas = document.getElementById('spytify-viz-canvas');
    if (!canvas || document.hidden) return;
    if (now - vizLastTime < 16) return;
    var dt = Math.min((now - vizLastTime) / 1000, 0.1);
    vizLastTime = now;

    var ctx = canvas.getContext('2d');
    if (!ctx) return;

    var CSS_WIDTH = 224;
    var CSS_HEIGHT = 24;
    var dpr = Math.min(Math.max(window.devicePixelRatio || 1, 2), 3);
    var tw = Math.round(CSS_WIDTH * dpr);
    var th = Math.round(CSS_HEIGHT * dpr);
    if (canvas.width !== tw || canvas.height !== th) {
      canvas.width = tw;
      canvas.height = th;
    }
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);

    var w = CSS_WIDTH;
    var h = CSS_HEIGHT;
    var midY = h / 2;
    ctx.clearRect(0, 0, w, h);

    var shell = document.querySelector('.app-shell');
    var isLight = !!(shell && shell.classList.contains('light-mode'));
    var cs = getComputedStyle(shell || canvas);
    var effAccent = (cs.getPropertyValue('--accent-ink') || cs.getPropertyValue('--accent') || '#ff2a55').trim() || '#ff2a55';

    // Subtle studio oscilloscope horizon line
    ctx.save();
    ctx.strokeStyle = isLight ? 'rgba(31, 36, 45, 0.10)' : 'rgba(255, 255, 255, 0.08)';
    ctx.lineWidth = 1;
    ctx.beginPath();
    ctx.moveTo(0, midY);
    ctx.lineTo(w, midY);
    ctx.stroke();
    ctx.restore();

    var effSource = vizSourceOverride === 'local' ? 'local' : state.source;
    var activePlay = effSource === 'local' ? vizLocalPlaying : state.isPlaying;

    var targetEnergy = 0.08;
    var targetBass = 0.05;
    var targetTreble = 0.05;

    if (activePlay) {
      if (effSource === 'local') {
        var bSum = 0, tSum = 0, allSum = 0;
        for (var bi = 0; bi < 24; bi++) {
          var bv = vizLocalTarget[bi] || 0;
          allSum += bv;
          if (bi < 6) bSum += bv;
          if (bi >= 12) tSum += bv;
        }
        if (allSum > 0.02) {
          targetEnergy = Math.min(1.0, (allSum / 24) * 1.45);
          targetBass = Math.min(1.0, (bSum / 6) * 1.55);
          targetTreble = Math.min(1.0, (tSum / 12) * 1.45);
        }
      } else if (effSource === 'audius' && analyser && freqBuf) {
        try {
          analyser.getByteFrequencyData(freqBuf);
          var sumA = 0, bA = 0, tA = 0;
          var lenA = Math.min(64, freqBuf.length);
          for (var ai = 0; ai < lenA; ai++) {
            var valA = freqBuf[ai];
            sumA += valA;
            if (ai < 8) bA += valA;
            if (ai > 24) tA += valA;
          }
          if (sumA > 20) {
            targetEnergy = Math.min(1.0, (sumA / lenA) / 180);
            targetBass = Math.min(1.0, (bA / 8) / 190);
            targetTreble = Math.min(1.0, (tA / Math.max(1, lenA - 24)) / 160);
          }
        } catch (_) {}
      }

      if (targetEnergy <= 0.09) {
        var tSec = state.currentTime > 0 ? state.currentTime : now / 1000;
        var beatPhase = (tSec * 2.06) % 1.0;
        var kick = Math.pow(Math.max(0, 1 - beatPhase * 3.5), 2.2);
        var snarePhase = (tSec * 2.06 + 0.5) % 1.0;
        var snare = Math.pow(Math.max(0, 1 - snarePhase * 4.0), 2.0);
        var flutter = Math.sin(tSec * 14) * 0.2 + 0.2;
        targetBass = 0.25 + kick * 0.65;
        targetTreble = 0.2 + snare * 0.5 + flutter * 0.3;
        targetEnergy = Math.min(1.0, targetBass * 0.6 + targetTreble * 0.4);
      }
    }

    var atk = 0.35;
    var dec = activePlay ? 0.08 : 0.035;
    vizEnergy += (targetEnergy - vizEnergy) * (targetEnergy > vizEnergy ? atk : dec);
    vizBass += (targetBass - vizBass) * (targetBass > vizBass ? atk : dec);
    vizTreble += (targetTreble - vizTreble) * (targetTreble > vizTreble ? atk : dec);

    var speedMult = activePlay ? (1.8 + vizEnergy * 2.5) : 0.85;
    vizPhase += dt * speedMult;
    var phase = vizPhase;
    var amp = vizEnergy * (h * 0.42);
    var points = 120;
    var step = w / (points - 1);

    // Layer 1: Ambient Under-Glow Fill
    var bgGrad = ctx.createLinearGradient(0, isLight ? midY - h * 0.4 : 0, 0, h);
    bgGrad.addColorStop(0, parseColorRgba(effAccent, isLight ? 0.09 : 0.19));
    bgGrad.addColorStop(0.5, parseColorRgba(effAccent, isLight ? 0.02 : 0.07));
    bgGrad.addColorStop(1, parseColorRgba(effAccent, 0));

    ctx.beginPath();
    ctx.moveTo(0, h);
    for (var i = 0; i < points; i++) {
      var x = i * step;
      var normX = i / (points - 1);
      var ew = Math.sin(normX * Math.PI);
      var w1 = Math.sin(normX * 9.0 - phase * 3.2);
      var w2 = Math.cos(normX * 17.0 + phase * 2.1) * (0.35 + vizTreble * 0.45);
      var w3 = Math.sin(normX * 4.0 - phase * 1.5) * (0.5 + vizBass * 0.6);
      ctx.lineTo(x, midY + (w1 * 0.5 + w2 * 0.3 + w3 * 0.4) * amp * ew);
    }
    ctx.lineTo(w, h);
    ctx.closePath();
    ctx.fillStyle = bgGrad;
    ctx.fill();

    // Layer 2: Secondary Harmonic Ghost Wave
    ctx.save();
    ctx.strokeStyle = parseColorRgba(effAccent, isLight ? 0.27 : 0.33);
    ctx.lineWidth = isLight ? 1.0 : 1.2;
    ctx.beginPath();
    for (var gi = 0; gi < points; gi++) {
      var gx = gi * step;
      var gNorm = gi / (points - 1);
      var gEw = Math.sin(gNorm * Math.PI);
      var wg = Math.sin(gNorm * 13.0 + phase * 2.6) * Math.cos(gNorm * 5.0 - phase);
      var gy = midY + wg * (amp * 0.7) * gEw;
      if (gi === 0) ctx.moveTo(gx, gy);
      else ctx.lineTo(gx, gy);
    }
    ctx.stroke();
    ctx.restore();

    // Layer 3: Primary Crest Wave
    ctx.save();
    ctx.shadowColor = isLight ? 'transparent' : effAccent;
    ctx.shadowBlur = isLight ? 0 : (activePlay ? 9 : 4);
    ctx.strokeStyle = effAccent;
    ctx.lineWidth = isLight ? 1.85 : 2.0;
    ctx.lineCap = 'round';
    ctx.lineJoin = 'round';
    ctx.beginPath();
    for (var ci = 0; ci < points; ci++) {
      var cxp = ci * step;
      var cNorm = ci / (points - 1);
      var cEw = Math.sin(cNorm * Math.PI);
      var cw1 = Math.sin(cNorm * 9.0 - phase * 3.2);
      var cw2 = Math.cos(cNorm * 17.0 + phase * 2.1) * (0.35 + vizTreble * 0.45);
      var cw3 = Math.sin(cNorm * 4.0 - phase * 1.5) * (0.5 + vizBass * 0.6);
      var cyp = midY + (cw1 * 0.5 + cw2 * 0.3 + cw3 * 0.4) * amp * cEw;
      if (ci === 0) ctx.moveTo(cxp, cyp);
      else ctx.lineTo(cxp, cyp);
    }
    ctx.stroke();
    ctx.restore();

    // Layer 4: Bright Peak Center Highlight
    if (activePlay && vizEnergy > 0.4) {
      ctx.save();
      ctx.strokeStyle = isLight ? effAccent : '#ffffff';
      ctx.lineWidth = isLight ? 1.1 : 1.0;
      ctx.beginPath();
      var pStart = Math.floor(points * 0.3);
      var pEnd = Math.floor(points * 0.7);
      for (var pi = pStart; pi <= pEnd; pi++) {
        var pxp = pi * step;
        var pNorm = pi / (points - 1);
        var pEw = Math.sin(pNorm * Math.PI);
        var pw1 = Math.sin(pNorm * 9.0 - phase * 3.2);
        var pw2 = Math.cos(pNorm * 17.0 + phase * 2.1) * (0.35 + vizTreble * 0.45);
        var pyp = midY + (pw1 * 0.5 + pw2 * 0.3) * amp * pEw;
        if (pi === pStart) ctx.moveTo(pxp, pyp);
        else ctx.lineTo(pxp, pyp);
      }
      ctx.stroke();
      ctx.restore();
    }
  }

  function startVizLoop() {
    if (vizRafStarted) return;
    vizRafStarted = true;
    requestAnimationFrame(tickViz);
  }
  startVizLoop();

  window.addEventListener('keydown', function (e) {
    if (!e || e.isComposing) return;
    var el = document.activeElement;
    var tag = el && el.tagName ? el.tagName.toUpperCase() : '';
    var isEditable = tag === 'INPUT' || tag === 'TEXTAREA' || tag === 'SELECT' || (el && el.isContentEditable);
    var k = String(e.key || '');
    var kl = k.toLowerCase();

    if ((e.ctrlKey || e.metaKey) && (k === '-' || k === '_' || k === '+' || k === '=' || k === '0')) {
      e.preventDefault();
      return;
    }
    if ((e.ctrlKey || e.metaKey) && kl === 'k') {
      e.preventDefault();
      keyQueue.push('search');
      return;
    }
    if (k === 'Escape') {
      keyQueue.push('escape');
      return;
    }
    if (isEditable) return;

    if (window.__spytifyTourOpen && !e.ctrlKey && !e.metaKey && !e.altKey) {
      if (k === 'ArrowRight') {
        e.preventDefault();
        keyQueue.push('tour_next');
        return;
      }
      if (k === 'ArrowLeft') {
        e.preventDefault();
        keyQueue.push('tour_prev');
        return;
      }
    }

    if (e.code === 'Space' && !e.ctrlKey && !e.metaKey && !e.altKey) {
      e.preventDefault();
      keyQueue.push('toggle');
    } else if (k === '/' && !e.ctrlKey && !e.metaKey) {
      e.preventDefault();
      keyQueue.push('search');
    } else if ((e.ctrlKey || e.metaKey) && k === 'ArrowRight') {
      e.preventDefault();
      keyQueue.push('next');
    } else if ((e.ctrlKey || e.metaKey) && k === 'ArrowLeft') {
      e.preventDefault();
      keyQueue.push('prev');
    } else if ((e.ctrlKey || e.metaKey) && k === 'ArrowUp') {
      e.preventDefault();
      keyQueue.push('vol_up');
    } else if ((e.ctrlKey || e.metaKey) && k === 'ArrowDown') {
      e.preventDefault();
      keyQueue.push('vol_down');
    } else if (!e.ctrlKey && !e.metaKey && !e.altKey && kl === 'm') {
      keyQueue.push('mute');
    }
  });
  window.addEventListener('wheel', function (e) {
    if (e && (e.ctrlKey || e.metaKey)) {
      e.preventDefault();
    }
  }, { passive: false });
})();
"##;

pub const GENRE_CATEGORIES: &[(&str, &str, &str, &str)] = &[
    ("all", "🔥 Tất cả Top Hits", "Top Hits 2025 official music", "Bảng xếp hạng & Xu hướng"),
    ("usuk", "🇺🇸 Billboard Hot 100", "Billboard Hot 100 pop hits", "Bảng xếp hạng & Xu hướng"),
    ("vpop", "🇻🇳 V-Pop Thịnh Hành", "V-Pop Top Hits 2025", "Bảng xếp hạng & Xu hướng"),
    ("kpop", "🇰🇷 K-Pop Viral Hits", "K-Pop Top Hits 2025", "Bảng xếp hạng & Xu hướng"),
    ("jpop", "🇯🇵 J-Pop Hits", "J-Pop Anime Yoasobi top hits", "Bảng xếp hạng & Xu hướng"),
    ("anime", "🎌 Anime OST & Opening", "Anime opening OST official audio", "Bảng xếp hạng & Xu hướng"),
    ("lofi", "☕ Lo-Fi Chillout & Study", "lofi hip hop chill beats", "Tâm trạng & Tập trung"),
    ("cortisol", "🌿 Low Cortisol & Thư giãn", "ambient chill calm acoustic", "Tâm trạng & Tập trung"),
    ("working", "💻 Deep Focus & Coding", "deep focus instrumental study beats", "Tâm trạng & Tập trung"),
    ("lockin", "🎯 Lock In & Tập trung", "dark synthwave phonk focus", "Tâm trạng & Tập trung"),
    ("gym", "🏋️ Gym & Tập luyện", "gym workout high energy edm", "Tâm trạng & Tập trung"),
    ("nightdrive", "🌃 Late Night Drive", "night drive synthwave outrun", "Tâm trạng & Tập trung"),
    ("edm", "⚡ EDM & Cyber Bass", "EDM Festival Alan Walker Phonk", "Thể loại âm nhạc"),
    ("hiphop", "🎤 Hip-Hop & Trap", "Hip-Hop Trap hits official audio", "Thể loại âm nhạc"),
    ("rock", "🎸 Rock & Alternative", "Rock alternative hits official audio", "Thể loại âm nhạc"),
    ("rnb", "🎷 R&B & Neo-Soul", "top r&b soul songs playlist", "Thể loại âm nhạc"),
    ("jazz", "🎺 Coffee Jazz & Relax", "relaxing coffee shop jazz", "Thể loại âm nhạc"),
    ("classical", "🎻 Cổ điển & Piano", "classical piano study calm", "Thể loại âm nhạc"),
    ("audius", "💎 Audius 320K Hi-Fi", "audius_trending", "Thể loại âm nhạc"),
];

pub struct ThemedCollection {
    pub id: &'static str,
    pub title: &'static str,
    pub desc: &'static str,
    pub badge: &'static str,
    pub cover: &'static str,
    pub category_key: &'static str,
}

pub const THEMED_COLLECTIONS: &[ThemedCollection] = &[
    ThemedCollection {
        id: "vpop",
        title: "V-Pop Quán Quân & Thịnh Hành",
        desc: "Sơn Tùng M-TP, HIEUTHUHAI, Vũ., Wren Evans, Đen Vâu",
        badge: "🇻🇳 V-POP HITS",
        cover: "https://images.unsplash.com/photo-1514525253161-7a46d19cd819?w=600&auto=format&fit=crop&q=80",
        category_key: "vpop",
    },
    ThemedCollection {
        id: "usuk",
        title: "Billboard Global Top 100",
        desc: "Bruno Mars, Lady Gaga, Billie Eilish, Sabrina Carpenter",
        badge: "🌍 BILLBOARD #1",
        cover: "https://images.unsplash.com/photo-1470225620780-dba8ba36b745?w=600&auto=format&fit=crop&q=80",
        category_key: "usuk",
    },
    ThemedCollection {
        id: "lofi",
        title: "Deep Focus & Lo-Fi Chillout",
        desc: "Âm nhạc tập trung sâu, thư giãn học bài & lập trình không xao nhãng",
        badge: "☕ FOCUS & CODE",
        cover: "https://images.unsplash.com/photo-1518495973542-4542c06a5843?w=600&auto=format&fit=crop&q=80",
        category_key: "lofi",
    },
    ThemedCollection {
        id: "kpop_jpop",
        title: "J-Pop & K-Pop All-Kill",
        desc: "ROSÉ, YOASOBI, Creepy Nuts, NewJeans, aespa, Fujii Kaze",
        badge: "🎌 ASIA VIRAL",
        cover: "https://images.unsplash.com/photo-1534447677768-be436bb09401?w=600&auto=format&fit=crop&q=80",
        category_key: "kpop_jpop",
    },
    ThemedCollection {
        id: "edm",
        title: "EDM Festival & Cyber Bass",
        desc: "Alan Walker, Marshmello, Phonk Gym & Bass bùng nổ năng lượng",
        badge: "⚡ BEAST MODE",
        cover: "https://images.unsplash.com/photo-1516450360452-9312f5e86fc7?w=600&auto=format&fit=crop&q=80",
        category_key: "edm",
    },
    ThemedCollection {
        id: "nightdrive",
        title: "Late Night City Drive",
        desc: "Kavinsky, Mr.Kitty, Phonk Synthwave neon huyền ảo xuyên màn đêm",
        badge: "🌃 MIDNIGHT DRIVE",
        cover: "https://images.unsplash.com/photo-1508739773434-c26b3d09e071?w=600&auto=format&fit=crop&q=80",
        category_key: "lofi",
    },
    ThemedCollection {
        id: "acoustic",
        title: "Acoustic & Indie Ballad",
        desc: "Guitar mộc, piano ballad và những giai điệu êm dịu chữa lành tâm hồn",
        badge: "🪕 CHỮA LÀNH",
        cover: "https://images.unsplash.com/photo-1465847899084-d164df4dedc6?w=600&auto=format&fit=crop&q=80",
        category_key: "acoustic",
    },
    ThemedCollection {
        id: "audius",
        title: "Audius Lossless 320K Hi-Fi",
        desc: "Lossless underground 320Kbps chất lượng cao chuẩn phòng thu",
        badge: "⚡ LOSSLESS 320K",
        cover: "https://images.unsplash.com/photo-1511671782779-c97d3d27a1d4?w=600&auto=format&fit=crop&q=80",
        category_key: "audius",
    },
];

pub struct DjRadioBot {
    pub id: &'static str,
    pub name: &'static str,
    pub genre: &'static str,
    pub stream_id: &'static str,
    pub stream_title: &'static str,
}

pub const DJ_RADIO_BOTS: &[DjRadioBot] = &[
    DjRadioBot {
        id: "dj_cyberhawk",
        name: "DJ CyberHawk",
        genre: "Cyberpunk & Synthwave 24/7",
        stream_id: "4xDzrJKXOOY",
        stream_title: "Synthwave Radio 24/7 (Lofi Girl)",
    },
    DjRadioBot {
        id: "dj_neonsamurai",
        name: "NeonSamurai",
        genre: "Phonk & Dark Bass 24/7",
        stream_id: "o4JHOGFnl18",
        stream_title: "Phonk Radio 24/7 (Warrior & Drift Phonk)",
    },
    DjRadioBot {
        id: "dj_lunalofi",
        name: "Luna Lofi",
        genre: "Lofi Girl Chill Radio 24/7",
        stream_id: "jfKfPfyJRdk",
        stream_title: "Lofi Girl Radio 24/7 (Beats to Relax/Study to)",
    },
];

pub const POPULAR_SEARCHES: &[&str] = &[
    "Die With A Smile",
    "APT. ROSÉ",
    "Sơn Tùng M-TP",
    "Creepy Nuts",
    "Alan Walker",
    "V-Pop 2025",
    "Lo-Fi Beats",
    "Billie Eilish",
];

pub const THEME_PALETTE: &[(&str, &str)] = &[
    ("#ff2a55", "Crimson Red"),
    ("#00E5FF", "Cyber Cyan"),
    ("#FFE600", "Solar Gold"),
    ("#10B981", "Matrix Green"),
    ("#A855F7", "Phantom Violet"),
    ("#FFFFFF", "Titanium White"),
    ("#FF6B00", "Agent Orange"),
    ("#3B82F6", "Cobalt Blue"),
];

pub const EQ_BAND_LABELS: &[&str] = &[
    "32Hz", "64Hz", "125Hz", "250Hz", "500Hz", "1kHz", "2kHz", "4kHz", "8kHz", "16kHz",
];

pub const EQ_PRESETS: &[(&str, &str, [f32; 10])] = &[
    ("flat", "Cân bằng (Flat)", [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]),
    ("bass_boost", "Siêu trầm (Bass)", [7.0, 6.0, 5.0, 3.0, 1.0, 0.0, 0.0, 1.0, 2.0, 3.0]),
    ("vocal_booster", "Tôn giọng (Vocal)", [-2.0, -1.0, 0.0, 2.0, 4.0, 5.0, 3.0, 1.0, 0.0, -1.0]),
    ("electronic", "EDM / Dance", [6.0, 5.0, 2.0, 0.0, -2.0, 1.0, 2.0, 4.0, 5.0, 5.0]),
    ("rock", "Rock & Metal", [5.0, 4.0, 3.0, 1.0, -1.0, 0.0, 2.0, 4.0, 5.0, 5.0]),
    ("hiphop", "Hip-Hop & R&B", [6.0, 5.0, 3.0, 1.0, -1.0, 0.0, 1.0, 2.0, 4.0, 4.0]),
    ("treble_booster", "Sáng tiếng (Treble)", [-1.0, 0.0, 0.0, 1.0, 2.0, 3.0, 4.0, 5.0, 6.0, 7.0]),
    ("lofi", "Lo-Fi Chill", [3.5, 3.0, 2.0, 1.0, 0.0, -1.5, -3.0, -4.0, -5.0, -6.0]),
    ("acoustic", "Acoustic", [2.0, 1.5, 1.0, 2.5, 3.0, 2.0, 2.5, 3.0, 2.0, 1.5]),
];

pub fn build_eq_curve_svg_paths(gains: &[f32; 10], enabled: bool) -> (String, String, Vec<(f64, f64)>) {
    let width = 640.0f64;
    let height = 116.0f64;
    let zero_y = height * 0.5;
    let pad_x = 28.0f64;
    let step_x = (width - pad_x * 2.0) / 9.0;

    let mut pts = Vec::with_capacity(10);
    for (i, &raw) in gains.iter().enumerate() {
        let g = if enabled {
            (raw.clamp(-15.0, 15.0)) as f64
        } else {
            0.0
        };
        let y = zero_y + (-g / 15.0) * (zero_y - 14.0);
        let x = pad_x + (i as f64) * step_x;
        pts.push((x, y));
    }

    let mut stroke_d = format!("M {:.1} {:.1}", pts[0].0, pts[0].1);
    for w in pts.windows(2) {
        let (x0, y0) = w[0];
        let (x1, y1) = w[1];
        let cpx = (x0 + x1) * 0.5;
        stroke_d.push_str(&format!(
            " C {cpx:.1} {y0:.1}, {cpx:.1} {y1:.1}, {x1:.1} {y1:.1}"
        ));
    }
    let fill_d = format!(
        "{stroke_d} L {:.1} {height:.0} L {:.1} {height:.0} Z",
        pts[9].0, pts[0].0
    );
    (stroke_d, fill_d, pts)
}

pub const SPY_AVATAR_META: &[(&str, &str)] = &[
    ("agent", "Spytify Agent"),
    ("vinyl", "Studio Vinyl"),
    ("pulse", "Equalizer Pulse"),
    ("phantom", "Phantom Visor"),
    ("nova", "Sonic Compass"),
    ("mono", "Monochrome Wave"),
];

pub fn normalize_spy_avatar_id(raw: &str) -> Option<&'static str> {
    match raw.trim().to_ascii_lowercase().as_str() {
        "agent" | "agent007" => Some("agent"),
        "vinyl" | "synth" => Some("vinyl"),
        "pulse" | "hacker" | "dj" => Some("pulse"),
        "phantom" | "shadow" => Some("phantom"),
        "nova" | "golden" | "viper" => Some("nova"),
        "mono" | "titan" => Some("mono"),
        _ => None,
    }
}

pub fn build_spy_avatar_svg(id: &str, light_mode: bool) -> String {
    let norm = normalize_spy_avatar_id(id).unwrap_or("agent");
    // (bg, surface, ring, accent, ink, muted)
    let (bg, surface, ring, accent, ink, muted) = if light_mode {
        match norm {
            "vinyl" => ("#EEF4FF", "#DCE7FE", "#BDCEF8", "#2563EB", "#1E293B", "#FFFFFF"),
            "pulse" => ("#ECF8F3", "#D5EFE3", "#B0DEC9", "#059669", "#0F2E24", "#ECFDF5"),
            "phantom" => ("#F4EFFD", "#E4D8FA", "#CBB7F5", "#7C3AED", "#241B35", "#F5F3FF"),
            "nova" => ("#FDF5E8", "#FAE6C8", "#EECF9E", "#D97706", "#2E2110", "#FFFBEB"),
            "mono" => ("#F0EDE6", "#E3DEC9", "#CBC4B5", "#1F242D", "#1F242D", "#FAF9F5"),
            _ => ("#FBF1F3", "#F6DDE3", "#E8BFC8", "#D91B49", "#1F242D", "#FCECF0"),
        }
    } else {
        match norm {
            "vinyl" => ("#0F141E", "#172235", "#253856", "#60A5FA", "#0B101A", "#E2E8F0"),
            "pulse" => ("#0E1614", "#152722", "#224239", "#34D399", "#ECFDF5", "#10221D"),
            "phantom" => ("#14101D", "#211833", "#372657", "#C084FC", "#F5F3FF", "#191326"),
            "nova" => ("#19140E", "#291F12", "#45341B", "#FBBF24", "#FFFBEB", "#1E1810"),
            "mono" => ("#141418", "#202026", "#32323B", "#F4F4F5", "#F4F4F5", "#18181D"),
            _ => ("#151015", "#241620", "#3E2231", "#FF3B66", "#F8FAFC", "#1B1117"),
        }
    };

    let inner = match norm {
        "vinyl" => format!(
            "<circle cx='50' cy='50' r='35' fill='{surface}' stroke='{ring}' stroke-width='1.5'/>\
             <circle cx='50' cy='50' r='29' fill='none' stroke='{accent}' stroke-width='1.4' stroke-opacity='0.35'/>\
             <circle cx='50' cy='50' r='23' fill='none' stroke='{accent}' stroke-width='1.4' stroke-opacity='0.5'/>\
             <path d='M25 38 A28 28 0 0 1 46 22' fill='none' stroke='{muted}' stroke-width='2.5' stroke-linecap='round' stroke-opacity='0.75'/>\
             <circle cx='50' cy='50' r='14' fill='{accent}'/>\
             <circle cx='50' cy='50' r='5' fill='{bg}'/>"
        ),
        "pulse" => format!(
            "<circle cx='50' cy='50' r='42' fill='none' stroke='{ring}' stroke-width='1.5'/>\
             <path d='M27 52 A23 23 0 0 1 73 52' fill='none' stroke='{ink}' stroke-width='4' stroke-linecap='round'/>\
             <rect x='22' y='47' width='8' height='17' rx='4' fill='{accent}'/>\
             <rect x='70' y='47' width='8' height='17' rx='4' fill='{accent}'/>\
             <rect x='37' y='47' width='4' height='14' rx='2' fill='{ink}' fill-opacity='0.85'/>\
             <rect x='44' y='41' width='4' height='24' rx='2' fill='{accent}'/>\
             <rect x='52' y='44' width='4' height='20' rx='2' fill='{ink}' fill-opacity='0.85'/>\
             <rect x='59' y='48' width='4' height='12' rx='2' fill='{accent}'/>"
        ),
        "phantom" => format!(
            "<circle cx='50' cy='50' r='42' fill='none' stroke='{ring}' stroke-width='1.5'/>\
             <path d='M26 78 C26 42 35 23 50 23 C65 23 74 42 74 78 Z' fill='{surface}' stroke='{accent}' stroke-width='2.2' stroke-linejoin='round'/>\
             <rect x='32' y='43' width='36' height='14' rx='7' fill='{ink}'/>\
             <circle cx='42' cy='50' r='2.6' fill='{accent}'/>\
             <circle cx='58' cy='50' r='2.6' fill='{accent}'/>\
             <path d='M40 67 L50 62 L60 67' fill='none' stroke='{accent}' stroke-width='2' stroke-linecap='round' stroke-linejoin='round'/>"
        ),
        "nova" => format!(
            "<circle cx='50' cy='50' r='42' fill='none' stroke='{ring}' stroke-width='1.5'/>\
             <circle cx='50' cy='50' r='28' fill='{surface}' stroke='{accent}' stroke-width='2' stroke-dasharray='6 4'/>\
             <path d='M50 25 L56.5 43.5 L75 50 L56.5 56.5 L50 75 L43.5 56.5 L25 50 L43.5 43.5 Z' fill='{accent}'/>\
             <circle cx='50' cy='50' r='6' fill='{bg}'/>"
        ),
        "mono" => format!(
            "<circle cx='50' cy='50' r='42' fill='none' stroke='{ring}' stroke-width='1.5'/>\
             <circle cx='50' cy='50' r='29' fill='{surface}'/>\
             <path d='M27 50 Q35 33 43 50 T59 50 T73 50' fill='none' stroke='{accent}' stroke-width='4' stroke-linecap='round'/>\
             <circle cx='50' cy='30' r='2.5' fill='{accent}'/>\
             <circle cx='50' cy='70' r='2.5' fill='{accent}'/>"
        ),
        _ => format!(
            "<circle cx='50' cy='50' r='42' fill='none' stroke='{ring}' stroke-width='1.5'/>\
             <path d='M31 38 C32 23 68 23 69 38 Z' fill='{ink}'/>\
             <path d='M32 34 Q50 32 68 34' stroke='{accent}' stroke-width='3' fill='none' stroke-linecap='round'/>\
             <rect x='19' y='36' width='62' height='5' rx='2.5' fill='{accent}'/>\
             <circle cx='40' cy='53' r='6.5' fill='{surface}' stroke='{ink}' stroke-width='2.5'/>\
             <circle cx='60' cy='53' r='6.5' fill='{surface}' stroke='{ink}' stroke-width='2.5'/>\
             <line x1='46.5' y1='53' x2='53.5' y2='53' stroke='{ink}' stroke-width='2.2' stroke-linecap='round'/>\
             <path d='M34 73 Q50 82 66 73' fill='none' stroke='{ink}' stroke-width='3' stroke-linecap='round'/>\
             <circle cx='50' cy='70' r='2.6' fill='{accent}'/>"
        ),
    };

    let svg = format!(
        "<svg xmlns='http://www.w3.org/2000/svg' data-spytify-preset='{norm}' viewBox='0 0 100 100'><rect width='100' height='100' fill='{bg}'/>{inner}</svg>"
    );
    format!("data:image/svg+xml;utf8,{}", svg.replace('#', "%23"))
}

/// Interleave multi-source search results in Spytify's 2 YouTube : 1 SoundCloud : 1 Audius cadence.
pub fn interleave_search_tracks(
    yt: Vec<Track>,
    sc: Vec<Track>,
    audius: Vec<Track>,
) -> Vec<Track> {
    let mut yt_it = yt.into_iter().peekable();
    let mut sc_it = sc.into_iter().peekable();
    let mut aud_it = audius.into_iter().peekable();
    let mut out = Vec::new();
    while yt_it.peek().is_some() || sc_it.peek().is_some() || aud_it.peek().is_some() {
        for _ in 0..2 {
            if let Some(t) = yt_it.next() {
                out.push(t);
            }
        }
        if let Some(t) = sc_it.next() {
            out.push(t);
        }
        if let Some(t) = aud_it.next() {
            out.push(t);
        }
    }
    out
}

#[derive(Debug, Clone, PartialEq)]
pub struct LyricLine {
    pub time_secs: f64,
    pub text: String,
}

pub fn parse_lrc(raw: &str) -> Vec<LyricLine> {
    let mut out = Vec::new();
    for line in raw.lines() {
        let trimmed = line.trim();
        if !trimmed.starts_with('[') {
            continue;
        }
        let Some((tag, content)) = trimmed.split_once(']') else {
            continue;
        };
        let ts = tag.trim_start_matches('[').trim();
        let Some((mins_s, secs_s)) = ts.split_once(':') else {
            continue;
        };
        let Ok(mins) = mins_s.trim().parse::<f64>() else {
            continue;
        };
        let Ok(secs) = secs_s.trim().parse::<f64>() else {
            continue;
        };
        let lyric = content.trim().to_string();
        if !lyric.is_empty() {
            out.push(LyricLine {
                time_secs: mins * 60.0 + secs,
                text: lyric,
            });
        }
    }
    out.sort_by(|a, b| {
        a.time_secs
            .partial_cmp(&b.time_secs)
            .unwrap_or(std::cmp::Ordering::Equal)
    });
    out
}

const LYRICS_NOISE_WORDS: &[&str] = &[
    "official",
    "video",
    "audio",
    "music video",
    "mv",
    "hd",
    "4k",
    "lyrics",
    "lyric",
    "live",
    "concert",
    "remastered",
    "explicit",
    "visualizer",
    "session",
];

fn remove_noise_enclosed(input: &str, open: char, close: char) -> String {
    let mut out = String::with_capacity(input.len());
    let mut rest = input;
    while let Some(start) = rest.find(open) {
        out.push_str(&rest[..start]);
        let after_open = &rest[start + open.len_utf8()..];
        if let Some(end) = after_open.find(close) {
            let inner = &after_open[..end];
            let lower = inner.to_lowercase();
            if LYRICS_NOISE_WORDS.iter().any(|w| lower.contains(w)) {
                rest = &after_open[end + close.len_utf8()..];
                continue;
            }
            out.push(open);
            out.push_str(inner);
            out.push(close);
            rest = &after_open[end + close.len_utf8()..];
        } else {
            out.push(open);
            rest = after_open;
        }
    }
    out.push_str(rest);
    out
}

pub fn strip_parens_and_brackets(raw: &str) -> String {
    let mut out = String::with_capacity(raw.len());
    let mut paren_depth: usize = 0;
    let mut bracket_depth: usize = 0;
    for ch in raw.chars() {
        match ch {
            '(' => paren_depth += 1,
            ')' if paren_depth > 0 => paren_depth -= 1,
            '[' => bracket_depth += 1,
            ']' if bracket_depth > 0 => bracket_depth -= 1,
            _ if paren_depth == 0 && bracket_depth == 0 => out.push(ch),
            _ => {}
        }
    }
    out.split_whitespace().collect::<Vec<_>>().join(" ")
}

pub fn clean_lyrics_title(raw: &str) -> String {
    let before_pipe = raw.split('|').next().unwrap_or(raw);
    let no_sq = remove_noise_enclosed(before_pipe, '[', ']');
    let no_par = remove_noise_enclosed(&no_sq, '(', ')');
    let lower = no_par.to_lowercase();
    let cut_idx = [" feat.", " feat ", " ft.", " ft "]
        .iter()
        .filter_map(|pat| lower.find(pat))
        .min();
    let sliced = match cut_idx {
        Some(idx) => &no_par[..idx],
        None => &no_par,
    };
    sliced.split_whitespace().collect::<Vec<_>>().join(" ")
}

pub fn split_yt_artist_title(clean_title: &str) -> Option<(String, String)> {
    for sep in [" - ", " – ", " — "] {
        if let Some((left, right)) = clean_title.split_once(sep) {
            let artist_part = strip_parens_and_brackets(left).trim().to_string();
            let track_part = strip_parens_and_brackets(right).trim().to_string();
            if !artist_part.is_empty() && !track_part.is_empty() {
                return Some((artist_part, track_part));
            }
        }
    }
    None
}

pub fn clean_lyrics_artist(raw: &str) -> String {
    let mut s = raw.trim().to_string();
    for suffix in [" - Topic", " - topic", "VEVO", "vevo", "Official", "official"] {
        if let Some(prefix) = s.strip_suffix(suffix) {
            s = prefix.trim().to_string();
        }
    }
    let primary = s
        .split([',', '&', '/'])
        .next()
        .unwrap_or(&s)
        .trim()
        .to_string();
    if primary.is_empty() {
        raw.trim().to_string()
    } else {
        primary
    }
}

fn extract_lines_from_lrclib_item(
    val: &serde_json::Value,
    duration_secs: Option<u64>,
) -> Option<(bool, Vec<LyricLine>)> {
    if let Some(synced) = val.get("syncedLyrics").and_then(|v| v.as_str()) {
        let lines = parse_lrc(synced);
        if !lines.is_empty() {
            return Some((true, lines));
        }
    }
    if let Some(plain) = val.get("plainLyrics").and_then(|v| v.as_str()) {
        let raw_lines: Vec<String> = plain
            .lines()
            .map(str::trim)
            .filter(|l| !l.is_empty())
            .map(|l| l.to_string())
            .collect();
        if !raw_lines.is_empty() {
            let step = match duration_secs {
                Some(d) if d > 10 && d < 3600 => {
                    (d as f64 / raw_lines.len().max(1) as f64).clamp(1.8, 6.0)
                }
                _ => 3.0,
            };
            let lines = raw_lines
                .into_iter()
                .enumerate()
                .map(|(i, text)| LyricLine {
                    time_secs: (i as f64) * step,
                    text,
                })
                .collect();
            return Some((false, lines));
        }
    }
    None
}

async fn try_lrclib_get(
    client: &reqwest::Client,
    track: &str,
    artist: &str,
    duration_secs: Option<u64>,
) -> Option<(bool, Vec<LyricLine>)> {
    if track.trim().is_empty() || artist.trim().is_empty() {
        return None;
    }
    let resp = client
        .get("https://lrclib.net/api/get")
        .query(&[("track_name", track.trim()), ("artist_name", artist.trim())])
        .send()
        .await
        .ok()?;
    if !resp.status().is_success() {
        return None;
    }
    let val = resp.json::<serde_json::Value>().await.ok()?;
    extract_lines_from_lrclib_item(&val, duration_secs)
}

pub async fn fetch_lyrics_native(
    title: &str,
    artist: &str,
    duration_secs: Option<u64>,
) -> Result<Vec<LyricLine>, String> {
    let clean_t = clean_lyrics_title(title);
    if clean_t.is_empty() {
        return Err("Thiếu tên bài hát".to_string());
    }
    let stripped_t = strip_parens_and_brackets(&clean_t);
    let clean_a = clean_lyrics_artist(artist);
    let split_pair = split_yt_artist_title(&clean_t);

    let client = reqwest::Client::builder()
        .user_agent("SpytifyMusicPlayer/1.3 (https://github.com/anhdangtutien/Spytify)")
        .timeout(std::time::Duration::from_secs(8))
        .build()
        .map_err(|e| e.to_string())?;

    // Stage 1: exact /api/get attempts
    if let Some((_, lines)) = try_lrclib_get(&client, &clean_t, &clean_a, duration_secs).await {
        return Ok(lines);
    }
    if let Some((ref parsed_a, ref parsed_t)) = split_pair {
        if let Some((_, lines)) =
            try_lrclib_get(&client, parsed_t, parsed_a, duration_secs).await
        {
            return Ok(lines);
        }
    }
    if !stripped_t.is_empty() && stripped_t != clean_t {
        if let Some((_, lines)) =
            try_lrclib_get(&client, &stripped_t, &clean_a, duration_secs).await
        {
            return Ok(lines);
        }
    }

    // Stage 2: broad /api/search?q=... ranked by duration proximity & synced preference
    let mut queries: Vec<String> = Vec::new();
    let mut push_q = |q: String| {
        let trimmed = q.trim().to_string();
        if !trimmed.is_empty() && !queries.iter().any(|x| x.eq_ignore_ascii_case(&trimmed)) {
            queries.push(trimmed);
        }
    };

    if let Some((ref parsed_a, ref parsed_t)) = split_pair {
        push_q(format!("{parsed_t} {parsed_a}"));
    }
    if !clean_a.is_empty() {
        push_q(format!("{clean_t} {clean_a}"));
        if !stripped_t.is_empty() {
            push_q(format!("{stripped_t} {clean_a}"));
        }
    }
    if !stripped_t.is_empty() {
        push_q(stripped_t.clone());
    }
    if let Some((_, ref parsed_t)) = split_pair {
        push_q(parsed_t.clone());
    }

    let target_dur = duration_secs.filter(|&d| d > 0 && d < 86_400);

    for q in queries {
        let Ok(resp) = client
            .get("https://lrclib.net/api/search")
            .query(&[("q", q.as_str())])
            .send()
            .await
        else {
            continue;
        };
        if !resp.status().is_success() {
            continue;
        }
        let Ok(serde_json::Value::Array(items)) = resp.json::<serde_json::Value>().await else {
            continue;
        };
        if items.is_empty() {
            continue;
        }

        let mut synced_hits: Vec<(u64, Vec<LyricLine>)> = Vec::new();
        let mut plain_hits: Vec<(u64, Vec<LyricLine>)> = Vec::new();
        for item in &items {
            let item_dur = item
                .get("duration")
                .and_then(|v| v.as_f64())
                .map(|d| d.round().max(0.0) as u64)
                .unwrap_or(0);
            let dur_diff = match target_dur {
                Some(td) if item_dur > 0 => td.abs_diff(item_dur),
                Some(_) => 9_999,
                None => 0,
            };
            if let Some((is_synced, lines)) = extract_lines_from_lrclib_item(item, duration_secs) {
                if is_synced {
                    synced_hits.push((dur_diff, lines));
                } else {
                    plain_hits.push((dur_diff, lines));
                }
            }
        }

        if !synced_hits.is_empty() {
            synced_hits.sort_by_key(|(diff, _)| *diff);
            return Ok(synced_hits.into_iter().next().unwrap().1);
        }
        if !plain_hits.is_empty() {
            plain_hits.sort_by_key(|(diff, _)| *diff);
            return Ok(plain_hits.into_iter().next().unwrap().1);
        }
    }

    Err("Chưa tìm thấy lời bài hát.".to_string())
}

#[derive(Debug, Clone, Default)]
pub struct LocalAudioMeta {
    pub title: Option<String>,
    pub artist: Option<String>,
    pub album: Option<String>,
    pub duration_secs: u64,
    pub cover_art: Option<String>,
}

fn read_syncsafe_u32(b: &[u8]) -> u32 {
    if b.len() < 4 {
        return 0;
    }
    ((b[0] as u32 & 0x7F) << 21)
        | ((b[1] as u32 & 0x7F) << 14)
        | ((b[2] as u32 & 0x7F) << 7)
        | (b[3] as u32 & 0x7F)
}

fn decode_id3_text(data: &[u8]) -> Option<String> {
    if data.is_empty() {
        return None;
    }
    let enc = data[0];
    let raw = &data[1..];
    let text = match enc {
        0 => raw
            .iter()
            .take_while(|&&b| b != 0)
            .map(|&b| b as char)
            .collect::<String>(),
        1 => {
            let (le, body) = if raw.len() >= 2 && raw[0] == 0xFF && raw[1] == 0xFE {
                (true, &raw[2..])
            } else if raw.len() >= 2 && raw[0] == 0xFE && raw[1] == 0xFF {
                (false, &raw[2..])
            } else {
                (true, raw)
            };
            let mut u16s = Vec::with_capacity(body.len() / 2);
            for chunk in body.chunks_exact(2) {
                let code = if le {
                    u16::from_le_bytes([chunk[0], chunk[1]])
                } else {
                    u16::from_be_bytes([chunk[0], chunk[1]])
                };
                if code == 0 {
                    break;
                }
                u16s.push(code);
            }
            String::from_utf16_lossy(&u16s)
        }
        2 => {
            let mut u16s = Vec::with_capacity(raw.len() / 2);
            for chunk in raw.chunks_exact(2) {
                let code = u16::from_be_bytes([chunk[0], chunk[1]]);
                if code == 0 {
                    break;
                }
                u16s.push(code);
            }
            String::from_utf16_lossy(&u16s)
        }
        _ => {
            let slice = raw.split(|&b| b == 0).next().unwrap_or(raw);
            String::from_utf8_lossy(slice).to_string()
        }
    };
    let clean = text.trim_matches(|c: char| c == '\0' || c.is_whitespace()).to_string();
    if clean.is_empty() {
        None
    } else {
        Some(clean)
    }
}

fn normalize_image_mime(raw: &str, data: &[u8]) -> &'static str {
    let lower = raw.trim().to_ascii_lowercase();
    if lower.contains("png") || data.starts_with(&[0x89, 0x50, 0x4E, 0x47]) {
        "image/png"
    } else if lower.contains("webp") {
        "image/webp"
    } else if lower.contains("gif") {
        "image/gif"
    } else {
        "image/jpeg"
    }
}

fn encode_cover_data_url(mime: &str, bytes: &[u8]) -> Option<String> {
    if bytes.is_empty() || bytes.len() > 3 * 1024 * 1024 {
        return None;
    }
    let norm = normalize_image_mime(mime, bytes);
    Some(format!("data:{};base64,{}", norm, BASE64.encode(bytes)))
}

fn parse_id3v2_from_file(file: &mut std::fs::File, out: &mut LocalAudioMeta) -> u64 {
    use std::io::{Read, Seek, SeekFrom};

    if file.seek(SeekFrom::Start(0)).is_err() {
        return 0;
    }
    let mut hdr = [0u8; 10];
    if file.read_exact(&mut hdr).is_err() || &hdr[0..3] != b"ID3" {
        return 0;
    }
    let ver = hdr[3];
    let flags = hdr[5];
    let tag_payload_len = read_syncsafe_u32(&hdr[6..10]) as usize;
    let total_end = 10u64 + tag_payload_len as u64;
    let read_len = tag_payload_len.min(4 * 1024 * 1024);
    let mut buf = vec![0u8; read_len];
    if file.read_exact(&mut buf).is_err() {
        return total_end;
    }

    let mut pos = 0usize;
    if (flags & 0x40) != 0 && buf.len() >= 4 {
        let ext_len = if ver >= 4 {
            read_syncsafe_u32(&buf[0..4]) as usize
        } else {
            u32::from_be_bytes([buf[0], buf[1], buf[2], buf[3]]) as usize + 4
        };
        pos = pos.saturating_add(ext_len).min(buf.len());
    }

    while pos + 10 <= buf.len() {
        let fid = &buf[pos..pos + 4];
        if fid[0] == 0 {
            break;
        }
        let fsize = if ver >= 4 {
            read_syncsafe_u32(&buf[pos + 4..pos + 8]) as usize
        } else {
            u32::from_be_bytes([buf[pos + 4], buf[pos + 5], buf[pos + 6], buf[pos + 7]]) as usize
        };
        pos += 10;
        if fsize == 0 || pos + fsize > buf.len() {
            break;
        }
        let payload = &buf[pos..pos + fsize];
        match fid {
            b"TIT2" => {
                if out.title.is_none() {
                    out.title = decode_id3_text(payload);
                }
            }
            b"TPE1" => {
                if out.artist.is_none() {
                    out.artist = decode_id3_text(payload);
                }
            }
            b"TALB" => {
                if out.album.is_none() {
                    out.album = decode_id3_text(payload);
                }
            }
            b"APIC" => {
                if out.cover_art.is_none() && payload.len() > 4 {
                    let enc = payload[0];
                    if let Some(mime_end_rel) = payload[1..].iter().position(|&b| b == 0) {
                        let mime_str = String::from_utf8_lossy(&payload[1..1 + mime_end_rel]);
                        let after_type = 1 + mime_end_rel + 1 + 1;
                        if after_type <= payload.len() {
                            let desc_slice = &payload[after_type..];
                            let img_offset = if enc == 1 || enc == 2 {
                                let mut i = 0;
                                while i + 1 < desc_slice.len() {
                                    if desc_slice[i] == 0 && desc_slice[i + 1] == 0 {
                                        break;
                                    }
                                    i += 2;
                                }
                                (i + 2).min(desc_slice.len())
                            } else {
                                desc_slice
                                    .iter()
                                    .position(|&b| b == 0)
                                    .map(|p| p + 1)
                                    .unwrap_or(desc_slice.len())
                            };
                            out.cover_art =
                                encode_cover_data_url(&mime_str, &desc_slice[img_offset..]);
                        }
                    }
                }
            }
            _ => {}
        }
        pos += fsize;
    }

    total_end
}

fn parse_flac_from_file(file: &mut std::fs::File, out: &mut LocalAudioMeta) {
    use std::io::{Read, Seek, SeekFrom};

    if file.seek(SeekFrom::Start(0)).is_err() {
        return;
    }
    let mut magic = [0u8; 4];
    if file.read_exact(&mut magic).is_err() || &magic != b"fLaC" {
        return;
    }

    for _ in 0..64 {
        let mut bh = [0u8; 4];
        if file.read_exact(&mut bh).is_err() {
            break;
        }
        let is_last = (bh[0] & 0x80) != 0;
        let btype = bh[0] & 0x7F;
        let blen = ((bh[1] as u32) << 16) | ((bh[2] as u32) << 8) | (bh[3] as u32);
        let should_read = matches!(btype, 0 | 4 | 6) && blen <= 4 * 1024 * 1024;
        if should_read {
            let mut b = vec![0u8; blen as usize];
            if file.read_exact(&mut b).is_err() {
                break;
            }
            match btype {
                0 if b.len() >= 18 => {
                    let sr = ((b[10] as u32) << 12) | ((b[11] as u32) << 4) | ((b[12] as u32) >> 4);
                    let total_samples = (((b[13] & 0x0F) as u64) << 32)
                        | (u32::from_be_bytes([b[14], b[15], b[16], b[17]]) as u64);
                    if sr > 0 && out.duration_secs == 0 {
                        out.duration_secs = total_samples / sr as u64;
                    }
                }
                4 if b.len() >= 8 => {
                    let vlen = u32::from_le_bytes([b[0], b[1], b[2], b[3]]) as usize;
                    let mut p = 4usize.saturating_add(vlen);
                    if p + 4 <= b.len() {
                        let count = u32::from_le_bytes([b[p], b[p + 1], b[p + 2], b[p + 3]]).min(512);
                        p += 4;
                        for _ in 0..count {
                            if p + 4 > b.len() {
                                break;
                            }
                            let clen = u32::from_le_bytes([b[p], b[p + 1], b[p + 2], b[p + 3]]) as usize;
                            p += 4;
                            if p + clen > b.len() {
                                break;
                            }
                            let entry = String::from_utf8_lossy(&b[p..p + clen]);
                            if let Some((k, v)) = entry.split_once('=') {
                                let val = v.trim();
                                if !val.is_empty() {
                                    match k.trim().to_ascii_uppercase().as_str() {
                                        "TITLE" if out.title.is_none() => out.title = Some(val.to_string()),
                                        "ARTIST" if out.artist.is_none() => out.artist = Some(val.to_string()),
                                        "ALBUM" if out.album.is_none() => out.album = Some(val.to_string()),
                                        _ => {}
                                    }
                                }
                            }
                            p += clen;
                        }
                    }
                }
                6 if out.cover_art.is_none() && b.len() >= 32 => {
                    let mut p = 4usize;
                    let mlen = u32::from_be_bytes([b[p], b[p + 1], b[p + 2], b[p + 3]]) as usize;
                    p += 4;
                    if p + mlen + 4 <= b.len() {
                        let mime = String::from_utf8_lossy(&b[p..p + mlen]).to_string();
                        p += mlen;
                        let dlen = u32::from_be_bytes([b[p], b[p + 1], b[p + 2], b[p + 3]]) as usize;
                        p += 4usize.saturating_add(dlen).saturating_add(16);
                        if p + 4 <= b.len() {
                            let img_len = u32::from_be_bytes([b[p], b[p + 1], b[p + 2], b[p + 3]]) as usize;
                            p += 4;
                            if p + img_len <= b.len() {
                                out.cover_art = encode_cover_data_url(&mime, &b[p..p + img_len]);
                            }
                        }
                    }
                }
                _ => {}
            }
        } else if file.seek(SeekFrom::Current(blen as i64)).is_err() {
            break;
        }
        if is_last {
            break;
        }
    }
}

fn parse_wav_from_file(file: &mut std::fs::File, out: &mut LocalAudioMeta) {
    use std::io::{Read, Seek, SeekFrom};

    if file.seek(SeekFrom::Start(0)).is_err() {
        return;
    }
    let mut hdr = [0u8; 12];
    if file.read_exact(&mut hdr).is_err() || &hdr[0..4] != b"RIFF" || &hdr[8..12] != b"WAVE" {
        return;
    }
    let mut byte_rate = 0u32;
    let mut data_bytes = 0u64;
    for _ in 0..64 {
        let mut ch = [0u8; 8];
        if file.read_exact(&mut ch).is_err() {
            break;
        }
        let cid = &ch[0..4];
        let clen = u32::from_le_bytes([ch[4], ch[5], ch[6], ch[7]]) as u64;
        if cid == b"fmt " && clen >= 12 {
            let mut fmt_b = [0u8; 12];
            if file.read_exact(&mut fmt_b).is_err() {
                break;
            }
            byte_rate = u32::from_le_bytes([fmt_b[8], fmt_b[9], fmt_b[10], fmt_b[11]]);
            let rem = (clen - 12) + (clen & 1);
            if rem > 0 && file.seek(SeekFrom::Current(rem as i64)).is_err() {
                break;
            }
        } else if cid == b"data" {
            data_bytes = clen;
            break;
        } else {
            let skip = clen + (clen & 1);
            if file.seek(SeekFrom::Current(skip as i64)).is_err() {
                break;
            }
        }
    }
    if byte_rate > 0 && data_bytes > 0 && out.duration_secs == 0 {
        out.duration_secs = data_bytes / byte_rate as u64;
    }
}

fn parse_mp4_ilst(buf: &[u8], out: &mut LocalAudioMeta) {
    let mut p = 0usize;
    while p + 8 <= buf.len() {
        let sz = u32::from_be_bytes([buf[p], buf[p + 1], buf[p + 2], buf[p + 3]]) as usize;
        if sz < 8 || p + sz > buf.len() {
            break;
        }
        let tag = &buf[p + 4..p + 8];
        let item = &buf[p + 8..p + sz];
        let mut cp = 0usize;
        while cp + 8 <= item.len() {
            let csz = u32::from_be_bytes([item[cp], item[cp + 1], item[cp + 2], item[cp + 3]]) as usize;
            if csz < 8 || cp + csz > item.len() {
                break;
            }
            if &item[cp + 4..cp + 8] == b"data" && csz > 16 {
                let data_type = u32::from_be_bytes([item[cp + 8], item[cp + 9], item[cp + 10], item[cp + 11]]);
                let val_bytes = &item[cp + 16..cp + csz];
                match tag {
                    b"\xa9nam" if out.title.is_none() => {
                        let s = String::from_utf8_lossy(val_bytes).trim().to_string();
                        if !s.is_empty() {
                            out.title = Some(s);
                        }
                    }
                    b"\xa9ART" if out.artist.is_none() => {
                        let s = String::from_utf8_lossy(val_bytes).trim().to_string();
                        if !s.is_empty() {
                            out.artist = Some(s);
                        }
                    }
                    b"\xa9alb" if out.album.is_none() => {
                        let s = String::from_utf8_lossy(val_bytes).trim().to_string();
                        if !s.is_empty() {
                            out.album = Some(s);
                        }
                    }
                    b"covr" if out.cover_art.is_none() => {
                        let mime = if data_type == 14 { "image/png" } else { "image/jpeg" };
                        out.cover_art = encode_cover_data_url(mime, val_bytes);
                    }
                    _ => {}
                }
                break;
            }
            cp += csz;
        }
        p += sz;
    }
}

fn parse_mp4_moov_children(buf: &[u8], out: &mut LocalAudioMeta) {
    let mut p = 0usize;
    while p + 8 <= buf.len() {
        let sz = u32::from_be_bytes([buf[p], buf[p + 1], buf[p + 2], buf[p + 3]]) as usize;
        if sz < 8 || p + sz > buf.len() {
            break;
        }
        let kind = &buf[p + 4..p + 8];
        let body = &buf[p + 8..p + sz];
        match kind {
            b"mvhd" if out.duration_secs == 0 && !body.is_empty() => {
                if body[0] == 0 && body.len() >= 20 {
                    let ts = u32::from_be_bytes([body[12], body[13], body[14], body[15]]);
                    let dur = u32::from_be_bytes([body[16], body[17], body[18], body[19]]);
                    if ts > 0 {
                        out.duration_secs = (dur as u64) / (ts as u64);
                    }
                } else if body[0] == 1 && body.len() >= 32 {
                    let ts = u32::from_be_bytes([body[20], body[21], body[22], body[23]]);
                    let dur = u64::from_be_bytes([
                        body[24], body[25], body[26], body[27], body[28], body[29], body[30], body[31],
                    ]);
                    if ts > 0 {
                        out.duration_secs = dur / (ts as u64);
                    }
                }
            }
            b"udta" => parse_mp4_moov_children(body, out),
            b"meta" if body.len() > 4 => parse_mp4_moov_children(&body[4..], out),
            b"ilst" => parse_mp4_ilst(body, out),
            _ => {}
        }
        p += sz;
    }
}

fn parse_mp4_from_file(file: &mut std::fs::File, file_len: u64, out: &mut LocalAudioMeta) {
    use std::io::{Read, Seek, SeekFrom};

    if file.seek(SeekFrom::Start(0)).is_err() {
        return;
    }
    let mut offset = 0u64;
    for _ in 0..64 {
        if offset + 8 > file_len {
            break;
        }
        let mut bh = [0u8; 8];
        if file.read_exact(&mut bh).is_err() {
            break;
        }
        let sz32 = u32::from_be_bytes([bh[0], bh[1], bh[2], bh[3]]) as u64;
        let kind = &bh[4..8];
        if offset == 0 && kind != b"ftyp" {
            return;
        }
        let (box_size, header_len) = if sz32 == 1 {
            let mut ext = [0u8; 8];
            if file.read_exact(&mut ext).is_err() {
                break;
            }
            (u64::from_be_bytes(ext), 16u64)
        } else if sz32 == 0 {
            (file_len.saturating_sub(offset), 8u64)
        } else {
            (sz32, 8u64)
        };
        if box_size < header_len {
            break;
        }
        let payload_len = box_size - header_len;
        if kind == b"moov" {
            if payload_len <= 4 * 1024 * 1024 {
                let mut moov = vec![0u8; payload_len as usize];
                if file.read_exact(&mut moov).is_ok() {
                    parse_mp4_moov_children(&moov, out);
                }
            }
            break;
        }
        offset = offset.saturating_add(box_size);
        if file.seek(SeekFrom::Start(offset)).is_err() {
            break;
        }
    }
}

fn estimate_mp3_duration_from_file(file: &mut std::fs::File, start_offset: u64, file_len: u64) -> u64 {
    use std::io::{Read, Seek, SeekFrom};

    const MPEG1_L3_KBPS: [u64; 16] = [0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 0];
    const MPEG2_L3_KBPS: [u64; 16] = [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160, 0];

    if file.seek(SeekFrom::Start(start_offset)).is_err() {
        return 0;
    }
    let mut scan = vec![0u8; 16 * 1024];
    let n = file.read(&mut scan).unwrap_or(0);
    if n < 4 {
        return 0;
    }
    for i in 0..n - 3 {
        if scan[i] == 0xFF && (scan[i + 1] & 0xE0) == 0xE0 {
            let ver = (scan[i + 1] >> 3) & 0x03;
            let layer = (scan[i + 1] >> 1) & 0x03;
            let br_idx = ((scan[i + 2] >> 4) & 0x0F) as usize;
            let sr_idx = (scan[i + 2] >> 2) & 0x03;
            if ver == 1 || layer != 1 || sr_idx == 3 {
                continue;
            }
            let kbps = if ver == 3 {
                MPEG1_L3_KBPS[br_idx]
            } else {
                MPEG2_L3_KBPS[br_idx]
            };
            if kbps > 0 {
                let audio_bytes = file_len.saturating_sub(start_offset + i as u64);
                return audio_bytes.saturating_mul(8) / (kbps * 1000);
            }
        }
    }
    0
}

pub fn extract_local_audio_metadata(path: &std::path::Path) -> LocalAudioMeta {
    use std::io::BufReader;

    let mut meta = LocalAudioMeta::default();
    let Ok(mut file) = std::fs::File::open(path) else {
        return meta;
    };
    let file_len = file.metadata().map(|m| m.len()).unwrap_or(0);
    let ext = path
        .extension()
        .and_then(|e| e.to_str())
        .map(|s| s.to_ascii_lowercase())
        .unwrap_or_default();

    let id3_end = parse_id3v2_from_file(&mut file, &mut meta);
    if ext == "flac" {
        parse_flac_from_file(&mut file, &mut meta);
    } else if ext == "wav" {
        parse_wav_from_file(&mut file, &mut meta);
    } else if matches!(ext.as_str(), "m4a" | "mp4" | "aac") {
        parse_mp4_from_file(&mut file, file_len, &mut meta);
    }

    if meta.duration_secs == 0 {
        if let Ok(f_dec) = std::fs::File::open(path) {
            let decoded = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
                rodio::Decoder::new(BufReader::new(f_dec))
                    .ok()
                    .and_then(|d| rodio::Source::total_duration(&d))
                    .map(|d| d.as_secs())
                    .unwrap_or(0)
            }))
            .unwrap_or(0);
            if decoded > 0 {
                meta.duration_secs = decoded;
            }
        }
    }

    if meta.duration_secs == 0 && ext == "mp3" {
        meta.duration_secs = estimate_mp3_duration_from_file(&mut file, id3_end, file_len);
    }

    meta
}

pub fn scan_local_audio_dir(dir: &std::path::Path) -> Vec<Track> {
    let mut tracks = Vec::new();
    collect_audio_files(dir, 0, &mut tracks);
    tracks
}

fn collect_audio_files(dir: &std::path::Path, depth: usize, out: &mut Vec<Track>) {
    if depth > 4 || out.len() >= 300 {
        return;
    }
    let Ok(entries) = std::fs::read_dir(dir) else {
        return;
    };
    for entry in entries.flatten() {
        if out.len() >= 300 {
            break;
        }
        let path = entry.path();
        if path.is_dir() {
            collect_audio_files(&path, depth + 1, out);
            continue;
        }
        let ext = path
            .extension()
            .and_then(|e| e.to_str())
            .map(|s| s.to_ascii_lowercase())
            .unwrap_or_default();
        if !matches!(
            ext.as_str(),
            "mp3" | "flac" | "wav" | "ogg" | "m4a" | "aac" | "opus" | "webm"
        ) {
            continue;
        }
        let stem = path
            .file_stem()
            .and_then(|s| s.to_str())
            .unwrap_or("Unknown Track")
            .to_string();
        let (fallback_artist, fallback_title) = stem
            .split_once(" - ")
            .map(|(a, t)| (a.trim().to_string(), t.trim().to_string()))
            .unwrap_or_else(|| ("Local Artist".to_string(), stem));
        let meta = extract_local_audio_metadata(&path);
        let title = meta.title.unwrap_or(fallback_title);
        let artist = meta.artist.unwrap_or(fallback_artist);
        let album = meta
            .album
            .filter(|a| !a.eq_ignore_ascii_case("Unknown Album"))
            .unwrap_or_else(|| "Spytify Library".to_string());
        let path_str = path.to_string_lossy().to_string();
        let size = entry.metadata().map(|m| m.len()).ok();
        let mut cover_art = meta.cover_art;
        if cover_art.is_none() {
            let parent_opt = path.parent();
            let mut cover_candidates = vec![
                path.with_extension("jpg"),
                path.with_extension("jpeg"),
                path.with_extension("png"),
            ];
            if let Some(parent) = parent_opt {
                cover_candidates.push(parent.join("cover.jpg"));
                cover_candidates.push(parent.join("cover.png"));
                cover_candidates.push(parent.join("folder.jpg"));
            }
            for cov_path in cover_candidates {
                if cov_path.is_file() {
                    if let Ok(bytes) = std::fs::read(&cov_path) {
                        if !bytes.is_empty() && bytes.len() <= 3 * 1024 * 1024 {
                            let is_png = cov_path
                                .extension()
                                .and_then(|e| e.to_str())
                                .map(|e| e.eq_ignore_ascii_case("png"))
                                .unwrap_or(false);
                            let mime = if is_png { "image/png" } else { "image/jpeg" };
                            cover_art = Some(format!("data:{};base64,{}", mime, BASE64.encode(&bytes)));
                            break;
                        }
                    }
                }
            }
        }
        out.push(Track {
            id: crate::offline_dl::stable_local_track_id(&path_str),
            title,
            artist,
            album,
            duration_secs: meta.duration_secs,
            path_or_url: path_str,
            cover_art,
            source: TrackSource::Local,
            file_size_bytes: size,
        });
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_and_sorts_lrc_lines() {
        let raw = "[00:15.50] Second line\n[ti:Song]\n[00:04.25] First line\n";
        let lines = parse_lrc(raw);
        assert_eq!(lines.len(), 2);
        assert_eq!(lines[0].text, "First line");
        assert!((lines[0].time_secs - 4.25).abs() < 0.01);
        assert_eq!(lines[1].text, "Second line");
        assert!((lines[1].time_secs - 15.5).abs() < 0.01);
    }

    #[test]
    fn test_interleave_search_tracks() {
        let mk = |id: &str, source: TrackSource| Track {
            id: id.to_string(),
            title: id.to_string(),
            artist: "Art".to_string(),
            album: "Alb".to_string(),
            duration_secs: 180,
            path_or_url: id.to_string(),
            cover_art: None,
            source,
            file_size_bytes: None,
        };
        let yt = vec![
            mk("yt1", TrackSource::YouTube),
            mk("yt2", TrackSource::YouTube),
            mk("yt3", TrackSource::YouTube),
        ];
        let sc = vec![mk("sc1", TrackSource::SoundCloud)];
        let aud = vec![mk("au1", TrackSource::Audius), mk("au2", TrackSource::Audius)];
        let merged = interleave_search_tracks(yt, sc, aud);
        let ids: Vec<&str> = merged.iter().map(|t| t.id.as_str()).collect();
        assert_eq!(ids, vec!["yt1", "yt2", "sc1", "au1", "yt3", "au2"]);
    }

    #[test]
    fn cleans_messy_youtube_titles_for_lyrics() {
        let raw = "NGỌT - LẦN CUỐI (đi XE ĐẠP bên em xót xa người ơi) | CAM CONCERT: NHẠC NGỌT ĐỂ ĐỜI";
        let clean = clean_lyrics_title(raw);
        assert_eq!(clean, "NGỌT - LẦN CUỐI (đi XE ĐẠP bên em xót xa người ơi)");
        let stripped = strip_parens_and_brackets(&clean);
        assert_eq!(stripped, "NGỌT - LẦN CUỐI");
        let split = split_yt_artist_title(&clean).expect("should split Artist - Title");
        assert_eq!(split.0, "NGỌT");
        assert_eq!(split.1, "LẦN CUỐI");
        assert_eq!(clean_lyrics_artist("Sơn Tùng M-TP - Topic"), "Sơn Tùng M-TP");
    }

    #[test]
    fn builds_themed_spy_avatar_svgs() {
        let light = build_spy_avatar_svg("agent", true);
        let dark = build_spy_avatar_svg("agent", false);
        assert!(light.starts_with("data:image/svg+xml;utf8,"));
        assert!(light.contains("%23FBF1F3"));
        assert!(dark.contains("%23151015"));
        assert!(build_spy_avatar_svg("agent007", true).contains("data-spytify-preset='agent'"));
        assert!(build_spy_avatar_svg("hacker", false).contains("data-spytify-preset='pulse'"));
    }

    #[test]
    fn builds_10_band_eq_curve_svg_paths() {
        let flat = [0.0f32; 10];
        let (stroke_flat, fill_flat, pts_flat) = build_eq_curve_svg_paths(&flat, true);
        assert_eq!(pts_flat.len(), 10);
        assert!((pts_flat[0].1 - 58.0).abs() < 0.1);
        assert!(stroke_flat.starts_with("M 28.0 58.0"));
        assert!(fill_flat.ends_with("L 28.0 116 Z"));

        let boosted = [15.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, -15.0];
        let (_s, _f, pts_b) = build_eq_curve_svg_paths(&boosted, true);
        assert!((pts_b[0].1 - 14.0).abs() < 0.1);
        assert!((pts_b[9].1 - 102.0).abs() < 0.1);

        let (_s_off, _f_off, pts_off) = build_eq_curve_svg_paths(&boosted, false);
        assert!((pts_off[0].1 - 58.0).abs() < 0.1);
    }

    #[test]
    fn extracts_id3v2_metadata_and_embedded_cover() {
        let mut frames = Vec::new();
        let push_text_frame = |buf: &mut Vec<u8>, id: &[u8; 4], txt: &str| {
            let payload_len = 1 + txt.len();
            buf.extend_from_slice(id);
            buf.extend_from_slice(&(payload_len as u32).to_be_bytes());
            buf.extend_from_slice(&[0u8; 2]);
            buf.push(3); // UTF-8
            buf.extend_from_slice(txt.as_bytes());
        };
        push_text_frame(&mut frames, b"TIT2", "Outside");
        push_text_frame(&mut frames, b"TPE1", "Calvin Harris");
        push_text_frame(&mut frames, b"TALB", "Motion");
        let mut apic = vec![0u8]; // ISO-8859-1
        apic.extend_from_slice(b"image/png\0");
        apic.push(3); // Cover (front)
        apic.push(0); // Empty description
        apic.extend_from_slice(&[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
        frames.extend_from_slice(b"APIC");
        frames.extend_from_slice(&(apic.len() as u32).to_be_bytes());
        frames.extend_from_slice(&[0u8; 2]);
        frames.extend_from_slice(&apic);

        let sz = frames.len() as u32;
        let syncsafe = [
            ((sz >> 21) & 0x7F) as u8,
            ((sz >> 14) & 0x7F) as u8,
            ((sz >> 7) & 0x7F) as u8,
            (sz & 0x7F) as u8,
        ];
        let mut file_bytes = Vec::new();
        file_bytes.extend_from_slice(b"ID3\x03\x00\x00");
        file_bytes.extend_from_slice(&syncsafe);
        file_bytes.extend_from_slice(&frames);

        let p = std::env::temp_dir().join(format!("spytify_test_id3_{}.mp3", uuid::Uuid::new_v4()));
        std::fs::write(&p, &file_bytes).unwrap();
        let meta = extract_local_audio_metadata(&p);
        let _ = std::fs::remove_file(&p);

        assert_eq!(meta.title.as_deref(), Some("Outside"));
        assert_eq!(meta.artist.as_deref(), Some("Calvin Harris"));
        assert_eq!(meta.album.as_deref(), Some("Motion"));
        assert!(meta.cover_art.as_deref().unwrap_or("").starts_with("data:image/png;base64,"));
    }

    #[test]
    fn extracts_flac_streaminfo_duration_and_vorbis_comments() {
        let mut streaminfo = vec![0u8; 34];
        // Sample rate = 44100 Hz (0x0AC44), total samples = 44100 * 185 = 8158500 (0x7C7CE4)
        let sr = 44100u32;
        streaminfo[10] = ((sr >> 12) & 0xFF) as u8;
        streaminfo[11] = ((sr >> 4) & 0xFF) as u8;
        streaminfo[12] = ((sr & 0x0F) << 4) as u8;
        let total = 44100u64 * 185;
        let lo32 = (total & 0xFFFF_FFFF) as u32;
        streaminfo[13] = ((total >> 32) & 0x0F) as u8;
        streaminfo[14..18].copy_from_slice(&lo32.to_be_bytes());

        let mut vc = Vec::new();
        vc.extend_from_slice(&0u32.to_le_bytes()); // vendor len
        let comments = ["TITLE=Heat Waves", "ARTIST=Glass Animals", "ALBUM=Dreamland"];
        vc.extend_from_slice(&(comments.len() as u32).to_le_bytes());
        for c in comments {
            vc.extend_from_slice(&(c.len() as u32).to_le_bytes());
            vc.extend_from_slice(c.as_bytes());
        }

        let mut buf = Vec::new();
        buf.extend_from_slice(b"fLaC");
        buf.extend_from_slice(&[0x00, 0x00, 0x00, 34]); // STREAMINFO, not last
        buf.extend_from_slice(&streaminfo);
        let vc_len = vc.len() as u32;
        buf.push(0x84); // is_last = true, block_type = 4 (VORBIS_COMMENT)
        buf.push(((vc_len >> 16) & 0xFF) as u8);
        buf.push(((vc_len >> 8) & 0xFF) as u8);
        buf.push((vc_len & 0xFF) as u8);
        buf.extend_from_slice(&vc);

        let p = std::env::temp_dir().join(format!("spytify_test_flac_{}.flac", uuid::Uuid::new_v4()));
        std::fs::write(&p, &buf).unwrap();
        let meta = extract_local_audio_metadata(&p);
        let _ = std::fs::remove_file(&p);

        assert_eq!(meta.duration_secs, 185);
        assert_eq!(meta.title.as_deref(), Some("Heat Waves"));
        assert_eq!(meta.artist.as_deref(), Some("Glass Animals"));
        assert_eq!(meta.album.as_deref(), Some("Dreamland"));
    }

    #[test]
    fn extracts_mp4_mvhd_duration_and_ilst_tags() {
        let mk_box = |kind: &[u8; 4], payload: &[u8]| -> Vec<u8> {
            let mut b = Vec::with_capacity(8 + payload.len());
            b.extend_from_slice(&((8 + payload.len()) as u32).to_be_bytes());
            b.extend_from_slice(kind);
            b.extend_from_slice(payload);
            b
        };
        let mk_data = |dtype: u32, val: &[u8]| -> Vec<u8> {
            let mut p = Vec::new();
            p.extend_from_slice(&dtype.to_be_bytes());
            p.extend_from_slice(&[0u8; 4]);
            p.extend_from_slice(val);
            mk_box(b"data", &p)
        };

        let mut mvhd_body = vec![0u8; 20];
        mvhd_body[12..16].copy_from_slice(&1000u32.to_be_bytes()); // timescale
        mvhd_body[16..20].copy_from_slice(&210_000u32.to_be_bytes()); // 210s
        let mvhd = mk_box(b"mvhd", &mvhd_body);

        let mut ilst_body = Vec::new();
        ilst_body.extend_from_slice(&mk_box(b"\xa9nam", &mk_data(1, b"Luxury")));
        ilst_body.extend_from_slice(&mk_box(b"\xa9ART", &mk_data(1, b"Azealia Banks")));
        ilst_body.extend_from_slice(&mk_box(b"\xa9alb", &mk_data(1, b"Broke with Expensive Taste")));
        let ilst = mk_box(b"ilst", &ilst_body);

        let mut meta_body = vec![0u8; 4]; // version + flags
        meta_body.extend_from_slice(&ilst);
        let meta_box = mk_box(b"meta", &meta_body);
        let udta = mk_box(b"udta", &meta_box);

        let mut moov_body = Vec::new();
        moov_body.extend_from_slice(&mvhd);
        moov_body.extend_from_slice(&udta);
        let moov = mk_box(b"moov", &moov_body);

        let ftyp = mk_box(b"ftyp", b"M4A \x00\x00\x00\x00M4A ");
        let mut full = Vec::new();
        full.extend_from_slice(&ftyp);
        full.extend_from_slice(&moov);

        let p = std::env::temp_dir().join(format!("spytify_test_mp4_{}.m4a", uuid::Uuid::new_v4()));
        std::fs::write(&p, &full).unwrap();
        let meta = extract_local_audio_metadata(&p);
        let _ = std::fs::remove_file(&p);

        assert_eq!(meta.duration_secs, 210);
        assert_eq!(meta.title.as_deref(), Some("Luxury"));
        assert_eq!(meta.artist.as_deref(), Some("Azealia Banks"));
        assert_eq!(meta.album.as_deref(), Some("Broke with Expensive Taste"));
    }
}

pub fn default_featured_tracks() -> Vec<Track> {
    vec![
        Track {
            id: "yt_sVx1mJDeUj8".to_string(),
            title: "After Dark".to_string(),
            artist: "Mr.Kitty".to_string(),
            album: "Synthwave Showcase".to_string(),
            duration_secs: 259,
            path_or_url: "sVx1mJDeUj8".to_string(),
            cover_art: Some("https://i.ytimg.com/vi/sVx1mJDeUj8/hqdefault.jpg".to_string()),
            source: TrackSource::YouTube,
            file_size_bytes: None,
        },
        Track {
            id: "yt_MV_3Dpw-BRY".to_string(),
            title: "Nightcall".to_string(),
            artist: "Kavinsky".to_string(),
            album: "OutRun".to_string(),
            duration_secs: 256,
            path_or_url: "MV_3Dpw-BRY".to_string(),
            cover_art: Some("https://i.ytimg.com/vi/MV_3Dpw-BRY/hqdefault.jpg".to_string()),
            source: TrackSource::YouTube,
            file_size_bytes: None,
        },
        Track {
            id: "yt_8GW6sLrK40k".to_string(),
            title: "Resonance".to_string(),
            artist: "HOME".to_string(),
            album: "Odyssey".to_string(),
            duration_secs: 212,
            path_or_url: "8GW6sLrK40k".to_string(),
            cover_art: Some("https://i.ytimg.com/vi/8GW6sLrK40k/hqdefault.jpg".to_string()),
            source: TrackSource::YouTube,
            file_size_bytes: None,
        },
        Track {
            id: "yt_4xDzrJKXOOY".to_string(),
            title: "Synthwave Radio 24/7".to_string(),
            artist: "Lofi Girl".to_string(),
            album: "Live Chill Radio".to_string(),
            duration_secs: 0,
            path_or_url: "4xDzrJKXOOY".to_string(),
            cover_art: Some("https://i.ytimg.com/vi/4xDzrJKXOOY/hqdefault.jpg".to_string()),
            source: TrackSource::YouTube,
            file_size_bytes: None,
        },
        Track {
            id: "yt_kPa7bsKwL-c".to_string(),
            title: "Die With A Smile".to_string(),
            artist: "Lady Gaga & Bruno Mars".to_string(),
            album: "Billboard Global".to_string(),
            duration_secs: 252,
            path_or_url: "kPa7bsKwL-c".to_string(),
            cover_art: Some("https://i.ytimg.com/vi/kPa7bsKwL-c/hqdefault.jpg".to_string()),
            source: TrackSource::YouTube,
            file_size_bytes: None,
        },
        Track {
            id: "yt_ekr2nIex040".to_string(),
            title: "APT.".to_string(),
            artist: "ROSÉ & Bruno Mars".to_string(),
            album: "Asia Viral".to_string(),
            duration_secs: 170,
            path_or_url: "ekr2nIex040".to_string(),
            cover_art: Some("https://i.ytimg.com/vi/ekr2nIex040/hqdefault.jpg".to_string()),
            source: TrackSource::YouTube,
            file_size_bytes: None,
        },
        Track {
            id: "yt_jfKfPfyJRdk".to_string(),
            title: "Lofi Hip Hop Radio 24/7".to_string(),
            artist: "Lofi Girl".to_string(),
            album: "Deep Focus".to_string(),
            duration_secs: 0,
            path_or_url: "jfKfPfyJRdk".to_string(),
            cover_art: Some("https://i.ytimg.com/vi/jfKfPfyJRdk/hqdefault.jpg".to_string()),
            source: TrackSource::YouTube,
            file_size_bytes: None,
        },
        Track {
            id: "yt_bJQp5G9wG1E".to_string(),
            title: "Đừng Làm Trái Tim Anh Đau".to_string(),
            artist: "Sơn Tùng M-TP".to_string(),
            album: "V-Pop Hits".to_string(),
            duration_secs: 279,
            path_or_url: "bJQp5G9wG1E".to_string(),
            cover_art: Some("https://i.ytimg.com/vi/bJQp5G9wG1E/hqdefault.jpg".to_string()),
            source: TrackSource::YouTube,
            file_size_bytes: None,
        },
        Track {
            id: "yt_o4JHOGFnl18".to_string(),
            title: "Phonk Drift Mix 24/7".to_string(),
            artist: "NeonSamurai".to_string(),
            album: "Phonk Showcase".to_string(),
            duration_secs: 0,
            path_or_url: "o4JHOGFnl18".to_string(),
            cover_art: Some("https://i.ytimg.com/vi/o4JHOGFnl18/hqdefault.jpg".to_string()),
            source: TrackSource::YouTube,
            file_size_bytes: None,
        },
        Track {
            id: "yt_5yx6BWlEVcY".to_string(),
            title: "ChillSynth FM 24/7".to_string(),
            artist: "Nightride FM".to_string(),
            album: "Retro Synth".to_string(),
            duration_secs: 0,
            path_or_url: "5yx6BWlEVcY".to_string(),
            cover_art: Some("https://i.ytimg.com/vi/5yx6BWlEVcY/hqdefault.jpg".to_string()),
            source: TrackSource::YouTube,
            file_size_bytes: None,
        },
        Track {
            id: "yt_V9PVRfjEBTI".to_string(),
            title: "BIRDS OF A FEATHER".to_string(),
            artist: "Billie Eilish".to_string(),
            album: "HIT ME HARD AND SOFT".to_string(),
            duration_secs: 210,
            path_or_url: "V9PVRfjEBTI".to_string(),
            cover_art: Some("https://i.ytimg.com/vi/V9PVRfjEBTI/hqdefault.jpg".to_string()),
            source: TrackSource::YouTube,
            file_size_bytes: None,
        },
        Track {
            id: "yt_eVli-tstM5E".to_string(),
            title: "Espresso".to_string(),
            artist: "Sabrina Carpenter".to_string(),
            album: "Short n' Sweet".to_string(),
            duration_secs: 175,
            path_or_url: "eVli-tstM5E".to_string(),
            cover_art: Some("https://i.ytimg.com/vi/eVli-tstM5E/hqdefault.jpg".to_string()),
            source: TrackSource::YouTube,
            file_size_bytes: None,
        },
        Track {
            id: "yt_ZRtdQ5d-ns4".to_string(),
            title: "Idol".to_string(),
            artist: "YOASOBI".to_string(),
            album: "J-Pop All-Kill".to_string(),
            duration_secs: 213,
            path_or_url: "ZRtdQ5d-ns4".to_string(),
            cover_art: Some("https://i.ytimg.com/vi/ZRtdQ5d-ns4/hqdefault.jpg".to_string()),
            source: TrackSource::YouTube,
            file_size_bytes: None,
        },
        Track {
            id: "yt_mky64VkgkME".to_string(),
            title: "Memory Reboot".to_string(),
            artist: "VØJ & Narvent".to_string(),
            album: "Midnight Drive".to_string(),
            duration_secs: 209,
            path_or_url: "mky64VkgkME".to_string(),
            cover_art: Some("https://i.ytimg.com/vi/mky64VkgkME/hqdefault.jpg".to_string()),
            source: TrackSource::YouTube,
            file_size_bytes: None,
        },
        Track {
            id: "yt_60ItHLz5WEA".to_string(),
            title: "Faded".to_string(),
            artist: "Alan Walker".to_string(),
            album: "EDM Festival".to_string(),
            duration_secs: 212,
            path_or_url: "60ItHLz5WEA".to_string(),
            cover_art: Some("https://i.ytimg.com/vi/60ItHLz5WEA/hqdefault.jpg".to_string()),
            source: TrackSource::YouTube,
            file_size_bytes: None,
        },
    ]
}
