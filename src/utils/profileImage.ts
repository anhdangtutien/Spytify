export type ProfileImageKind = 'avatar' | 'banner';

export interface ProfileImagePreset {
  width: number;
  height: number;
  maxBytes: number;
  qualitySteps: readonly number[];
}

import { invoke } from '@tauri-apps/api/core';

/**
 * Runs the decode → crop → resize → JPEG-encode pipeline in Rust when running
 * inside Tauri. Returns a `data:image/jpeg;base64,...` URL, or `null` on the
 * web build / on failure so callers fall back to the canvas implementation.
 */
export async function processImageNative(
  file: File,
  rect: { x: number; y: number; width: number; height: number },
  outSize: number,
  quality = 82
): Promise<string | null> {
  const canInvoke = typeof window !== 'undefined' && '__TAURI_INTERNALS__' in window;
  if (!canInvoke) return null;
  try {
    const bytes = new Uint8Array(await file.arrayBuffer());
    const out = await invoke<number[]>('process_image', {
      data: Array.from(bytes),
      x: Math.round(rect.x),
      y: Math.round(rect.y),
      w: Math.round(rect.width),
      h: Math.round(rect.height),
      outSize: Math.round(outSize),
      quality: Math.round(quality),
    });
    const uint8 = Uint8Array.from(out);
    let binary = '';
    for (let i = 0; i < uint8.length; i += 1) binary += String.fromCharCode(uint8[i]);
    return `data:image/jpeg;base64,${btoa(binary)}`;
  } catch {
    return null;
  }
}

/**
 * Full-image resize/encode in Rust (no crop rect) — used for chat images and
 * other "fit within max size" paths.
 */
export async function compressImageNativeFull(
  file: Blob,
  maxSize: number,
  quality = 82
): Promise<string | null> {
  const canInvoke = typeof window !== 'undefined' && '__TAURI_INTERNALS__' in window;
  if (!canInvoke) return null;
  try {
    const bytes = new Uint8Array(await file.arrayBuffer());
    const out = await invoke<number[]>('compress_image', {
      data: Array.from(bytes),
      maxSize: Math.round(maxSize),
      quality: Math.round(quality),
    });
    const uint8 = Uint8Array.from(out);
    let binary = '';
    for (let i = 0; i < uint8.length; i += 1) binary += String.fromCharCode(uint8[i]);
    const isPng = uint8[0] === 0x89 && uint8[1] === 0x50 && uint8[2] === 0x4e && uint8[3] === 0x47;
    return `data:${isPng ? 'image/png' : 'image/jpeg'};base64,${btoa(binary)}`;
  } catch {
    return null;
  }
}

export const PROFILE_IMAGE_PRESETS: Record<ProfileImageKind, ProfileImagePreset> = {
  avatar: {
    width: 256,
    height: 256,
    maxBytes: 45 * 1024,
    qualitySteps: [0.86, 0.78, 0.7, 0.6, 0.5],
  },
  banner: {
    width: 960,
    height: 320,
    maxBytes: 95 * 1024,
    qualitySteps: [0.84, 0.76, 0.68, 0.58, 0.48],
  },
};

export interface CoverCropRect {
  sx: number;
  sy: number;
  sw: number;
  sh: number;
}

/**
 * Compute centered cover-crop rectangle so any source aspect ratio fills targetWidth x targetHeight without distortion.
 */
export function computeCoverCropRect(
  srcWidth: number,
  srcHeight: number,
  targetWidth: number,
  targetHeight: number
): CoverCropRect {
  const safeW = Math.max(1, srcWidth);
  const safeH = Math.max(1, srcHeight);
  const targetAspect = Math.max(1, targetWidth) / Math.max(1, targetHeight);
  const srcAspect = safeW / safeH;

  if (Math.abs(srcAspect - targetAspect) < 0.001) {
    return { sx: 0, sy: 0, sw: safeW, sh: safeH };
  }

  if (srcAspect > targetAspect) {
    // Source is wider than target -> crop left/right equally
    const sw = Math.max(1, Math.round(safeH * targetAspect));
    const sx = Math.max(0, Math.round((safeW - sw) / 2));
    return { sx, sy: 0, sw: Math.min(safeW, sw), sh: safeH };
  }

  // Source is taller than target -> crop top/bottom equally
  const sh = Math.max(1, Math.round(safeW / targetAspect));
  const sy = Math.max(0, Math.round((safeH - sh) / 2));
  return { sx: 0, sy, sw: safeW, sh: Math.min(safeH, sh) };
}

