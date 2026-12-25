// Lazy bridge to the LiveKit voice service.
//
// `livekit-client` is a large dependency (~500+ KB) that is only needed once
// the user actually enters Spy Jam voice/video. Importing the service from
// `App.tsx` used to pull it into the initial startup bundle; these helpers keep
// the bundle out of the cold-start path while preserving the same behaviour.
let servicePromise: Promise<typeof import('./livekit')> | null = null;

export const loadLivekitService = (): Promise<typeof import('./livekit')> => {
  if (!servicePromise) {
    servicePromise = import('./livekit').then(module => {
      // Apply the persisted screen-share preference once the service loads, so
      // App no longer needs to import LiveKit eagerly at boot just for this.
      try {
        const saved = localStorage.getItem('spytify_screenshare_fps');
        if (saved === '30' || saved === '60') {
          module.livekitVoice.setPreferredScreenFps(Number(saved) as 30 | 60);
        }
      } catch {}
      return module;
    });
  }
  return servicePromise;
};

export const livekitSetPreferredScreenFps = (fps: 30 | 60) => {
  void loadLivekitService()
    .then(module => module.livekitVoice.setPreferredScreenFps(fps))
    .catch(() => {});
};

export const livekitSetRemoteVideoReceivingEnabled = (enabled: boolean) => {
  void loadLivekitService()
    .then(module => module.livekitVoice.setRemoteVideoReceivingEnabled(enabled))
    .catch(() => {});
};
