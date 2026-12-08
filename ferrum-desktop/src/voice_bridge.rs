pub const VOICE_JS: &str = r#"
(function () {
  if (window.__spytifyVoice) return;

  var state = {
    connected: false,
    connecting: false,
    roomName: '',
    muted: false,
    deafened: false,
    speakers: [],
    participants: [],
    screenSharing: false,
    screenShareFps: 60,
    hasScreenVideo: false,
    remoteScreenName: '',
    error: ''
  };

  var room = null;
  var audioEls = new Map();
  var videoEls = new Map();
  var screenStageEl = null;
  var screenHeaderTitle = null;
  var screenBodyEl = null;
  var sdkPromise = null;
  var ringCtx = null;
  var ringTimer = null;

  function loadSdk() {
    if (window.LivekitClient && window.LivekitClient.Room) {
      return Promise.resolve(window.LivekitClient);
    }
    if (sdkPromise) return sdkPromise;
    sdkPromise = new Promise(function (resolve, reject) {
      var urls = [
        'https://cdn.jsdelivr.net/npm/livekit-client@2/dist/livekit-client.umd.min.js',
        'https://unpkg.com/livekit-client@2/dist/livekit-client.umd.min.js'
      ];
      var idx = 0;
      function tryNext() {
        if (window.LivekitClient && window.LivekitClient.Room) {
          resolve(window.LivekitClient);
          return;
        }
        if (idx >= urls.length) {
          sdkPromise = null;
          reject(new Error('Không tải được SDK thoại'));
          return;
        }
        var s = document.createElement('script');
        s.src = urls[idx++];
        s.async = true;
        s.onload = function () {
          if (window.LivekitClient && window.LivekitClient.Room) {
            resolve(window.LivekitClient);
          } else {
            tryNext();
          }
        };
        s.onerror = function () {
          tryNext();
        };
        (document.head || document.documentElement).appendChild(s);
      }
      tryNext();
    });
    return sdkPromise;
  }

  function ensureRingCtx() {
    if (!ringCtx) {
      var AC = window.AudioContext || window.webkitAudioContext;
      if (AC) ringCtx = new AC();
    }
    if (ringCtx && ringCtx.state === 'suspended') {
      try { ringCtx.resume(); } catch (_) {}
    }
    return ringCtx;
  }

  function playTone(freq, durSec, gainVal, delaySec) {
    try {
      var ctx = ensureRingCtx();
      if (!ctx) return;
      var t0 = ctx.currentTime + (delaySec || 0);
      var osc = ctx.createOscillator();
      var g = ctx.createGain();
      osc.type = 'sine';
      osc.frequency.setValueAtTime(freq, t0);
      g.gain.setValueAtTime(0.001, t0);
      g.gain.exponentialRampToValueAtTime(gainVal || 0.08, t0 + 0.02);
      g.gain.exponentialRampToValueAtTime(0.0001, t0 + durSec);
      osc.connect(g);
      g.connect(ctx.destination);
      osc.start(t0);
      osc.stop(t0 + durSec + 0.02);
    } catch (_) {}
  }

  function ensureScreenStage() {
    if (screenStageEl && document.body && document.body.contains(screenStageEl)) {
      return screenStageEl;
    }
    var box = document.createElement('div');
    box.id = 'spytify-screen-stage';
    box.style.cssText = 'position:fixed;right:20px;bottom:96px;width:440px;max-width:calc(100vw - 40px);background:#0c0c12;border:1px solid rgba(255,255,255,0.16);border-radius:14px;box-shadow:0 24px 60px rgba(0,0,0,0.8);overflow:hidden;z-index:210;display:none;flex-direction:column;';

    var head = document.createElement('div');
    head.style.cssText = 'display:flex;align-items:center;justify-content:space-between;padding:8px 12px;background:rgba(255,255,255,0.04);border-bottom:1px solid rgba(255,255,255,0.08);font-size:11.5px;font-weight:700;color:#fff;';

    var title = document.createElement('span');
    title.textContent = 'LIVE SCREEN SHARE';
    screenHeaderTitle = title;

    var closeBtn = document.createElement('button');
    closeBtn.textContent = '✕';
    closeBtn.style.cssText = 'background:transparent;border:none;color:#a1a1aa;cursor:pointer;font-size:13px;padding:2px 6px;';
    closeBtn.onclick = function () {
      box.style.display = 'none';
    };

    head.appendChild(title);
    head.appendChild(closeBtn);

    var body = document.createElement('div');
    body.style.cssText = 'width:100%;aspect-ratio:16/9;background:#050508;display:flex;align-items:center;justify-content:center;overflow:hidden;';
    screenBodyEl = body;

    box.appendChild(head);
    box.appendChild(body);
    (document.body || document.documentElement).appendChild(box);
    screenStageEl = box;
    return box;
  }

  function clearAllVideo() {
    videoEls.forEach(function (el) {
      try {
        el.srcObject = null;
        el.remove();
      } catch (_) {}
    });
    videoEls.clear();
    if (screenStageEl) {
      screenStageEl.style.display = 'none';
    }
    state.hasScreenVideo = false;
    state.remoteScreenName = '';
  }

  function clearAllAudio() {
    audioEls.forEach(function (set) {
      set.forEach(function (el) {
        try {
          el.pause();
          el.srcObject = null;
          el.remove();
        } catch (_) {}
      });
    });
    audioEls.clear();
  }

  function refreshParticipants() {
    if (!room || !room.remoteParticipants) {
      state.participants = [];
      return;
    }
    var list = [];
    room.remoteParticipants.forEach(function (p) {
      list.push({
        id: String(p.identity || ''),
        name: String(p.name || p.identity || 'Operative')
      });
    });
    state.participants = list;
  }

  function applyDeafenToEls() {
    audioEls.forEach(function (set) {
      set.forEach(function (el) {
        try { el.muted = !!state.deafened; } catch (_) {}
      });
    });
  }

  function cleanupRoom(playLeaveTone) {
    if (room) {
      try { room.disconnect(); } catch (_) {}
      room = null;
    }
    clearAllAudio();
    clearAllVideo();
    state.connected = false;
    state.connecting = false;
    state.roomName = '';
    state.speakers = [];
    state.participants = [];
    state.screenSharing = false;
    if (playLeaveTone) {
      playTone(392, 0.14, 0.06, 0);
    }
  }

  window.__spytifyVoice = {
    join: function (wsUrl, token, roomName, micEnabled) {
      cleanupRoom(false);
      state.connecting = true;
      state.roomName = String(roomName || '');
      state.muted = micEnabled === false;
      state.error = '';

      return loadSdk()
        .then(function (LK) {
          var r = new LK.Room({
            adaptiveStream: true,
            dynacast: true,
            audioCaptureDefaults: {
              autoGainControl: true,
              echoCancellation: true,
              noiseSuppression: true
            }
          });
          var E = LK.RoomEvent;
          var TK = LK.Track;

          r.on(E.TrackSubscribed, function (track, _pub, participant) {
            if (!track) return;
            var isVideo = (TK && track.kind === TK.Kind.Video) || track.kind === 'video';
            if (isVideo) {
              try {
                var stage = ensureScreenStage();
                var vel = track.attach();
                vel.autoplay = true;
                vel.playsInline = true;
                vel.muted = true;
                vel.style.cssText = 'width:100%;height:100%;object-fit:contain;background:#000;';
                if (screenBodyEl) {
                  screenBodyEl.innerHTML = '';
                  screenBodyEl.appendChild(vel);
                }
                var tid = String(track.sid || Math.random());
                videoEls.set(tid, vel);
                var pname = String((participant && (participant.name || participant.identity)) || 'Thành viên');
                state.remoteScreenName = pname;
                state.hasScreenVideo = true;
                if (screenHeaderTitle) {
                  screenHeaderTitle.textContent = 'LIVE SCREEN • ' + pname;
                }
                stage.style.display = 'flex';
              } catch (_) {}
              return;
            }
            if (TK && track.kind !== TK.Kind.Audio && track.kind !== 'audio') return;
            try {
              var el = track.attach();
              el.autoplay = true;
              el.playsInline = true;
              el.muted = !!state.deafened;
              el.style.display = 'none';
              (document.body || document.documentElement).appendChild(el);
              var pid = String((participant && participant.identity) || '');
              var set = audioEls.get(pid);
              if (!set) {
                set = new Set();
                audioEls.set(pid, set);
              }
              set.add(el);
            } catch (_) {}
          });

          r.on(E.TrackUnsubscribed, function (track, _pub, participant) {
            if (!track) return;
            var isVideo = (TK && track.kind === TK.Kind.Video) || track.kind === 'video';
            if (isVideo) {
              try {
                var detachedV = track.detach() || [];
                detachedV.forEach(function (vel) {
                  try { vel.srcObject = null; vel.remove(); } catch (_) {}
                });
                var tid = String(track.sid || '');
                if (tid) videoEls.delete(tid);
                if (videoEls.size === 0) {
                  clearAllVideo();
                }
              } catch (_) {}
              return;
            }
            try {
              var detached = track.detach() || [];
              var pid = String((participant && participant.identity) || '');
              var set = audioEls.get(pid);
              detached.forEach(function (el) {
                try {
                  el.pause();
                  el.srcObject = null;
                  el.remove();
                } catch (_) {}
                if (set) set.delete(el);
              });
              if (set && set.size === 0) audioEls.delete(pid);
            } catch (_) {}
          });

          r.on(E.ActiveSpeakersChanged, function (speakers) {
            state.speakers = (speakers || []).map(function (p) {
              return String(p.identity || '');
            });
          });

          r.on(E.ParticipantConnected, refreshParticipants);
          r.on(E.ParticipantDisconnected, refreshParticipants);
          r.on(E.Disconnected, function () {
            if (room === r) {
              clearAllAudio();
              clearAllVideo();
              room = null;
              state.connected = false;
              state.connecting = false;
              state.speakers = [];
              state.participants = [];
              state.screenSharing = false;
            }
          });

          room = r;
          return r.connect(wsUrl, token).then(function () {
            if (room !== r) return;
            state.connected = true;
            state.connecting = false;
            refreshParticipants();
            playTone(660, 0.14, 0.06, 0);
            if (!state.muted && !state.deafened && r.localParticipant) {
              r.localParticipant.setMicrophoneEnabled(true).catch(function () {});
            }
          });
        })
        .catch(function (err) {
          state.connecting = false;
          state.connected = false;
          state.error = String((err && err.message) || err || 'Lỗi kết nối thoại');
          cleanupRoom(false);
        });
    },

    leave: function () {
      var wasActive = state.connected || state.connecting;
      cleanupRoom(wasActive);
    },

    setMuted: function (muted) {
      state.muted = !!muted;
      if (room && state.connected && room.localParticipant) {
        var enableMic = !state.muted && !state.deafened;
        room.localParticipant.setMicrophoneEnabled(enableMic).catch(function () {});
      }
    },

    setDeafened: function (deafened) {
      state.deafened = !!deafened;
      if (state.deafened) {
        state.muted = true;
      }
      applyDeafenToEls();
      if (room && state.connected && room.localParticipant) {
        var enableMic = !state.muted && !state.deafened;
        room.localParticipant.setMicrophoneEnabled(enableMic).catch(function () {});
      }
    },

    setScreenShare: function (enabled, fps) {
      var targetFps = fps === 30 ? 30 : 60;
      state.screenShareFps = targetFps;
      if (!room || !state.connected || !room.localParticipant) {
        state.screenSharing = false;
        state.error = 'Vui lòng kết nối phòng thoại trước khi chia sẻ màn hình.';
        return Promise.resolve(false);
      }
      var want = !!enabled;
      if (want && (!navigator.mediaDevices || typeof navigator.mediaDevices.getDisplayMedia !== 'function')) {
        state.screenSharing = false;
        state.error = 'Trình phát WebView hiện chưa hỗ trợ chia sẻ màn hình trực tiếp.';
        return Promise.resolve(false);
      }
      try {
        var opts = want ? {
          audio: true,
          resolution: { width: 1920, height: 1080, frameRate: targetFps }
        } : undefined;
        return room.localParticipant.setScreenShareEnabled(want, opts)
          .then(function () {
            state.screenSharing = want;
            state.error = '';
            return want;
          })
          .catch(function (err) {
            state.screenSharing = false;
            var msg = String((err && err.message) || err || '');
            if (msg && msg.toLowerCase().indexOf('cancel') === -1 && msg.toLowerCase().indexOf('permission') === -1) {
              state.error = 'Không thể chia sẻ màn hình: ' + msg;
            }
            return false;
          });
      } catch (err) {
        state.screenSharing = false;
        state.error = 'Trình phát WebView không hỗ trợ chia sẻ màn hình.';
        return Promise.resolve(false);
      }
    },

    startRingtone: function (kind) {
      this.stopRingtone();
      if (kind === 'join') {
        playTone(660, 0.14, 0.06, 0);
        return;
      }
      if (kind === 'leave') {
        playTone(392, 0.14, 0.06, 0);
        return;
      }
      function burst() {
        if (kind === 'outgoing') {
          playTone(440, 0.35, 0.05, 0);
        } else {
          playTone(587.33, 0.16, 0.08, 0);
          playTone(880, 0.22, 0.08, 0.18);
        }
      }
      burst();
      ringTimer = setInterval(burst, kind === 'outgoing' ? 2500 : 2200);
    },

    stopRingtone: function () {
      if (ringTimer) {
        clearInterval(ringTimer);
        ringTimer = null;
      }
    },

    clearError: function () {
      state.error = '';
    },

    getState: function () {
      return {
        connected: state.connected,
        connecting: state.connecting,
        roomName: state.roomName,
        muted: state.muted,
        deafened: state.deafened,
        speakers: state.speakers.slice(),
        participants: state.participants.slice(),
        screenSharing: state.screenSharing,
        screenShareFps: state.screenShareFps,
        hasScreenVideo: state.hasScreenVideo,
        remoteScreenName: state.remoteScreenName,
        error: state.error
      };
    }
  };
})();
"#;
