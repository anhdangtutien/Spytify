import React, { useState, useEffect } from 'react';
import { X, Sparkles, Download, ExternalLink, Calendar, CheckCircle2, Loader2, ArrowDownCircle, AlertCircle } from 'lucide-react';
import { openUrl } from '@tauri-apps/plugin-opener';
import { invoke } from '@tauri-apps/api/core';
import { listen } from '@tauri-apps/api/event';
import { UpdateInfo, dismissUpdate } from '../services/updater';

interface UpdateModalProps {
  isOpen: boolean;
  updateInfo: UpdateInfo | null;
  onClose: () => void;
  accentColor?: string;
  isMandatory?: boolean;
}

interface ProgressData {
  percentage: number;
  downloaded_mb: string;
  total_mb: string;
}

export const UpdateModal: React.FC<UpdateModalProps> = ({
  isOpen,
  updateInfo,
  onClose,
  accentColor = '#FF2A55',
  isMandatory = false,
}) => {
  const [isDownloading, setIsDownloading] = useState(false);
  const [progress, setProgress] = useState<ProgressData>({
    percentage: 0,
    downloaded_mb: '0',
    total_mb: '0',
  });
  const [statusText, setStatusText] = useState<string>('');
  const [errorText, setErrorText] = useState<string | null>(null);

  useEffect(() => {
    if (!isOpen) {
      setIsDownloading(false);
      setProgress({ percentage: 0, downloaded_mb: '0', total_mb: '0' });
      setStatusText('');
      setErrorText(null);
      return;
    }

    let unlisten: (() => void) | null = null;
    listen<ProgressData>('update-download-progress', (event) => {
      setProgress(event.payload);
      if (event.payload.percentage >= 100) {
        setStatusText('Tải xong! Đang khởi chạy trình cài đặt...');
      } else {
        setStatusText(`Đang tải dữ liệu: ${event.payload.downloaded_mb} MB / ${event.payload.total_mb} MB (${event.payload.percentage}%)`);
      }
    }).then(fn => {
      unlisten = fn;
    });

    return () => {
      if (unlisten) unlisten();
    };
  }, [isOpen]);

  if (!isOpen || !updateInfo) return null;

  const handleDismiss = () => {
    if (isDownloading) return; // Prevent dismissing while active download is in progress
    if (updateInfo) {
      dismissUpdate(updateInfo);
    }
    onClose();
  };

  const handleAutoUpdate = async () => {
    if (isDownloading) return;
    setErrorText(null);
    setIsDownloading(true);
    setStatusText('Đang kết nối tới máy chủ cập nhật...');

    try {
      if (updateInfo.patchId) {
        localStorage.setItem('spytify_applied_patch_id', updateInfo.patchId);
      }
      if (updateInfo.publishedAt) {
        localStorage.setItem('spytify_applied_patch_time', updateInfo.publishedAt);
      }
      await invoke('download_and_install_update', {
        downloadUrl: updateInfo.downloadUrl,
      });
    } catch (err: any) {
      console.error('Failed to auto update:', err);
      setIsDownloading(false);
      setErrorText(typeof err === 'string' ? err : 'Không thể tự động cập nhật. Bạn có thể chọn tải thủ công.');
    }
  };

  const handleManualDownload = async () => {
    if (updateInfo) {
      dismissUpdate(updateInfo);
    }
    try {
      await openUrl(updateInfo.downloadUrl);
    } catch {
      window.open(updateInfo.downloadUrl, '_blank');
    }
  };

  const handleOpenReleasePage = async () => {
    try {
      await openUrl(updateInfo.releaseUrl);
    } catch {
      window.open(updateInfo.releaseUrl, '_blank');
    }
  };

  const formattedDate = updateInfo.publishedAt
    ? new Date(updateInfo.publishedAt).toLocaleString('vi-VN', {
        dateStyle: 'medium',
        timeStyle: 'short',
      })
    : '';

  return (
    <div className="fixed inset-0 z-[140] flex items-center justify-center bg-black/80 backdrop-blur-md p-4 animate-in fade-in duration-150">
      <div className="w-full max-w-md bg-[#0e0e12] border border-white/[0.08] rounded-2xl p-6 shadow-[0_24px_64px_rgba(0,0,0,0.85)] relative text-white">
        {/* Close Button */}
        {!isDownloading && !isMandatory && (
          <button
            onClick={handleDismiss}
            className="absolute top-4 right-4 w-8 h-8 rounded-lg flex items-center justify-center text-zinc-500 hover:text-white hover:bg-white/[0.06] transition-colors cursor-pointer"
          >
            <X className="w-4 h-4" />
          </button>
        )}

        {/* Header */}
        <div className="flex items-start gap-3.5 mb-4 pr-8">
          <div
            className="w-10 h-10 rounded-xl flex items-center justify-center flex-shrink-0 border border-white/[0.08] bg-white/[0.05] text-zinc-200"
          >
            <Sparkles className="w-4 h-4" />
          </div>
          <div className="min-w-0">
            <div className="flex items-center gap-2">
              <span
                className="px-2 py-0.5 rounded-md text-[10px] font-semibold border"
                style={{
                  backgroundColor: updateInfo.isHotfix
                    ? 'rgba(245, 158, 11, 0.14)'
                    : isMandatory
                    ? 'rgba(239, 68, 68, 0.14)'
                    : 'rgba(255, 255, 255, 0.08)',
                  color: updateInfo.isHotfix
                    ? '#fbbf24'
                    : isMandatory
                    ? '#f87171'
                    : '#e4e4e7',
                  borderColor: updateInfo.isHotfix
                    ? 'rgba(245, 158, 11, 0.3)'
                    : isMandatory
                    ? 'rgba(239, 68, 68, 0.3)'
                    : 'rgba(255, 255, 255, 0.12)',
                }}
              >
                {updateInfo.isHotfix ? 'Hotfix' : isMandatory ? 'Bắt buộc cập nhật' : 'Bản mới'}
              </span>
              <span className="text-xs font-medium text-zinc-400">{updateInfo.version}</span>
            </div>
            <h3 className="text-[15px] font-semibold tracking-tight mt-1 text-white">
              {updateInfo.name || (updateInfo.isHotfix ? `Bản vá lỗi cho Spytify ${updateInfo.version}` : 'Đã có bản cập nhật Spytify mới')}
            </h3>
            {formattedDate && (
              <p className="text-xs text-zinc-500 flex items-center gap-1.5 mt-0.5">
                <Calendar className="w-3 h-3 text-zinc-500" />
                <span>Phát hành: {formattedDate}</span>
              </p>
            )}
          </div>
        </div>

        {/* Release Notes / Description */}
        <div className="my-3 p-3.5 rounded-xl bg-white/[0.025] border border-white/[0.07] max-h-40 overflow-y-auto font-sans text-xs text-zinc-300 leading-relaxed no-scrollbar">
          <p className="font-semibold text-xs text-zinc-200 mb-1.5 flex items-center gap-1.5">
            <CheckCircle2 className="w-3.5 h-3.5 text-emerald-400" />
            <span>Nội dung bản cập nhật</span>
          </p>
          <div className="whitespace-pre-wrap text-zinc-400 text-xs">
            {updateInfo.notes
              ? updateInfo.notes
              : 'Bản cập nhật tối ưu hóa hiệu năng, cải tiến giao diện và sửa các lỗi phát sinh gần đây.'}
          </div>
        </div>

        {/* Download Progress Bar (When Auto Updating) */}
        {isDownloading && (
          <div className="my-4 p-4 rounded-xl bg-white/[0.03] border border-white/[0.08] space-y-2.5 animate-in fade-in duration-150">
            <div className="flex items-center justify-between text-xs">
              <span className="text-white font-medium flex items-center gap-2">
                <Loader2 className="w-4 h-4 animate-spin text-emerald-400" />
                <span>{statusText || 'Đang tải bản cập nhật...'}</span>
              </span>
              <span className="font-semibold text-white text-sm tabular-nums">{progress.percentage}%</span>
            </div>

            <div className="w-full bg-white/[0.06] rounded-full h-2 overflow-hidden">
              <div
                className="h-full rounded-full transition-all duration-200 bg-white"
                style={{
                  width: `${progress.percentage}%`,
                }}
              />
            </div>

            <p className="text-[11px] text-zinc-500 tabular-nums">
              {progress.total_mb !== '0'
                ? `Đã tải ${progress.downloaded_mb} MB / ${progress.total_mb} MB`
                : 'Đang chuẩn bị gói cập nhật...'}
            </p>
          </div>
        )}

        {/* Error Notice */}
        {errorText && (
          <div className="my-2 p-3 rounded-xl bg-red-500/10 border border-red-500/25 text-red-300 text-xs flex items-center gap-2">
            <AlertCircle className="w-4 h-4 text-red-400 flex-shrink-0" />
            <span>{errorText}</span>
          </div>
        )}

        {/* Action Buttons */}
        <div className="flex flex-col gap-2 pt-2">
          {!isDownloading ? (
            <>
              {/* PRIMARY: IN-APP ONE-CLICK AUTO UPDATE */}
              <button
                onClick={handleAutoUpdate}
                className="w-full py-2.5 px-4 rounded-xl font-semibold text-xs bg-white hover:bg-zinc-200 text-[#09090b] flex items-center justify-center gap-2 cursor-pointer transition-colors"
              >
                <ArrowDownCircle className="w-4 h-4" />
                <span>{updateInfo.isHotfix ? 'Cập nhật bản vá tự động ngay' : 'Cập nhật tự động ngay trên App'}</span>
              </button>

              <div className="flex items-center gap-2 pt-0.5">
                {/* SECONDARY: MANUAL BROWSER DOWNLOAD */}
                <button
                  onClick={handleManualDownload}
                  className="flex-1 py-2 px-3 rounded-xl bg-white/[0.05] hover:bg-white/[0.1] border border-white/[0.08] text-xs font-medium text-zinc-300 hover:text-white flex items-center justify-center gap-1.5 cursor-pointer transition-colors"
                  title="Tải file .exe qua trình duyệt web"
                >
                  <Download className="w-3.5 h-3.5" />
                  <span>Tải thủ công (.exe)</span>
                </button>

                <button
                  onClick={handleOpenReleasePage}
                  className="py-2 px-3 rounded-xl bg-white/[0.05] hover:bg-white/[0.1] border border-white/[0.08] text-xs font-medium text-zinc-300 hover:text-white flex items-center justify-center gap-1.5 cursor-pointer transition-colors"
                  title="Xem thông tin chi tiết trên GitHub Releases"
                >
                  <ExternalLink className="w-3.5 h-3.5" />
                  <span>GitHub</span>
                </button>
              </div>
            </>
          ) : (
            <div className="text-center py-2 text-xs text-zinc-400">
              Vui lòng không tắt ứng dụng trong lúc đang cập nhật...
            </div>
          )}
        </div>

        {!isDownloading && !isMandatory && (
          <div className="text-center mt-3">
            <button
              onClick={handleDismiss}
              className="text-xs text-zinc-500 hover:text-zinc-300 cursor-pointer transition-colors"
            >
              Để sau (Nhắc tôi ở bản build kế tiếp)
            </button>
          </div>
        )}
        {!isDownloading && isMandatory && (
          <div className="text-center mt-3">
            <p className="text-[11px] text-rose-400">
              Bản cập nhật này bắt buộc để đảm bảo an toàn và tính năng đồng bộ.
            </p>
          </div>
        )}
      </div>
    </div>
  );
};
