import { describe, expect, it } from 'vitest';
import { shortGpuName, type GpuInfo } from './gpuInfo';

const info = (renderer: string, vendor: string | null = null): GpuInfo => ({ webgl: true, renderer, vendor });

describe('shortGpuName', () => {
  it('condenses an ANGLE D3D11 renderer string to the GPU model', () => {
    const long = 'ANGLE (NVIDIA, NVIDIA GeForce RTX 4070 Laptop GPU (0x00002860) Direct3D11 vs_5_0 ps_5_0, D3D11)';
    expect(shortGpuName(info(long))).toBe('NVIDIA GeForce RTX 4070 Laptop GPU');
  });

  it('keeps Apple Metal renderers readable', () => {
    expect(shortGpuName(info('Apple M3 Pro'))).toBe('Apple M3 Pro');
    expect(shortGpuName(info('ANGLE (Apple, ANGLE Metal Renderer: Apple M2, Unspecified Version)'))).toBe(
      'ANGLE Metal Renderer: Apple M2'
    );
  });

  it('falls back to vendor or GPU when no renderer is available', () => {
    expect(shortGpuName({ webgl: false, renderer: null, vendor: 'NVIDIA Corporation' })).toBe('NVIDIA Corporation');
    expect(shortGpuName({ webgl: false, renderer: null, vendor: null })).toBe('GPU');
  });

  it('truncates very long labels', () => {
    const long = 'X'.repeat(80);
    expect(shortGpuName(info(long)).length).toBeLessThanOrEqual(48);
    expect(shortGpuName(info(long)).endsWith('…')).toBe(true);
  });
});