/**
 * Clamp interactive pan offsets (in CSS viewport pixels) so the scaled image always covers the crop viewport cleanly.
 */
export function clampCropPan(
  panX: number,
  panY: number,
  naturalW: number,
  naturalH: number,
  viewportW: number,
  viewportH: number,
  zoom: number
): { panX: number; panY: number } {
  const safeW = Math.max(1, naturalW);
  const safeH = Math.max(1, naturalH);
  const safeVpW = Math.max(1, viewportW);
  const safeVpH = Math.max(1, viewportH);
  const safeZoom = Math.max(1, Number.isFinite(zoom) ? zoom : 1);

  const baseScale = Math.max(safeVpW / safeW, safeVpH / safeH);
  const dispW = safeW * baseScale * safeZoom;
  const dispH = safeH * baseScale * safeZoom;

  const maxX = Math.max(0, (dispW - safeVpW) / 2);
  const maxY = Math.max(0, (dispH - safeVpH) / 2);

  const clampedX = Math.max(-maxX, Math.min(maxX, Number.isFinite(panX) ? panX : 0));
  const clampedY = Math.max(-maxY, Math.min(maxY, Number.isFinite(panY) ? panY : 0));

  return {
    panX: clampedX === 0 ? 0 : clampedX,
    panY: clampedY === 0 ? 0 : clampedY,
  };
}

/**
 * Convert viewport zoom & pan offsets back into source pixel crop coordinates.
 */
export function computeInteractiveCropRect(
  naturalW: number,
  naturalH: number,
  viewportW: number,
  viewportH: number,
  zoom: number,
  panX: number,
  panY: number
): CoverCropRect {
  const safeW = Math.max(1, naturalW);
  const safeH = Math.max(1, naturalH);
  const safeVpW = Math.max(1, viewportW);
  const safeVpH = Math.max(1, viewportH);
  const safeZoom = Math.max(1, Number.isFinite(zoom) ? zoom : 1);

  const clamped = clampCropPan(panX, panY, safeW, safeH, safeVpW, safeVpH, safeZoom);
  const baseScale = Math.max(safeVpW / safeW, safeVpH / safeH);
  const scale = baseScale * safeZoom;
  const dispW = safeW * scale;
  const dispH = safeH * scale;

  const imgLeft = (safeVpW - dispW) / 2 + clamped.panX;
  const imgTop = (safeVpH - dispH) / 2 + clamped.panY;

  const sx = Math.max(0, Math.min(safeW - 1, Math.round(-imgLeft / scale)));
  const sy = Math.max(0, Math.min(safeH - 1, Math.round(-imgTop / scale)));
  const sw = Math.max(1, Math.min(safeW - sx, Math.round(safeVpW / scale)));
  const sh = Math.max(1, Math.min(safeH - sy, Math.round(safeVpH / scale)));

  return { sx, sy, sw, sh };
}

/**
 * Compute progressive halving intermediate sizes to avoid aliasing when downscaling 4K/8K images.
 */
export function computeProgressiveSteps(
  srcWidth: number,
  srcHeight: number,
  targetWidth: number,
  targetHeight: number
): Array<{ width: number; height: number }> {
  const steps: Array<{ width: number; height: number }> = [];
  let curW = Math.max(1, srcWidth);
  let curH = Math.max(1, srcHeight);
  const dstW = Math.max(1, targetWidth);
  const dstH = Math.max(1, targetHeight);

  for (let i = 0; i < 4; i++) {
    if (curW <= dstW * 2 && curH <= dstH * 2) break;
    const nextW = Math.max(dstW, Math.round(curW / 2));
    const nextH = Math.max(dstH, Math.round(curH / 2));
    if (nextW === curW && nextH === curH) break;
    steps.push({ width: nextW, height: nextH });
    curW = nextW;
    curH = nextH;
  }

  if (steps.length === 0 || steps[steps.length - 1].width !== dstW || steps[steps.length - 1].height !== dstH) {
    steps.push({ width: dstW, height: dstH });
  }
  return steps;
}

