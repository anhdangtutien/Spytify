import { describe, expect, it } from 'vitest';
import {
  computeCallRingPulse,
  sampleFrequencyEnergy,
  synthesizeMusicBeat,
} from './callAudioPulse';

describe('callAudioPulse', () => {
  it('samples silent vs active frequency bins accurately', () => {
    expect(sampleFrequencyEnergy([])).toEqual({ energy: 0, bass: 0, active: false });

    const silent = new Uint8Array(48).fill(0);
    silent[0] = 5;
    expect(sampleFrequencyEnergy(silent)).toEqual({ energy: 0, bass: 0, active: false });

    const loud = new Uint8Array(48).fill(80);
    for (let i = 0; i < 8; i++) loud[i] = 180;
    const res = sampleFrequencyEnergy(loud);
    expect(res.active).toBe(true);
    expect(res.bass).toBeCloseTo(1, 5);
    expect(res.energy).toBeGreaterThan(0.5);
    expect(res.energy).toBeLessThanOrEqual(1);
  });

  it('synthesizes bounded 124 BPM music beats with rhythmic peaks', () => {
    const downbeat = synthesizeMusicBeat(0); // kick hits strongly at phase 0
    const offbeat = synthesizeMusicBeat(0.2); // away from kick peak

    expect(downbeat.bass).toBeGreaterThan(offbeat.bass);
    expect(downbeat.energy).toBeGreaterThanOrEqual(0);
    expect(downbeat.energy).toBeLessThanOrEqual(1);
    expect(offbeat.bass).toBeGreaterThanOrEqual(0);
    expect(offbeat.bass).toBeLessThanOrEqual(1);
  });

  it('computes distinct visual pulse states for idle, ringing, music-only, voice-only, and clamped combined', () => {
    const idle = computeCallRingPulse({
      voiceLevel: 0,
      musicEnergy: 0,
      musicBass: 0,
      isSpeaking: false,
      isPlaying: false,
      isRinging: false,
    });
    expect(idle.mode).toBe('idle');
    expect(idle.isActive).toBe(false);
    expect(idle.avatarScale).toBe(1);
    expect(idle.ringOpacity).toBe(0);

    const ringing = computeCallRingPulse({
      voiceLevel: 0,
      musicEnergy: 0,
      musicBass: 0,
      isSpeaking: false,
      isPlaying: false,
      isRinging: true,
    });
    expect(ringing.mode).toBe('ringing');
    expect(ringing.isActive).toBe(false);
    expect(ringing.ringOpacity).toBe(0.38);
    expect(ringing.glowBlurPx).toBe(12);

    const musicOnly = computeCallRingPulse({
      voiceLevel: 0,
      musicEnergy: 0.7,
      musicBass: 0.9,
      isSpeaking: false,
      isPlaying: true,
    });
    expect(musicOnly.mode).toBe('music');
    expect(musicOnly.isActive).toBe(true);
    expect(musicOnly.avatarScale).toBeGreaterThan(1);
    expect(musicOnly.ringScale).toBeGreaterThan(1.05);
    expect(musicOnly.borderWidthPx).toBe(3);

    const voiceOnly = computeCallRingPulse({
      voiceLevel: 0.65,
      musicEnergy: 0.8,
      musicBass: 0.8,
      isSpeaking: true,
      isPlaying: false, // paused music ignored
    });
    expect(voiceOnly.mode).toBe('voice');
    expect(voiceOnly.isActive).toBe(true);
    expect(voiceOnly.borderWidthPx).toBe(3);

    const combinedClamped = computeCallRingPulse({
      voiceLevel: 2.5,
      musicEnergy: 3.0,
      musicBass: 3.0,
      isSpeaking: true,
      isPlaying: true,
    });
    expect(combinedClamped.avatarScale).toBeLessThanOrEqual(1.055);
    expect(combinedClamped.ringScale).toBeLessThanOrEqual(1.21);
    expect(combinedClamped.ringOpacity).toBeLessThanOrEqual(0.95);
    expect(combinedClamped.glowOpacity).toBeLessThanOrEqual(0.88);
  });
});
