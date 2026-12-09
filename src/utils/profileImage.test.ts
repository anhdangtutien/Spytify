import { describe, expect, it } from 'vitest';
import imageCropModalSource from '../components/ImageCropModal.tsx?raw';
import {
  CHAT_IMAGE_PRESET,
  PROFILE_IMAGE_PRESETS,
  LOCAL_HD_BANNER_MAX_DIMENSION,
  clampCropPan,
  computeContainDimensions,
  computeCoverCropRect,
  computeInteractiveCropRect,
  computeNativeBannerDimensions,
  computeProgressiveSteps,
  estimateDataUrlBytes,
  extractPastedImageFile,
  getImageExtensionFromUrl,
} from './profileImage';
import { shouldUseLocalHdBanner } from './localBannerStore';

describe('profileImage presets & geometry helpers', () => {
  it('defines strict cloud-friendly budgets for avatar and banner', () => {
    expect(PROFILE_IMAGE_PRESETS.avatar.width).toBe(256);
    expect(PROFILE_IMAGE_PRESETS.avatar.height).toBe(256);
    expect(PROFILE_IMAGE_PRESETS.avatar.maxBytes).toBeLessThanOrEqual(50 * 1024);

    expect(PROFILE_IMAGE_PRESETS.banner.width).toBe(960);
    expect(PROFILE_IMAGE_PRESETS.banner.height).toBe(320);
    expect(PROFILE_IMAGE_PRESETS.banner.maxBytes).toBeLessThanOrEqual(100 * 1024);
  });

  it('computes centered cover-crop rects across 4K, ultrawide, square, and portrait inputs', () => {
    // 16:9 4K banner cropped vertically to 3:1 (960x320)
    const crop4k = computeCoverCropRect(3840, 2160, 960, 320);
    expect(crop4k).toEqual({ sx: 0, sy: 440, sw: 3840, sh: 1280 });

    // Ultrawide 32:9 banner cropped horizontally to 3:1
    const cropUltra = computeCoverCropRect(5120, 1440, 960, 320);
    expect(cropUltra).toEqual({ sx: 400, sy: 0, sw: 4320, sh: 1440 });

    // Square image cropped vertically to 3:1 banner
    const cropSquareBanner = computeCoverCropRect(3000, 3000, 960, 320);
    expect(cropSquareBanner).toEqual({ sx: 0, sy: 1000, sw: 3000, sh: 1000 });

    // 4:3 image cropped horizontally to 1:1 avatar
    const cropAvatar = computeCoverCropRect(4000, 3000, 256, 256);
    expect(cropAvatar).toEqual({ sx: 500, sy: 0, sw: 3000, sh: 3000 });
  });

  it('computes progressive halving steps for 8K sources and single step for small sources', () => {
    const steps8k = computeProgressiveSteps(7680, 2560, 960, 320);
    expect(steps8k).toEqual([
      { width: 3840, height: 1280 },
      { width: 1920, height: 640 },
      { width: 960, height: 320 },
    ]);

    const stepsSmall = computeProgressiveSteps(800, 267, 960, 320);
    expect(stepsSmall).toEqual([{ width: 960, height: 320 }]);
  });

  it('accurately estimates decoded bytes from base64 data URLs', () => {
    // 'hello' (5 bytes) -> 'aGVsbG8='
    expect(estimateDataUrlBytes('data:text/plain;base64,aGVsbG8=')).toBe(5);
    // 'hi' (2 bytes) -> 'aGk='
    expect(estimateDataUrlBytes('data:image/webp;base64,aGk=')).toBe(2);
    // 'a' (1 byte) -> 'YQ=='
    expect(estimateDataUrlBytes('data:image/jpeg;base64,YQ==')).toBe(1);
    // 'abc' (3 bytes) -> 'YWJj'
    expect(estimateDataUrlBytes('data:image/webp;base64,YWJj')).toBe(3);
    // Non-data URL returns 0
    expect(estimateDataUrlBytes('https://example.com/banner.webp')).toBe(0);
  });

  it('computes proportional contain dimensions for chat images without upscaling', () => {
    expect(CHAT_IMAGE_PRESET.maxWidth).toBe(1280);
    expect(CHAT_IMAGE_PRESET.maxBytes).toBeLessThanOrEqual(200 * 1024);

    expect(computeContainDimensions(3840, 2160, 1280, 1280)).toEqual({ width: 1280, height: 720 });
    expect(computeContainDimensions(2160, 3840, 1280, 1280)).toEqual({ width: 720, height: 1280 });
    expect(computeContainDimensions(640, 480, 1280, 1280)).toEqual({ width: 640, height: 480 });
  });

  it('resolves image extensions cleanly from data URLs, HTTP URLs, and MIME types', () => {
    expect(getImageExtensionFromUrl('data:image/webp;base64,abc')).toBe('webp');
    expect(getImageExtensionFromUrl('data:image/png;base64,abc')).toBe('png');
    expect(getImageExtensionFromUrl('https://cdn.example.com/photo.webp?v=1')).toBe('webp');
    expect(getImageExtensionFromUrl('https://cdn.example.com/file', 'image/png')).toBe('png');
    expect(getImageExtensionFromUrl('data:image/jpeg;base64,abc')).toBe('jpg');
  });

  it('clamps interactive crop pan and computes source crop rects for zoom & pan', () => {
    // 2000x1000 image in a 260x260 square viewport: baseScale = 260/1000 = 0.26 -> disp 520x260, maxX = 130, maxY = 0
    expect(clampCropPan(0, 0, 2000, 1000, 260, 260, 1)).toEqual({ panX: 0, panY: 0 });
    expect(clampCropPan(9999, 9999, 2000, 1000, 260, 260, 1)).toEqual({ panX: 130, panY: 0 });
    expect(clampCropPan(-9999, -9999, 2000, 1000, 260, 260, 1)).toEqual({ panX: -130, panY: 0 });

    // Center crop at 1x -> 1000x1000 centered at x=500
    expect(computeInteractiveCropRect(2000, 1000, 260, 260, 1, 0, 0)).toEqual({
      sx: 500,
      sy: 0,
      sw: 1000,
      sh: 1000,
    });

    // Pan all the way left/right within clamped edges
    expect(computeInteractiveCropRect(2000, 1000, 260, 260, 1, 9999, 0)).toEqual({
      sx: 0,
      sy: 0,
      sw: 1000,
      sh: 1000,
    });
    expect(computeInteractiveCropRect(2000, 1000, 260, 260, 1, -9999, 0)).toEqual({
      sx: 1000,
      sy: 0,
      sw: 1000,
      sh: 1000,
    });

    // Zoom 2x centered -> 500x500 window at (750, 250)
    expect(computeInteractiveCropRect(2000, 1000, 260, 260, 2, 0, 0)).toEqual({
      sx: 750,
      sy: 250,
      sw: 500,
      sh: 500,
    });
  });

  it('extracts image files from clipboard items or Explorer file list and ignores plain text/non-images', () => {
    const screenshotFile = new File(['png-bytes'], 'screenshot.png', { type: 'image/png' });
    const explorerPng = new File(['png-bytes'], 'cover.PNG', { type: '' });
    const pdfFile = new File(['pdf-bytes'], 'notes.pdf', { type: 'application/pdf' });

    const fromItems = extractPastedImageFile({
      items: [
        { kind: 'string', type: 'text/plain', getAsFile: () => null },
        { kind: 'file', type: 'image/png', getAsFile: () => screenshotFile },
      ] as unknown as DataTransferItemList,
      files: [] as unknown as FileList,
    });
    expect(fromItems).toBe(screenshotFile);

    const fromFilesFallback = extractPastedImageFile({
      items: [] as unknown as DataTransferItemList,
      files: [pdfFile, explorerPng] as unknown as FileList,
    });
    expect(fromFilesFallback).toBe(explorerPng);

    const textOnly = extractPastedImageFile({
      items: [{ kind: 'string', type: 'text/plain', getAsFile: () => null }] as unknown as DataTransferItemList,
      files: [] as unknown as FileList,
    });
    expect(textOnly).toBeNull();

    const nonImageFile = extractPastedImageFile({
      items: [{ kind: 'file', type: 'application/pdf', getAsFile: () => pdfFile }] as unknown as DataTransferItemList,
      files: [pdfFile] as unknown as FileList,
    });
    expect(nonImageFile).toBeNull();
  });

  it('stacks the crop image and cutout overlay in separate absolute layers', () => {
    expect(imageCropModalSource).toContain('absolute inset-0 flex items-center justify-center pointer-events-none');
    expect(imageCropModalSource).toContain('shrink-0 pointer-events-none select-none object-fill');
    expect(imageCropModalSource).toContain('absolute left-1/2 top-1/2 -translate-x-1/2 -translate-y-1/2');
  });

  it('preserves full native banner resolution locally while keeping compact cloud copy', () => {
    expect(LOCAL_HD_BANNER_MAX_DIMENSION).toBe(4096);
    expect(computeNativeBannerDimensions(1920, 640)).toEqual({ width: 1920, height: 640 });
    expect(computeNativeBannerDimensions(2560, 853)).toEqual({ width: 2560, height: 853 });
    expect(computeNativeBannerDimensions(3840, 1280)).toEqual({ width: 3840, height: 1280 });
    expect(computeNativeBannerDimensions(6000, 2000)).toEqual({ width: 4096, height: 1365 });

    const hdRecord = {
      hdDataUrl: 'data:image/webp;base64,FULL_RES_HD',
      cloudSignature: 'data:image/webp;base64,CLOUD_960x320',
      updatedAt: 1000,
    };
    expect(shouldUseLocalHdBanner('data:image/webp;base64,CLOUD_960x320', hdRecord)).toBe(true);
    expect(shouldUseLocalHdBanner(null, hdRecord)).toBe(false);
    expect(shouldUseLocalHdBanner('', hdRecord)).toBe(false);
    expect(shouldUseLocalHdBanner('https://cdn.example.com/newer-from-mobile.webp', hdRecord)).toBe(false);

    expect(imageCropModalSource).toContain('cropBannerNativeResolution');
    expect(imageCropModalSource).toContain('onApply(dataUrl, localFullResDataUrl)');
  });
});
