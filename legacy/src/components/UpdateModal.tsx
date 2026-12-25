import React, { useState, useEffect } from 'react';
import { X, Sparkles, Download, ExternalLink, Calendar, CheckCircle2, Loader2, ArrowDownCircle, AlertCircle, Wrench } from 'lucide-react';
import { openSafeExternalUrl } from '../utils/safeExternalUrl';
import { invoke } from '@tauri-apps/api/core';
import { listen } from '@tauri-apps/api/event';
import { UpdateInfo, dismissUpdate, dismissUpdateForSession } from '../services/updater';
import { LanguageCode, pickLang } from '../locales/i18n';

interface UpdateModalProps {
  isOpen: boolean;
  updateInfo: UpdateInfo | null;
  onClose: () => void;
  accentColor?: string;
  isMandatory?: boolean;
  language?: LanguageCode;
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
  language = 'vi',
}) => {
  const isVi = language === 'vi';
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
        setStatusText(isVi ? 'Tải xong! Đang khởi chạy trình cài đặt...' : 'Download complete! Launching installer...');
      } else {
        setStatusText(
          isVi
            ? `Đang tải dữ liệu: ${event.payload.downloaded_mb} MB / ${event.payload.total_mb} MB (${event.payload.percentage}%)`
            : `Downloading: ${event.payload.downloaded_mb} MB / ${event.payload.total_mb} MB (${event.payload.percentage}%)`
        );
      }
    }).then(fn => {
      unlisten = fn;
    });

    return () => {
      if (unlisten) unlisten();
    };
  }, [isOpen, isVi]);

  if (!isOpen || !updateInfo) return null;

  const isRepair = Boolean(updateInfo.isRepair);
  const effectiveMandatory = Boolean(isMandatory && !isRepair);

  const handleDismiss = () => {
    if (isDownloading) return; // Prevent dismissing while active download is in progress
    if (updateInfo && !isRepair) {
      dismissUpdateForSession(updateInfo);
    }
    onClose();
  };

  const handleSkipVersionPermanently = () => {
    if (isDownloading) return;
    if (updateInfo && !isRepair) {
      dismissUpdate(updateInfo);
    }
    onClose();
  };

  const handleAutoUpdate = async () => {
    if (isDownloading) return;
    setErrorText(null);
    setIsDownloading(true);
    setStatusText(isVi ? 'Đang kết nối tới máy chủ cập nhật...' : 'Connecting to update server...');

    try {
      if (updateInfo.patchId) {
        localStorage.setItem('spytify_applied_patch_id', updateInfo.patchId);
      }
      if (updateInfo.publishedAt) {
        localStorage.setItem('spytify_applied_patch_time', updateInfo.publishedAt);
      }
      if (updateInfo.isHotfix && updateInfo.version) {
        const cleanVer = updateInfo.version.replace(/^v/i, '').trim();
        if (cleanVer) {
          localStorage.setItem(`spytify_installed_at_${cleanVer}`, String(Date.now()));
        }
      }
      await invoke('download_and_install_update', {
        downloadUrl: updateInfo.downloadUrl,
      });
    } catch (err: any) {
      console.error('Failed to auto update:', err);
      setIsDownloading(false);
      setErrorText(
        typeof err === 'string'
          ? err
          : isVi
          ? 'Không thể tự động cập nhật. Bạn có thể chọn tải thủ công.'
          : 'Auto-update failed. You can download manually instead.'
      );
    }
  };

  const handleManualDownload = async () => {
    if (updateInfo && !isRepair) {
      dismissUpdate(updateInfo);
    }
    try {
      await openSafeExternalUrl(updateInfo.downloadUrl);
    } catch {
      window.open(updateInfo.downloadUrl, '_blank');
    }
  };

  const handleOpenReleasePage = async () => {
    try {
      await openSafeExternalUrl(updateInfo.releaseUrl);
    } catch {
      window.open(updateInfo.releaseUrl, '_blank');
    }
  };

  const formattedDate = updateInfo.publishedAt
    ? new Date(updateInfo.publishedAt).toLocaleString(isVi ? 'vi-VN' : 'en-US', {
        dateStyle: 'medium',
        timeStyle: 'short',
      })
    : '';

  return (
    <div className="fixed inset-0 z-[140] flex items-center justify-center bg-black/80 backdrop-blur-md p-4 animate-in fade-in duration-150">
      <div className="w-full max-w-md bg-[#0e0e0e] border border-white/[0.08] rounded-2xl p-6 shadow-[0_24px_64px_rgba(0,0,0,0.85)] relative text-white">
        {/* Close Button */}
        {!isDownloading && !effectiveMandatory && (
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
            className={`w-10 h-10 rounded-xl flex items-center justify-center flex-shrink-0 border ${
              isRepair
                ? 'border-sky-400/25 bg-sky-500/10 text-sky-300'
                : 'border-white/[0.08] bg-white/[0.05] text-zinc-200'
            }`}
          >
            {isRepair ? <Wrench className="w-4 h-4" /> : <Sparkles className="w-4 h-4" />}
          </div>
          <div className="min-w-0">
            <div className="flex items-center gap-2">
              <span
                className={`px-2 py-0.5 rounded-md text-[10px] font-semibold border ${
                  isRepair
                    ? 'bg-sky-500/15 text-sky-300 border-sky-500/30'
                    : updateInfo.isHotfix
                    ? 'bg-amber-500/15 text-amber-300 border-amber-500/30'
                    : effectiveMandatory
                    ? 'bg-red-500/15 text-red-400 border-red-500/30'
                    : 'bg-white/10 text-zinc-200 border-white/15'
                }`}
              >
                {isRepair
                  ? pickLang(language, {
                      vi: 'Sửa & Cài lại',
                      en: 'Repair & Reinstall',
                      ja: '修復・再インストール',
                      zh: '修复并重装',
                      ko: '복구 및 재설치',
                    })
                  : updateInfo.isHotfix
                  ? 'Hotfix'
                  : effectiveMandatory
                  ? isVi
                    ? 'Bắt buộc cập nhật'
                    : 'Required Update'
                  : isVi
                  ? 'Bản mới'
                  : 'New Release'}
              </span>
              <span className="text-xs font-medium text-zinc-400">{updateInfo.version}</span>
            </div>
            <h3 className="text-[15px] font-semibold tracking-tight mt-1 text-white">
              {isRepair
                ? pickLang(language, {
                    vi: `Sửa lỗi & cài lại Spytify ${updateInfo.version}`,
                    en: `Repair & Reinstall Spytify ${updateInfo.version}`,
                    ja: `Spytify ${updateInfo.version} を修復・再インストール`,
                    zh: `修复并重装 Spytify ${updateInfo.version}`,
                    ko: `Spytify ${updateInfo.version} 복구 및 재설치`,
                  })
                : updateInfo.name ||
                  (updateInfo.isHotfix
                    ? isVi
                      ? `Bản vá lỗi cho Spytify ${updateInfo.version}`
                      : `Hotfix for Spytify ${updateInfo.version}`
                    : isVi
                    ? 'Đã có bản cập nhật Spytify mới'
                    : 'A new Spytify update is available')}
            </h3>
            {formattedDate && (
              <p className="text-xs text-zinc-500 flex items-center gap-1.5 mt-0.5">
                <Calendar className="w-3 h-3 text-zinc-500" />
                <span>
                  {isRepair
                    ? pickLang(language, {
                        vi: 'Bản dựng',
                        en: 'Build',
                        ja: 'ビルド',
                        zh: '构建',
                        ko: '빌드',
                      })
                    : isVi
                    ? 'Phát hành'
                    : 'Released'}
                  : {formattedDate}
                </span>
              </p>
            )}
          </div>
        </div>

        {/* Release Notes / Description */}
        <div className="my-3 p-3.5 rounded-xl bg-white/[0.025] border border-white/[0.07] max-h-40 overflow-y-auto font-sans text-xs text-zinc-300 leading-relaxed no-scrollbar">
          <p className="font-semibold text-xs text-zinc-200 mb-1.5 flex items-center gap-1.5">
            <CheckCircle2 className={`w-3.5 h-3.5 ${isRepair ? 'text-sky-400' : 'text-emerald-400'}`} />
            <span>
              {isRepair
                ? pickLang(language, {
                    vi: 'Kiểm tra & cài đặt lại ứng dụng',
                    en: 'Force Download & Reinstall Details',
                    ja: '修復と再インストールの詳細',
                    zh: '强制重装说明',
                    ko: '복구 및 재설치 안내',
                  })
                : isVi
                ? 'Nội dung bản cập nhật'
                : 'Release Notes'}
            </span>
          </p>
          {isRepair ? (
            <div className="space-y-2 text-zinc-400 text-xs">
              <p>
                {pickLang(language, {
                  vi: 'Spytify sẽ tải lại bộ cài mới nhất từ GitHub và cài đè lên ứng dụng để áp dụng bản vá ngầm hoặc khắc phục lỗi file. Playlist, tài khoản, cài đặt và nhạc đã tải vẫn được giữ nguyên.',
                  en: 'Spytify will force re-download the latest installer from GitHub and reinstall over the current app to apply silent hotfixes or repair corrupted files. Your playlists, account, settings, and downloaded tracks remain intact.',
                  ja: 'GitHubから最新インストーラーを強制的に再ダウンロードして上書き再インストールし、パッチ適用や破損ファイルを修復します。プレイリスト、アカウント、設定、保存済み楽曲はそのまま保持されます。',
                  zh: 'Spytify 将从 GitHub 强制重新下载最新安装包并覆盖安装，以应用静默补丁或修复异常文件。您的歌单、账号、设置和已下载音乐都会完整保留。',
                  ko: 'GitHub에서 최신 설치 프로그램을 강제로 다시 다운로드하여 덮어쓰기 설치하며, 핫픽스 적용 및 손상된 앱 파일을 복구합니다. 재생목록, 계정, 설정 및 다운로드한 음악은 그대로 유지됩니다.',
                })}
              </p>
              {updateInfo.notes && (
                <div className="pt-2 border-t border-white/[0.06] whitespace-pre-wrap text-zinc-400">
                  {updateInfo.notes}
                </div>
              )}
            </div>
          ) : (
            <div className="whitespace-pre-wrap text-zinc-400 text-xs">
              {updateInfo.notes
                ? updateInfo.notes
                : isVi
                ? 'Bản cập nhật tối ưu hóa hiệu năng, cải tiến giao diện và sửa các lỗi phát sinh gần đây.'
                : 'Performance improvements, UI refinements, and recent bug fixes.'}
            </div>
          )}
        </div>

        {/* Download Progress Bar (When Auto Updating) */}
        {isDownloading && (
          <div className="my-4 p-4 rounded-xl bg-white/[0.03] border border-white/[0.08] space-y-2.5 animate-in fade-in duration-150">
            <div className="flex items-center justify-between text-xs">
              <span className="text-white font-medium flex items-center gap-2">
                <Loader2 className="w-4 h-4 animate-spin text-emerald-400" />
                <span>{statusText || (isVi ? 'Đang tải bản cập nhật...' : 'Downloading update...')}</span>
              </span>
              <span className="font-semibold text-white text-sm tabular-nums">{progress.percentage}%</span>
            </div>

            <div className="w-full bg-white/[0.06] rounded-full h-2 overflow-hidden">
              <div
                className="h-full rounded-full transition-all duration-200"
                style={{
                  width: `${progress.percentage}%`,
                  backgroundColor: accentColor,
                }}
              />
            </div>

            <p className="text-[11px] text-zinc-500 tabular-nums">
              {progress.total_mb !== '0'
                ? isVi
                  ? `Đã tải ${progress.downloaded_mb} MB / ${progress.total_mb} MB`
                  : `Downloaded ${progress.downloaded_mb} MB / ${progress.total_mb} MB`
                : isVi
                ? 'Đang chuẩn bị gói cập nhật...'
                : 'Preparing update package...'}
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
                <span>
                  {isRepair
                    ? pickLang(language, {
                        vi: 'Tải lại & Cài đè ngay',
                        en: 'Force Download & Reinstall',
                        ja: '再ダウンロードして上書き修復',
                        zh: '强制重下并覆盖安装',
                        ko: '다시 다운로드 및 재설치',
                      })
                    : updateInfo.isHotfix
                    ? isVi
                      ? 'Cập nhật bản vá tự động ngay'
                      : 'Install Hotfix Now'
                    : isVi
                    ? 'Cập nhật tự động ngay trên App'
                    : 'Update Automatically Now'}
                </span>
              </button>

              <div className="flex items-center gap-2 pt-0.5">
                {/* SECONDARY: MANUAL BROWSER DOWNLOAD */}
                <button
                  onClick={handleManualDownload}
                  className="flex-1 py-2 px-3 rounded-xl bg-white/[0.05] hover:bg-white/[0.1] border border-white/[0.08] text-xs font-medium text-zinc-300 hover:text-white flex items-center justify-center gap-1.5 cursor-pointer transition-colors"
                  title={isVi ? 'Tải trình cài đặt qua trình duyệt web' : 'Download installer via browser'}
                >
                  <Download className="w-3.5 h-3.5" />
                  <span>{isVi ? 'Tải thủ công' : 'Manual Download'}</span>
                </button>

                <button
                  onClick={handleOpenReleasePage}
                  className="py-2 px-3 rounded-xl bg-white/[0.05] hover:bg-white/[0.1] border border-white/[0.08] text-xs font-medium text-zinc-300 hover:text-white flex items-center justify-center gap-1.5 cursor-pointer transition-colors"
                  title={isVi ? 'Xem thông tin chi tiết trên GitHub Releases' : 'View details on GitHub Releases'}
                >
                  <ExternalLink className="w-3.5 h-3.5" />
                  <span>GitHub</span>
                </button>
              </div>
            </>
          ) : (
            <div className="text-center py-2 text-xs text-zinc-400">
              {isVi ? 'Vui lòng không tắt ứng dụng trong lúc đang cập nhật...' : 'Please keep the app open while updating...'}
            </div>
          )}
        </div>

        {!isDownloading && !effectiveMandatory && (
          <div className="mt-3 flex flex-wrap items-center justify-center gap-x-4 gap-y-1.5">
            <button
              onClick={handleDismiss}
              className="text-xs text-zinc-400 hover:text-zinc-200 cursor-pointer transition-colors"
            >
              {isRepair
                ? pickLang(language, {
                    vi: 'Hủy',
                    en: 'Cancel',
                    ja: 'キャンセル',
                    zh: '取消',
                    ko: '취소',
                  })
                : pickLang(language, {
                    vi: 'Bỏ qua lần này',
                    en: 'Skip for now',
                    ja: '今回はスキップ',
                    zh: '本次跳过',
                    ko: '이번에는 건너뛰기',
                  })}
            </button>
            {!isRepair && (
              <>
                <span className="text-zinc-700 text-[10px]">•</span>
                <button
                  onClick={handleSkipVersionPermanently}
                  className="text-[11px] text-zinc-500 hover:text-zinc-300 cursor-pointer transition-colors"
                >
                  {pickLang(language, {
                    vi: 'Bỏ qua phiên bản này',
                    en: 'Skip this version',
                    ja: 'このバージョンをスキップ',
                    zh: '跳过此版本',
                    ko: '이 버전 건너뛰기',
                  })}
                </button>
              </>
            )}
          </div>
        )}
        {!isDownloading && effectiveMandatory && (
          <div className="text-center mt-3">
            <p className="text-[11px] text-rose-400">
              {isVi
                ? 'Bản cập nhật này bắt buộc để đảm bảo an toàn và tính năng đồng bộ.'
                : 'This update is required for security and sync compatibility.'}
            </p>
          </div>
        )}
      </div>
    </div>
  );
};