/**
 * Estimate decoded byte size of a base64 data URL.
 */
export function estimateDataUrlBytes(dataUrl: string): number {
  if (!dataUrl.startsWith('data:')) return 0;
  const commaIdx = dataUrl.indexOf(',');
  if (commaIdx < 0) return 0;
  const header = dataUrl.slice(0, commaIdx);
  const body = dataUrl.slice(commaIdx + 1);
  if (!/;base64$/i.test(header)) {
    return body.length;
  }
  const cleanLen = body.replace(/\s+/g, '').length;
  if (cleanLen === 0) return 0;
  const padding = body.endsWith('==') ? 2 : body.endsWith('=') ? 1 : 0;
  return Math.max(0, Math.floor((cleanLen * 3) / 4) - padding);
}

let cachedPreferredMime: 'image/webp' | 'image/jpeg' | null = null;

function getPreferredOutputMime(): 'image/webp' | 'image/jpeg' {
  if (cachedPreferredMime) return cachedPreferredMime;
  try {
    const probe = document.createElement('canvas');
    probe.width = 2;
    probe.height = 2;
    const webp = probe.toDataURL('image/webp', 0.8);
    cachedPreferredMime = webp.startsWith('data:image/webp') ? 'image/webp' : 'image/jpeg';
  } catch {
    cachedPreferredMime = 'image/jpeg';
  }
  return cachedPreferredMime;
}

async function decodeImageSource(
  file: Blob
): Promise<{ source: CanvasImageSource; width: number; height: number; cleanup: () => void }> {
  if (typeof createImageBitmap === 'function') {
    try {
      const bitmap = await createImageBitmap(file);
      return {
        source: bitmap,
        width: bitmap.width,
        height: bitmap.height,
        cleanup: () => {
          try {
            bitmap.close();
          } catch {}
        },
      };
    } catch {
      // Fall back to ObjectURL + HTMLImageElement below
    }
  }

  const objectUrl = URL.createObjectURL(file);
  try {
    const img = await new Promise<HTMLImageElement>((resolve, reject) => {
      const el = new Image();
      el.onload = () => resolve(el);
      el.onerror = () => reject(new Error('Không thể giải mã ảnh.'));
      el.src = objectUrl;
    });
    return {
      source: img,
      width: img.naturalWidth || img.width,
      height: img.naturalHeight || img.height,
      cleanup: () => {
        try {
          URL.revokeObjectURL(objectUrl);
        } catch {}
      },
    };
  } catch (err) {
    try {
      URL.revokeObjectURL(objectUrl);
    } catch {}
    throw err;
  }
}

function drawCanvasStep(
  source: CanvasImageSource,
  sx: number,
  sy: number,
  sw: number,
  sh: number,
  destWidth: number,
  destHeight: number
): HTMLCanvasElement {
  const canvas = document.createElement('canvas');
  canvas.width = destWidth;
  canvas.height = destHeight;
  const ctx = canvas.getContext('2d');
  if (!ctx) {
    throw new Error('Không khởi tạo được canvas 2D.');
  }
  ctx.imageSmoothingEnabled = true;
  ctx.imageSmoothingQuality = 'high';
  ctx.drawImage(source, sx, sy, sw, sh, 0, 0, destWidth, destHeight);
  return canvas;
}

function encodeWithinBudget(canvas: HTMLCanvasElement, preset: ProfileImagePreset): string {
  const mime = getPreferredOutputMime();
  let lastDataUrl = '';

  for (const quality of preset.qualitySteps) {
    const dataUrl = canvas.toDataURL(mime, quality);
    lastDataUrl = dataUrl;
    if (estimateDataUrlBytes(dataUrl) <= preset.maxBytes) {
      return dataUrl;
    }
  }

  // Final safety 0.8x downscale if the lowest quality still exceeded byte budget (e.g., high-noise photo)
  const fallbackW = Math.max(64, Math.round(canvas.width * 0.8));
  const fallbackH = Math.max(64, Math.round(canvas.height * 0.8));
  const fallbackCanvas = drawCanvasStep(canvas, 0, 0, canvas.width, canvas.height, fallbackW, fallbackH);
  const lowestQuality = preset.qualitySteps[preset.qualitySteps.length - 1];
  const fallbackUrl = fallbackCanvas.toDataURL(mime, lowestQuality);
  return estimateDataUrlBytes(fallbackUrl) <= estimateDataUrlBytes(lastDataUrl) ? fallbackUrl : lastDataUrl;
}

