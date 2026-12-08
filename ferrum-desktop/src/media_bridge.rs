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
    ("all", "Tất cả Top Hits", "Top Hits 2025 official music"),
    ("cortisol", "Low Cortisol & Chill", "ambient chill calm acoustic"),
    ("working", "Deep Focus & Work", "deep focus instrumental study beats"),
    ("lockin", "Lock In & Grind", "dark synthwave phonk focus"),
    ("gym", "Gym & Workout", "gym workout high energy edm"),
    ("nightdrive", "Late Night Drive", "night drive synthwave outrun"),
    ("usuk", "Billboard Hot 100", "Billboard Hot 100 pop hits"),
    ("kpop_jpop", "J-Pop & K-Pop", "K-Pop J-Pop top hits"),
    ("vpop", "V-Pop Thịnh Hành", "V-Pop Top Hits 2025"),
    ("lofi", "Lo-Fi Chillout", "lofi hip hop chill beats"),
    ("audius", "Audius 320K", "audius_trending"),
];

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

pub async fn fetch_lyrics_native(title: &str, artist: &str) -> Result<Vec<LyricLine>, String> {
    let clean_title = title.trim();
    let clean_artist = artist.trim();
    if clean_title.is_empty() {
        return Err("Thiếu tên bài hát".to_string());
    }
    let client = reqwest::Client::builder()
        .user_agent("Spytify/1.0")
        .timeout(std::time::Duration::from_secs(7))
        .build()
        .map_err(|e| e.to_string())?;
    let resp = client
        .get("https://lrclib.net/api/get")
        .query(&[("track_name", clean_title), ("artist_name", clean_artist)])
        .send()
        .await
        .map_err(|e| format!("Lỗi tải lời bài hát: {e}"))?;

    if !resp.status().is_success() {
        return Err("Chưa tìm thấy lời đồng bộ cho bài hát này.".to_string());
    }

    let val: serde_json::Value = resp.json().await.map_err(|e| e.to_string())?;
    if let Some(synced) = val.get("syncedLyrics").and_then(|v| v.as_str()) {
        let lines = parse_lrc(synced);
        if !lines.is_empty() {
            return Ok(lines);
        }
    }
    if let Some(plain) = val.get("plainLyrics").and_then(|v| v.as_str()) {
        let lines: Vec<LyricLine> = plain
            .lines()
            .map(str::trim)
            .filter(|l| !l.is_empty())
            .enumerate()
            .map(|(i, l)| LyricLine {
                time_secs: (i as f64) * 3.0,
                text: l.to_string(),
            })
            .collect();
        if !lines.is_empty() {
            return Ok(lines);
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
        if !matches!(ext.as_str(), "mp3" | "flac" | "wav" | "ogg" | "m4a") {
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
        out.push(Track {
            id: format!("loc_{}", out.len() + 1),
            title,
            artist,
            album: "Nhạc máy tính".to_string(),
            duration_secs: 0,
            path_or_url: path_str,
            cover_art: None,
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
    ]
}
