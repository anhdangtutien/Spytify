import { describe, expect, it } from 'vitest';
import {
  DEFAULT_MIC_SENSITIVITY,
  buildMicConstraints,
  buildScreenShareVideoConstraints,
  clampMicSensitivity,
  computeMicLevelFromTimeDomain,
  evaluateNoiseGate,
} from './voiceAudioSettings';
import communityViewSource from '../components/CommunityView.tsx?raw';
import livekitSource from '../services/livekit.ts?raw';

describe('voiceAudioSettings', () => {
  it('computes calibrated 0..100 levels from time-domain audio frames', () => {
    const silence = new Uint8Array(128).fill(128);
    expect(computeMicLevelFromTimeDomain(silence)).toBe(0);

    // Subtle background hum (~2/128 amplitude) stays below default threshold (14)
    const quiet = new Uint8Array(128);
    for (let i = 0; i < quiet.length; i++) {
      quiet[i] = i % 2 === 0 ? 130 : 126;
    }
    expect(computeMicLevelFromTimeDomain(quiet)).toBeLessThan(DEFAULT_MIC_SENSITIVITY);

    // Normal speech (~25/128 amplitude) comfortably exceeds gate threshold
    const speech = new Uint8Array(128);
    for (let i = 0; i < speech.length; i++) {
      speech[i] = i % 2 === 0 ? 153 : 103;
    }
    const speechLevel = computeMicLevelFromTimeDomain(speech);
    expect(speechLevel).toBeGreaterThanOrEqual(20);
    expect(speechLevel).toBeLessThanOrEqual(70);

    // Full-scale square wave saturates at 100
    const peak = new Uint8Array(128);
    for (let i = 0; i < peak.length; i++) {
      peak[i] = i % 2 === 0 ? 255 : 0;
    }
    expect(computeMicLevelFromTimeDomain(peak)).toBe(100);
  });

  it('clamps mic sensitivity cleanly to 0..50', () => {
    expect(clampMicSensitivity(-10)).toBe(0);
    expect(clampMicSensitivity(0)).toBe(0);
    expect(clampMicSensitivity(23.6)).toBe(24);
    expect(clampMicSensitivity(99)).toBe(50);
    expect(clampMicSensitivity(Number.NaN)).toBe(DEFAULT_MIC_SENSITIVITY);
  });

  it('evaluates noise gate with mute override, threshold 0 open mode, hysteresis, and hold', () => {
    // Muted always closes gate immediately even at peak level
    expect(
      evaluateNoiseGate({
        level: 95,
        threshold: 14,
        isMuted: true,
        nowMs: 1000,
        lastOpenAtMs: 900,
        isCurrentlyOpen: true,
      })
    ).toEqual({ isOpen: false, lastOpenAtMs: 900, targetGain: 0 });

    // Threshold 0 keeps gate open (noise gate disabled)
    expect(
      evaluateNoiseGate({
        level: 0,
        threshold: 0,
        isMuted: false,
        nowMs: 1000,
        lastOpenAtMs: 0,
        isCurrentlyOpen: false,
      })
    ).toEqual({ isOpen: true, lastOpenAtMs: 1000, targetGain: 1 });

    // Opens when level reaches threshold
    expect(
      evaluateNoiseGate({
        level: 20,
        threshold: 20,
        isMuted: false,
        nowMs: 1000,
        lastOpenAtMs: 0,
        isCurrentlyOpen: false,
      })
    ).toEqual({ isOpen: true, lastOpenAtMs: 1000, targetGain: 1 });

    // Holds open during short speech pauses within hold window (280ms)
    expect(
      evaluateNoiseGate({
        level: 4,
        threshold: 20,
        isMuted: false,
        nowMs: 1200,
        lastOpenAtMs: 1000,
        isCurrentlyOpen: true,
      })
    ).toEqual({ isOpen: true, lastOpenAtMs: 1000, targetGain: 1 });

    // Stays open with hysteresis right below threshold even after hold window
    expect(
      evaluateNoiseGate({
        level: 18,
        threshold: 20,
        isMuted: false,
        nowMs: 1500,
        lastOpenAtMs: 1000,
        isCurrentlyOpen: true,
      })
    ).toEqual({ isOpen: true, lastOpenAtMs: 1000, targetGain: 1 });

    // Closes cleanly once quiet past hold window
    expect(
      evaluateNoiseGate({
        level: 5,
        threshold: 20,
        isMuted: false,
        nowMs: 1500,
        lastOpenAtMs: 1000,
        isCurrentlyOpen: true,
      })
    ).toEqual({ isOpen: false, lastOpenAtMs: 1000, targetGain: 0 });
  });

  it('builds mic and screen share constraints consistently', () => {
    expect(
      buildMicConstraints({ deviceId: '  mic-usb-1  ', noiseSuppression: false, echoCancellation: true })
    ).toEqual({
      noiseSuppression: false,
      echoCancellation: true,
      autoGainControl: true,
      deviceId: { exact: 'mic-usb-1' },
    });

    expect(
      buildMicConstraints({ deviceId: '', noiseSuppression: true, echoCancellation: false })
    ).toEqual({
      noiseSuppression: true,
      echoCancellation: false,
      autoGainControl: true,
    });

    expect(
      buildScreenShareVideoConstraints({ resolution: '720p', fps: 30, surface: 'window' })
    ).toEqual({
      frameRate: { ideal: 30, max: 30 },
      width: { ideal: 1280, max: 1280 },
      height: { ideal: 720, max: 720 },
      displaySurface: 'window',
    });

    expect(
      buildScreenShareVideoConstraints({ resolution: '1080p', fps: 60 })
    ).toEqual({
      frameRate: { ideal: 60, max: 60 },
      width: { ideal: 1920, max: 1920 },
      height: { ideal: 1080, max: 1080 },
    });
  });

  it('wires live noise gate, noise/echo toggles, micTrack publishing, and output reset cleanly', () => {
    expect(communityViewSource).toContain('noiseGateGainRef.current.gain.setTargetAtTime');
    expect(communityViewSource).toContain('threshold: micSensitivityRef.current');
    expect(communityViewSource).toContain('isMuted: isMutedRef.current');
    expect(communityViewSource).not.toContain('avg > micSensitivity');
    expect(communityViewSource).toContain('handleNoiseSuppressionChange(e.target.checked)');
    expect(communityViewSource).toContain('handleEchoCancellationChange(e.target.checked)');
    expect(communityViewSource).toContain('micTrack: resolvedOutboundStream.getAudioTracks()[0] || null');
    expect(communityViewSource).toContain("handleSelectAudioOutput('');");
    expect(communityViewSource).toContain('min="0"');

    expect(livekitSource).toContain('setLocalMicTrack(');
    expect(livekitSource).toContain('setAudioInputConstraints(');
    expect(livekitSource).not.toContain('if (!this.audioOutputDeviceId) return;');
  });
});