/**
 * Downscale and center-crop a user-selected avatar or banner file to an optimal crisp WebP/JPEG within cloud sync byte budgets.
 */
export async function normalizeProfileImage(file: File, kind: ProfileImageKind): Promise<string> {
  const preset = PROFILE_IMAGE_PRESETS[kind];
  const decoded = await decodeImageSource(file);
  try {
    const crop = computeCoverCropRect(decoded.width, decoded.height, preset.width, preset.height);
    const steps = computeProgressiveSteps(crop.sw, crop.sh, preset.width, preset.height);

    let currentCanvas = drawCanvasStep(
      decoded.source,
      crop.sx,
      crop.sy,
      crop.sw,
      crop.sh,
      steps[0].width,
      steps[0].height
    );

    for (let i = 1; i < steps.length; i++) {
      currentCanvas = drawCanvasStep(
        currentCanvas,
        0,
        0,
        currentCanvas.width,
        currentCanvas.height,
        steps[i].width,
        steps[i].height
      );
    }

    return encodeWithinBudget(currentCanvas, preset);
  } finally {
    decoded.cleanup();
  }
}

export const normalizeAvatarImage = (file: File): Promise<string> =>
  normalizeProfileImage(file, 'avatar');

export const normalizeBannerImage = (file: File): Promise<string> =>
  normalizeProfileImage(file, 'banner');

async function decodeImageUrlSource(
  url: string
): Promise<{ source: CanvasImageSource; width: number; height: number; cleanup: () => void }> {
  const img = await new Promise<HTMLImageElement>((resolve, reject) => {
    const el = new Image();
    if (!url.startsWith('data:') && !url.startsWith('blob:')) {
      el.crossOrigin = 'anonymous';
    }
    el.onload = () => resolve(el);
    el.onerror = () => reject(new Error('Không thể tải ảnh để cắt.'));
    el.src = url;
  });
  return {
    source: img,
    width: img.naturalWidth || img.width,
    height: img.naturalHeight || img.height,
    cleanup: () => {},
  };
}

/**
 * Normalize a user-cropped avatar or banner (from File or existing URL) using an explicit source crop rect.
 */
export async function normalizeProfileImageWithCrop(
  source: File | string,
  kind: ProfileImageKind,
  cropRect: CoverCropRect
): Promise<string> {
  const preset = PROFILE_IMAGE_PRESETS[kind];
  if (source instanceof File) {
    const native = await processImageNative(
      source,
      { x: cropRect.sx, y: cropRect.sy, width: cropRect.sw, height: cropRect.sh },
      Math.max(preset.width, preset.height),
      82
    );
    if (native) return native;
  }
  const decoded =
    typeof source === 'string'
      ? await decodeImageUrlSource(source)
      : await decodeImageSource(source);

  try {
    const safeSx = Math.max(0, Math.min(decoded.width - 1, Math.round(cropRect.sx)));
    const safeSy = Math.max(0, Math.min(decoded.height - 1, Math.round(cropRect.sy)));
    const safeSw = Math.max(1, Math.min(decoded.width - safeSx, Math.round(cropRect.sw)));
    const safeSh = Math.max(1, Math.min(decoded.height - safeSy, Math.round(cropRect.sh)));

    const steps = computeProgressiveSteps(safeSw, safeSh, preset.width, preset.height);

    let currentCanvas = drawCanvasStep(
      decoded.source,
      safeSx,
      safeSy,
      safeSw,
      safeSh,
      steps[0].width,
      steps[0].height
    );

    for (let i = 1; i < steps.length; i++) {
      currentCanvas = drawCanvasStep(
        currentCanvas,
        0,
        0,
        currentCanvas.width,
        currentCanvas.height,
        steps[i].width,
        steps[i].height
      );
    }

    return encodeWithinBudget(currentCanvas, preset);
  } finally {
    decoded.cleanup();
  }
}

