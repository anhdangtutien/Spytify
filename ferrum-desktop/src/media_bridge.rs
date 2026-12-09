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
        prev.connect(audioCtx.destination);
      } catch (_) {
        eqSource = null;
        eqFilters = [];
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
        if (eqGains.some(function (g) { return Math.abs(g) > 0.05; })) {
          ensureEqGraph();
        }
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

  window.addEventListener('keydown', function (e) {
    if (!e || e.isComposing) return;
    var el = document.activeElement;
    var tag = el && el.tagName ? el.tagName.toUpperCase() : '';
    var isEditable = tag === 'INPUT' || tag === 'TEXTAREA' || tag === 'SELECT' || (el && el.isContentEditable);
    var k = String(e.key || '');
    var kl = k.toLowerCase();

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

pub const SPY_PRESET_AVATARS: &[(&str, &str, &str)] = &[
    (
        "agent007",
        "Cyber Agent 007",
        "data:image/svg+xml;utf8,<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 64 64'><rect width='64' height='64' rx='18' fill='%23101018'/><circle cx='32' cy='25' r='12' fill='%23ff2a55'/><path d='M14 54c3-11 12-16 18-16s15 5 18 16' fill='%23ff2a55' opacity='0.85'/><rect x='20' y='21' width='24' height='6' rx='3' fill='%23050508'/></svg>",
    ),
    (
        "hacker",
        "Cyber Hacker",
        "data:image/svg+xml;utf8,<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 64 64'><rect width='64' height='64' rx='18' fill='%2308161a'/><polygon points='32,10 52,22 52,42 32,54 12,42 12,22' fill='none' stroke='%2300E5FF' stroke-width='3'/><circle cx='32' cy='32' r='9' fill='%2300E5FF'/><circle cx='32' cy='32' r='4' fill='%2308161a'/></svg>",
    ),
    (
        "golden",
        "Golden Eye",
        "data:image/svg+xml;utf8,<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 64 64'><rect width='64' height='64' rx='18' fill='%23191408'/><circle cx='32' cy='32' r='20' fill='none' stroke='%23FFE600' stroke-width='3'/><circle cx='32' cy='32' r='10' fill='%23FFE600'/><line x1='32' y1='8' x2='32' y2='20' stroke='%23FFE600' stroke-width='2.5'/><line x1='32' y1='44' x2='32' y2='56' stroke='%23FFE600' stroke-width='2.5'/></svg>",
    ),
    (
        "shadow",
        "Phantom Shadow",
        "data:image/svg+xml;utf8,<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 64 64'><rect width='64' height='64' rx='18' fill='%23140e1f'/><path d='M32 11c11 0 18 8 18 19v17l-6-4-6 4-6-4-6 4-6-4-6 4V30c0-11 7-19 18-19z' fill='%23A855F7'/><circle cx='25' cy='30' r='3' fill='%23fff'/><circle cx='39' cy='30' r='3' fill='%23fff'/></svg>",
    ),
    (
        "dj",
        "Covert DJ",
        "data:image/svg+xml;utf8,<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 64 64'><rect width='64' height='64' rx='18' fill='%23071812'/><path d='M16 36v-6a16 16 0 0 1 32 0v6' fill='none' stroke='%2310B981' stroke-width='4'/><rect x='12' y='33' width='8' height='14' rx='4' fill='%2310B981'/><rect x='44' y='33' width='8' height='14' rx='4' fill='%2310B981'/><circle cx='32' cy='38' r='6' fill='%2310B981' opacity='0.7'/></svg>",
    ),
    (
        "viper",
        "Viper Spec-Ops",
        "data:image/svg+xml;utf8,<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 64 64'><rect width='64' height='64' rx='18' fill='%231c0f08'/><polygon points='32,12 52,50 32,41 12,50' fill='%23FF6B00'/><polygon points='32,20 42,41 32,36 22,41' fill='%231c0f08'/></svg>",
    ),
];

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
        let (artist, title) = stem
            .split_once(" - ")
            .map(|(a, t)| (a.trim().to_string(), t.trim().to_string()))
            .unwrap_or_else(|| ("Local Audio".to_string(), stem));
        let path_str = path.to_string_lossy().to_string();
        let size = entry.metadata().map(|m| m.len()).ok();
        let mut cover_art = None;
        let parent_opt = path.parent();
        let mut cover_candidates = vec![path.with_extension("jpg"), path.with_extension("png")];
        if let Some(parent) = parent_opt {
            cover_candidates.push(parent.join("cover.jpg"));
            cover_candidates.push(parent.join("cover.png"));
        }
        for cov_path in cover_candidates {
            if cov_path.is_file() {
                if let Ok(bytes) = std::fs::read(&cov_path) {
                    if !bytes.is_empty() && bytes.len() <= 2 * 1024 * 1024 {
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
        out.push(Track {
            id: crate::offline_dl::stable_local_track_id(&path_str),
            title,
            artist,
            album: "Nhạc máy tính".to_string(),
            duration_secs: 0,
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
