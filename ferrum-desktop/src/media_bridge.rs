use crate::models::{Track, TrackSource};

pub const PLAYER_JS: &str = r#"
(function () {
  if (window.__spytifyPlayer) return;

  function ensureDock() {
    var dock = document.getElementById('spytify-media-dock');
    if (!dock) {
      dock = document.createElement('div');
      dock.id = 'spytify-media-dock';
      (document.body || document.documentElement).appendChild(dock);
    }
    return dock;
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
  var ytPlayer = null;
  var ytReady = false;
  var pendingYt = null;
  var ytApiLoading = false;

  var scWidget = null;
  var scApiLoading = false;
  var pendingSc = null;

  var htmlAudio = null;

  function ensureHtmlAudio() {
    if (htmlAudio) return htmlAudio;
    htmlAudio = document.createElement('audio');
    htmlAudio.id = 'spytify-html-audio';
    htmlAudio.crossOrigin = 'anonymous';
    htmlAudio.preload = 'auto';
    htmlAudio.volume = volumePct / 100;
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
      var dock = ensureDock();
      var host = document.getElementById('spytify-yt-host');
      if (!host) {
        host = document.createElement('div');
        host.id = 'spytify-yt-host';
        dock.appendChild(host);
      }
      ytPlayer = new window.YT.Player('spytify-yt-host', {
        height: '180',
        width: '320',
        playerVars: {
          autoplay: 1,
          controls: 0,
          disablekb: 1,
          playsinline: 1,
          origin: window.location.origin
        },
        events: {
          onReady: function () {
            ytReady = true;
            try { ytPlayer.setVolume(volumePct); } catch (_) {}
            if (pendingYt) {
              var id = pendingYt;
              pendingYt = null;
              try {
                ytPlayer.loadVideoById(id);
                ytPlayer.playVideo();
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
        error: state.error
      };
    }
  };
})();
"#;

pub const GENRE_CATEGORIES: &[(&str, &str, &str)] = &[
    ("all", "Thịnh hành 320K", "audius_trending"),
    ("vpop", "V-Pop Thịnh Hành", "V-Pop Hits 2025 official audio"),
    ("usuk", "US-UK Top Hits", "Top Pop Hits official audio"),
    ("kpop", "K-Pop & J-Pop", "K-Pop Hits official audio"),
    ("lofi", "Lo-Fi Chillout", "lofi hip hop chill beats"),
    ("edm", "EDM & Synthwave", "synthwave night drive"),
];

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
    ]
}