/**
 * Recompress a legacy data-URL profile image to the cropper's byte budget.
 * Used before uploading older avatars/banners that were saved before R2 sync.
 */
export async function compressProfileImageDataUrl(
  dataUrl: string,
  kind: ProfileImageKind
): Promise<string> {
  if (typeof dataUrl !== 'string' || !dataUrl.startsWith('data:image/')) return dataUrl;
  const decoded = await decodeImageUrlSource(dataUrl);
  try {
    const preset = PROFILE_IMAGE_PRESETS[kind];
    const crop = computeCoverCropRect(decoded.width, decoded.height, preset.width, preset.height);
    return await normalizeProfileImageWithCrop(dataUrl, kind, crop);
  } finally {
    decoded.cleanup();
  }
}

export const LOCAL_HD_BANNER_MAX_DIMENSION = 4096;

/**
 * Keep full native banner pixel dimensions intact up to maxDimension (only capping extreme GPUs >4096px).
 */
export function computeNativeBannerDimensions(
  srcWidth: number,
  srcHeight: number,
  maxDimension = LOCAL_HD_BANNER_MAX_DIMENSION
): { width: number; height: number } {
  const safeW = Math.max(1, Math.round(srcWidth));
  const safeH = Math.max(1, Math.round(srcHeight));
  const limit = Math.max(1, Math.round(maxDimension));
  if (safeW <= limit && safeH <= limit) {
    return { width: safeW, height: safeH };
  }
  const scale = limit / Math.max(safeW, safeH);
  return {
    width: Math.max(1, Math.round(safeW * scale)),
    height: Math.max(1, Math.round(safeH * scale)),
  };
}

/**
 * Crop a user-selected banner at full native pixel resolution (no 960x320 downscale or 95KB compression)
 * for crisp local display on the user's own device.
 */
export async function cropBannerNativeResolution(
  source: File | string,
  cropRect: CoverCropRect
): Promise<string> {
  if (source instanceof File) {
    const native = await processImageNative(
      source,
      { x: cropRect.sx, y: cropRect.sy, width: cropRect.sw, height: cropRect.sh },
      LOCAL_HD_BANNER_MAX_DIMENSION,
      95
    );
    if (native) return native;
  }
  const decoded =
    typeof source === 'string'
      ? await decodeImageUrlSource(source)
      : await decodeImageSource(source);

  try {
    const safeSx = Math.max(0, Math.min(decoded.width - 1, Math.round(cropRect.sx)));
    const safeSy = Math.max(0, Math.min(decoded.height - 1, Math.round(cropRect.sy)));
    const safeSw = Math.max(1, Math.min(decoded.width - safeSx, Math.round(cropRect.sw)));
    const safeSh = Math.max(1, Math.min(decoded.height - safeSy, Math.round(cropRect.sh)));
    const target = computeNativeBannerDimensions(safeSw, safeSh);

    const canvas = drawCanvasStep(
      decoded.source,
      safeSx,
      safeSy,
      safeSw,
      safeSh,
      target.width,
      target.height
    );
    const mime = getPreferredOutputMime();
    return canvas.toDataURL(mime, 0.95);
  } finally {
    decoded.cleanup();
  }
}

export const CHAT_IMAGE_PRESET = {
  maxWidth: 1280,
  maxHeight: 1280,
  maxBytes: 95 * 1024,
  qualitySteps: [0.82, 0.72, 0.62, 0.52, 0.42],
} as const;

/**
 * Compute proportional contain dimensions so images fit within maxWidth x maxHeight without upscaling.
 */
export function computeContainDimensions(
  srcWidth: number,
  srcHeight: number,
  maxWidth: number,
  maxHeight: number
): { width: number; height: number } {
  const safeW = Math.max(1, srcWidth);
  const safeH = Math.max(1, srcHeight);
  const ratio = Math.min(Math.max(1, maxWidth) / safeW, Math.max(1, maxHeight) / safeH, 1);
  return {
    width: Math.max(1, Math.round(safeW * ratio)),
    height: Math.max(1, Math.round(safeH * ratio)),
  };
}

/**
 * Downscale a chat/DM image proportionally through progressive halving steps into a crisp WebP/JPEG within byte budget.
 */
