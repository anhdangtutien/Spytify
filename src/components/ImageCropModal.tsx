import React, { useState, useRef, useEffect, useCallback } from 'react';
import { X, ZoomIn, ZoomOut, RotateCcw, Check, Crop, Loader2 } from 'lucide-react';
import {
  ProfileImageKind,
  clampCropPan,
  computeInteractiveCropRect,
  normalizeProfileImageWithCrop,
} from '../utils/profileImage';
import { getContrastTextColor } from '../utils/trackUtils';
import { LanguageCode } from '../locales/i18n';

interface ImageCropModalProps {
  isOpen: boolean;
  imageSrc: string | null;
  imageFile?: File | null;
  kind: ProfileImageKind;
  language?: LanguageCode;
  accentColor?: string;
  onCancel: () => void;
  onApply: (dataUrl: string) => void;
}

const VIEWPORT_SPECS: Record<
  ProfileImageKind,
  { stageW: number; stageH: number; vpW: number; vpH: number }
> = {
  avatar: { stageW: 320, stageH: 300, vpW: 260, vpH: 260 },
  banner: { stageW: 380, stageH: 220, vpW: 348, vpH: 116 },
};

export const ImageCropModal: React.FC<ImageCropModalProps> = ({
  isOpen,
  imageSrc,
  imageFile,
  kind,
  language = 'vi',
  accentColor = '#ff2a55',
  onCancel,
  onApply,
}) => {
  const isVi = language === 'vi';
  const spec = VIEWPORT_SPECS[kind];

  const [naturalSize, setNaturalSize] = useState<{ w: number; h: number } | null>(null);
  const [zoom, setZoom] = useState(1);
  const [pan, setPan] = useState<{ x: number; y: number }>({ x: 0, y: 0 });
  const [isDragging, setIsDragging] = useState(false);
  const [isApplying, setIsApplying] = useState(false);
  const [cropError, setCropError] = useState<string | null>(null);

  const dragRef = useRef<{
    pointerId: number;
    startX: number;
    startY: number;
    startPanX: number;
    startPanY: number;
  } | null>(null);

  useEffect(() => {
    if (!isOpen) return;
    setNaturalSize(null);
    setZoom(1);
    setPan({ x: 0, y: 0 });
    setIsDragging(false);
    setIsApplying(false);
    setCropError(null);
  }, [isOpen, imageSrc, kind]);

  const clampPan = useCallback(
    (nextX: number, nextY: number, nextZoom: number, nat = naturalSize) => {
      if (!nat) return { x: 0, y: 0 };
      const res = clampCropPan(nextX, nextY, nat.w, nat.h, spec.vpW, spec.vpH, nextZoom);
      return { x: res.panX, y: res.panY };
    },
    [naturalSize, spec.vpW, spec.vpH]
  );

  const updateZoom = useCallback(
    (nextZoomRaw: number) => {
      const clampedZoom = Math.max(1, Math.min(3, Number(nextZoomRaw.toFixed(2))));
      setZoom(clampedZoom);
      setPan((prev) => clampPan(prev.x, prev.y, clampedZoom));
    },
    [clampPan]
  );

  const handleReset = () => {
    setZoom(1);
    setPan({ x: 0, y: 0 });
    setCropError(null);
  };

  const handlePointerDown = (e: React.PointerEvent<HTMLDivElement>) => {
    if (!naturalSize || isApplying) return;
    e.preventDefault();
    try {
      e.currentTarget.setPointerCapture(e.pointerId);
    } catch {}
    dragRef.current = {
      pointerId: e.pointerId,
      startX: e.clientX,
      startY: e.clientY,
      startPanX: pan.x,
      startPanY: pan.y,
    };
    setIsDragging(true);
  };

  const handlePointerMove = (e: React.PointerEvent<HTMLDivElement>) => {
    const drag = dragRef.current;
    if (!drag || drag.pointerId !== e.pointerId) return;
    const dx = e.clientX - drag.startX;
    const dy = e.clientY - drag.startY;
    setPan(clampPan(drag.startPanX + dx, drag.startPanY + dy, zoom));
  };

  const handlePointerEnd = (e: React.PointerEvent<HTMLDivElement>) => {
    const drag = dragRef.current;
    if (!drag || drag.pointerId !== e.pointerId) return;
    dragRef.current = null;
    setIsDragging(false);
    try {
      e.currentTarget.releasePointerCapture(e.pointerId);
    } catch {}
  };

  const handleWheel = (e: React.WheelEvent<HTMLDivElement>) => {
    if (!naturalSize || isApplying) return;
    e.preventDefault();
    const delta = e.deltaY < 0 ? 0.1 : -0.1;
    updateZoom(zoom + delta);
  };

  const handleConfirm = async () => {
    if (!imageSrc || !naturalSize || isApplying) return;
    setIsApplying(true);
    setCropError(null);
    try {
      const rect = computeInteractiveCropRect(
        naturalSize.w,
        naturalSize.h,
        spec.vpW,
        spec.vpH,
        zoom,
        pan.x,
        pan.y
      );
      const dataUrl = await normalizeProfileImageWithCrop(imageFile || imageSrc, kind, rect);
      onApply(dataUrl);
    } catch (err: any) {
      const msg =
        err?.name === 'SecurityError' || String(err?.message || '').toLowerCase().includes('tainted')
          ? isVi
            ? 'Ảnh từ nguồn ngoài chặn quyền cắt trực tiếp. Hãy tải ảnh về máy rồi chọn tải lên.'
            : 'This external image blocks canvas cropping (CORS). Please save it locally and upload the file.'
          : isVi
          ? 'Không thể xử lý ảnh sau khi cắt. Vui lòng thử ảnh khác.'
          : 'Could not crop this image. Please try another file.';
      setCropError(msg);
      setIsApplying(false);
    }
  };

  if (!isOpen || !imageSrc) return null;

  const baseScale = naturalSize
    ? Math.max(spec.vpW / naturalSize.w, spec.vpH / naturalSize.h)
    : 1;
  const dispW = naturalSize ? naturalSize.w * baseScale * zoom : spec.vpW;
  const dispH = naturalSize ? naturalSize.h * baseScale * zoom : spec.vpH;

  return (
    <div
      className="fixed inset-0 z-[150] flex items-center justify-center p-4 bg-black/80 backdrop-blur-md animate-in fade-in duration-150"
      onClick={() => !isApplying && onCancel()}
    >
      <div
        className="w-full max-w-md rounded-2xl bg-[#0e0e14] border border-white/[0.1] shadow-[0_28px_80px_rgba(0,0,0,0.92)] overflow-hidden text-white"
        onClick={(e) => e.stopPropagation()}
      >
        {/* Header */}
        <div className="px-5 py-4 border-b border-white/[0.08] flex items-center justify-between gap-3">
          <div className="flex items-center gap-2.5 min-w-0">
            <div
              className="w-9 h-9 rounded-xl flex items-center justify-center border border-white/10 shrink-0"
              style={{ backgroundColor: `${accentColor}1c`, color: accentColor }}
            >
              <Crop className="w-4 h-4" />
            </div>
            <div className="min-w-0">
              <h3 className="text-sm font-semibold text-white truncate">
                {kind === 'avatar'
                  ? isVi
                    ? 'Căn chỉnh ảnh đại diện'
                    : 'Adjust Avatar Crop'
                  : isVi
                  ? 'Căn chỉnh ảnh nền hồ sơ'
                  : 'Adjust Banner Crop'}
              </h3>
              <p className="text-[11px] text-zinc-400 mt-0.5 truncate">
                {isVi
                  ? 'Kéo ảnh để di chuyển • Cuộn hoặc kéo thanh để thu phóng'
                  : 'Drag to reposition • Scroll or slide to zoom'}
              </p>
            </div>
          </div>
          <button
            type="button"
            disabled={isApplying}
            onClick={onCancel}
            className="w-8 h-8 rounded-lg flex items-center justify-center text-zinc-400 hover:text-white hover:bg-white/[0.08] transition-colors cursor-pointer disabled:opacity-40"
            title={isVi ? 'Đóng' : 'Close'}
          >
            <X className="w-4 h-4" />
          </button>
        </div>

        {/* Interactive Crop Stage */}
        <div className="px-5 pt-5 pb-4 flex flex-col items-center gap-4">
          <div
            onPointerDown={handlePointerDown}
            onPointerMove={handlePointerMove}
            onPointerUp={handlePointerEnd}
            onPointerCancel={handlePointerEnd}
            onWheel={handleWheel}
            style={{ width: spec.stageW, height: spec.stageH }}
            data-keep-dark="true"
            className="relative max-w-full rounded-xl bg-[#07070b] border border-white/[0.08] overflow-hidden flex items-center justify-center select-none touch-none cursor-grab active:cursor-grabbing"
          >
            {/* Scaled & panned source image */}
            <div className="absolute inset-0 flex items-center justify-center pointer-events-none">
              <img
                src={imageSrc}
                alt="Crop preview"
                draggable={false}
                crossOrigin={
                  !imageSrc.startsWith('data:') && !imageSrc.startsWith('blob:')
                    ? 'anonymous'
                    : undefined
                }
                onLoad={(e) => {
                  const img = e.currentTarget;
                  const w = img.naturalWidth || img.width || 1;
                  const h = img.naturalHeight || img.height || 1;
                  setNaturalSize({ w, h });
                  setZoom(1);
                  setPan({ x: 0, y: 0 });
                }}
                style={{
                  width: `${dispW}px`,
                  height: `${dispH}px`,
                  maxWidth: 'none',
                  maxHeight: 'none',
                  transform: `translate3d(${pan.x}px, ${pan.y}px, 0)`,
                }}
                className="shrink-0 pointer-events-none select-none object-fill"
              />
            </div>

            {/* Cutout overlay mask */}
            <div
              style={{ width: spec.vpW, height: spec.vpH }}
              className={`pointer-events-none absolute left-1/2 top-1/2 -translate-x-1/2 -translate-y-1/2 border-2 border-white/85 shadow-[0_0_0_9999px_rgba(0,0,0,0.68)] transition-opacity ${
                kind === 'avatar' ? 'rounded-full' : 'rounded-xl'
              }`}
            >
              {/* Rule-of-thirds guides visible while dragging */}
              <div
                className={`absolute inset-0 overflow-hidden transition-opacity duration-150 ${
                  kind === 'avatar' ? 'rounded-full' : 'rounded-xl'
                } ${isDragging ? 'opacity-100' : 'opacity-0'}`}
              >
                <div className="absolute inset-y-0 left-1/3 w-px bg-white/30" />
                <div className="absolute inset-y-0 left-2/3 w-px bg-white/30" />
                <div className="absolute inset-x-0 top-1/3 h-px bg-white/30" />
                <div className="absolute inset-x-0 top-2/3 h-px bg-white/30" />
              </div>
            </div>
          </div>

          {/* Zoom Controls */}
          <div className="w-full flex items-center gap-2.5 px-1">
            <button
              type="button"
              disabled={isApplying || zoom <= 1}
              onClick={() => updateZoom(zoom - 0.15)}
              className="w-7 h-7 rounded-lg bg-white/[0.05] hover:bg-white/[0.1] flex items-center justify-center text-zinc-300 hover:text-white transition-colors cursor-pointer disabled:opacity-35"
              title={isVi ? 'Thu nhỏ' : 'Zoom out'}
            >
              <ZoomOut className="w-3.5 h-3.5" />
            </button>
            <input
              type="range"
              min={1}
              max={3}
              step={0.02}
              value={zoom}
              disabled={!naturalSize || isApplying}
              onChange={(e) => updateZoom(parseFloat(e.target.value))}
              className="flex-1 cursor-pointer h-1.5"
              style={{ accentColor }}
            />
            <button
              type="button"
              disabled={isApplying || zoom >= 3}
              onClick={() => updateZoom(zoom + 0.15)}
              className="w-7 h-7 rounded-lg bg-white/[0.05] hover:bg-white/[0.1] flex items-center justify-center text-zinc-300 hover:text-white transition-colors cursor-pointer disabled:opacity-35"
              title={isVi ? 'Phóng to' : 'Zoom in'}
            >
              <ZoomIn className="w-3.5 h-3.5" />
            </button>
            <span className="w-11 text-right text-[11px] font-mono text-zinc-400 tabular-nums">
              {Math.round(zoom * 100)}%
            </span>
          </div>

          {cropError && (
            <div className="w-full p-2.5 rounded-xl bg-red-500/10 border border-red-500/30 text-xs text-red-300 leading-relaxed">
              {cropError}
            </div>
          )}
        </div>

        {/* Footer */}
        <div className="px-5 py-3.5 border-t border-white/[0.08] bg-[#09090d] flex items-center justify-between gap-2">
          <button
            type="button"
            disabled={isApplying}
            onClick={handleReset}
            className="px-3 py-1.5 rounded-lg text-xs font-medium text-zinc-400 hover:text-white hover:bg-white/[0.06] inline-flex items-center gap-1.5 transition-colors cursor-pointer disabled:opacity-40"
          >
            <RotateCcw className="w-3.5 h-3.5" />
            <span>{isVi ? 'Đặt lại' : 'Reset'}</span>
          </button>

          <div className="flex items-center gap-2">
            <button
              type="button"
              disabled={isApplying}
              onClick={onCancel}
              className="px-4 py-1.5 rounded-lg text-xs font-medium bg-white/[0.06] hover:bg-white/[0.12] text-zinc-300 hover:text-white transition-colors cursor-pointer disabled:opacity-40"
            >
              {isVi ? 'Hủy' : 'Cancel'}
            </button>
            <button
              type="button"
              disabled={!naturalSize || isApplying}
              onClick={handleConfirm}
              style={{
                backgroundColor: accentColor,
                color: getContrastTextColor(accentColor),
              }}
              className="px-4 py-1.5 rounded-lg text-xs font-semibold inline-flex items-center gap-1.5 hover:opacity-90 transition-opacity cursor-pointer disabled:opacity-45"
            >
              {isApplying ? (
                <Loader2 className="w-3.5 h-3.5 animate-spin" />
              ) : (
                <Check className="w-3.5 h-3.5" />
              )}
              <span>{isVi ? 'Áp dụng' : 'Apply'}</span>
            </button>
          </div>
        </div>
      </div>
    </div>
  );
};