export async function normalizeChatImage(file: Blob): Promise<string> {
  const native = await compressImageNativeFull(
    file,
    Math.max(CHAT_IMAGE_PRESET.maxWidth, CHAT_IMAGE_PRESET.maxHeight),
    82
  );
  if (native) return native;
  const decoded = await decodeImageSource(file);
  try {
    const target = computeContainDimensions(
      decoded.width,
      decoded.height,
      CHAT_IMAGE_PRESET.maxWidth,
      CHAT_IMAGE_PRESET.maxHeight
    );
    const steps = computeProgressiveSteps(decoded.width, decoded.height, target.width, target.height);

    let currentCanvas = drawCanvasStep(
      decoded.source,
      0,
      0,
      decoded.width,
      decoded.height,
      steps[0].width,
      steps[0].height
    );

    for (let i = 1; i < steps.length; i++) {
      currentCanvas = drawCanvasStep(
        currentCanvas,
        0,
        0,
        currentCanvas.width,
        currentCanvas.height,
        steps[i].width,
        steps[i].height
      );
    }

    return encodeWithinBudget(currentCanvas, {
      width: target.width,
      height: target.height,
      maxBytes: CHAT_IMAGE_PRESET.maxBytes,
      qualitySteps: CHAT_IMAGE_PRESET.qualitySteps,
    });
  } finally {
    decoded.cleanup();
  }
}

/**
 * Decode a base64 data URL into a binary Blob with its exact MIME type.
 */
export function dataUrlToBlob(dataUrl: string): Blob {
  const commaIdx = dataUrl.indexOf(',');
  if (!dataUrl.startsWith('data:') || commaIdx < 0) {
    throw new Error('Dữ liệu ảnh không hợp lệ.');
  }
  const header = dataUrl.slice(5, commaIdx);
  const mimeType = header.split(';')[0] || 'image/jpeg';
  const body = dataUrl.slice(commaIdx + 1);
  const binary = atob(body.replace(/\s+/g, ''));
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) {
    bytes[i] = binary.charCodeAt(i);
  }
  return new Blob([bytes], { type: mimeType });
}

/**
 * Determine file extension ('webp' | 'png' | 'gif' | 'jpg') from an image URL or MIME type.
 */
export function getImageExtensionFromUrl(imageUrl: string, mimeType?: string): string {
  const normalizedMime = (mimeType || '').toLowerCase();
  if (normalizedMime.includes('webp')) return 'webp';
  if (normalizedMime.includes('png')) return 'png';
  if (normalizedMime.includes('gif')) return 'gif';
  if (normalizedMime.includes('jpeg') || normalizedMime.includes('jpg')) return 'jpg';

  const lower = imageUrl.toLowerCase();
  if (lower.startsWith('data:image/webp')) return 'webp';
  if (lower.startsWith('data:image/png')) return 'png';
  if (lower.startsWith('data:image/gif')) return 'gif';
  const pathOnly = lower.split(/[?#]/)[0];
  if (pathOnly.endsWith('.webp')) return 'webp';
  if (pathOnly.endsWith('.png')) return 'png';
  if (pathOnly.endsWith('.gif')) return 'gif';
  return 'jpg';
}

const IMAGE_FILE_EXT_REGEX = /\.(png|jpe?g|webp|gif|bmp|avif)$/i;

/**
 * Extract an image File from clipboard paste DataTransfer (supports both screenshot items and copied image files).
 */
export function extractPastedImageFile(
  clipboardData: Pick<DataTransfer, 'items' | 'files'> | null | undefined
): File | null {
  if (!clipboardData) return null;

  if (clipboardData.items && clipboardData.items.length > 0) {
    for (let i = 0; i < clipboardData.items.length; i++) {
      const item = clipboardData.items[i];
      if (item && item.kind === 'file' && item.type.startsWith('image/')) {
        const file = item.getAsFile();
        if (file) return file;
      }
    }
  }

  if (clipboardData.files && clipboardData.files.length > 0) {
    for (let i = 0; i < clipboardData.files.length; i++) {
      const file = clipboardData.files[i];
      if (file && (file.type.startsWith('image/') || IMAGE_FILE_EXT_REGEX.test(file.name))) {
        return file;
      }
    }
  }

  return null;
}
