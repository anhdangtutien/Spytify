import React from 'react';
import { X } from 'lucide-react';
import { Track } from '../types';

interface ConnectModalProps {
  isOpen: boolean;
  onClose: () => void;
  isHostOnline: boolean;
  hostName: string;
  playbackTarget?: 'desktop';
  onSelectTarget?: (target: 'desktop') => void;
  onDisconnect: () => void;
  currentTrack: Track | null;
  isPlaying: boolean;
  accentColor: string;
  themeMode: 'dark' | 'light';
  language: string;
  isTauriApp?: boolean;
  isConnectHostActive?: boolean;
  onToggleConnectHost?: () => void;
  isClientConnected?: boolean;
  onReconnectClient?: () => void;
  onOpenFullRemote?: () => void;
}

export const ConnectModal: React.FC<ConnectModalProps> = ({
  isOpen,
  onClose,
  isHostOnline,
  hostName,
  onSelectTarget,
  onDisconnect,
  currentTrack,
  language,
  themeMode,
  isTauriApp = false,
  isConnectHostActive = false,
  onToggleConnectHost,
  isClientConnected = false,
  onReconnectClient,
  onOpenFullRemote,
}) => {
  if (!isOpen) return null;

  const isLight = themeMode === 'light';
  const isVi = language === 'vi';

  return (
    <div
      className="fixed inset-0 z-[120] flex items-end sm:items-center justify-center p-0 sm:p-4 bg-black/75 backdrop-blur-sm animate-in fade-in duration-150"
      onClick={onClose}
    >
      <div
        className={`w-full sm:max-w-md rounded-t-3xl sm:rounded-2xl p-5 sm:p-6 shadow-2xl border ${
          isLight
            ? 'bg-white text-slate-900 border-slate-200'
            : 'bg-[#111115] text-white border-white/[0.08]'
        }`}
        onClick={(e) => e.stopPropagation()}
      >
        {/* Header */}
        <div
          className={`flex items-start justify-between pb-3.5 mb-4 border-b ${
            isLight ? 'border-slate-200' : 'border-white/[0.07]'
          }`}
        >
          <div>
            <h3 className="text-sm font-semibold tracking-tight">
              {isVi ? 'Chế độ Remote' : 'Spytify Remote'}
            </h3>
            <p className={`text-xs mt-0.5 ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
              {isVi ? 'Điều khiển phát nhạc từ xa trên máy tính' : 'Remote playback control for Desktop'}
            </p>
          </div>
          <button
            type="button"
            onClick={onClose}
            className={`p-1.5 rounded-lg transition-colors cursor-pointer ${
              isLight
                ? 'text-slate-400 hover:text-slate-700 hover:bg-slate-100'
                : 'text-zinc-500 hover:text-white hover:bg-white/[0.08]'
            }`}
          >
            <X className="w-4 h-4" />
          </button>
        </div>

        {/* Current Track Card */}
        {currentTrack && (
          <div
            className={`p-3 rounded-xl mb-3 flex items-center gap-3 border ${
              isLight
                ? 'bg-slate-50 border-slate-200'
                : 'bg-white/[0.03] border-white/[0.07]'
            }`}
          >
            <div className="w-10 h-10 rounded-lg overflow-hidden flex-shrink-0 bg-zinc-800 border border-white/[0.08] flex items-center justify-center text-xs font-semibold text-zinc-400">
              {currentTrack.cover_art ? (
                <img src={currentTrack.cover_art} alt="" className="w-full h-full object-cover" />
              ) : (
                <span>{(currentTrack.title || 'S').charAt(0).toUpperCase()}</span>
              )}
            </div>
            <div className="min-w-0 flex-1">
              <p className="text-xs font-semibold truncate">{currentTrack.title}</p>
              <p className={`text-[11px] truncate ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                {currentTrack.artist}
              </p>
            </div>
            <span
              className={`text-[10px] font-medium px-2 py-0.5 rounded-md border shrink-0 ${
                isLight
                  ? 'bg-slate-100 border-slate-200 text-slate-600'
                  : 'bg-white/[0.05] border-white/[0.08] text-zinc-300'
              }`}
            >
              Desktop
            </span>
          </div>
        )}

        {/* Host / Client Device Status */}
        <div className="space-y-3 mb-4">
          {isTauriApp ? (
            <>
              <div
                className={`w-full p-3.5 rounded-xl border flex items-center justify-between gap-3 ${
                  isLight
                    ? 'bg-slate-50 border-slate-200'
                    : 'bg-white/[0.03] border-white/[0.07]'
                }`}
              >
                <div className="flex items-center gap-3 min-w-0">
                  <span
                    className={`w-2 h-2 rounded-full shrink-0 ${
                      isConnectHostActive ? 'bg-emerald-400' : 'bg-zinc-600'
                    }`}
                  />
                  <div className="min-w-0">
                    <div className="flex items-center gap-2">
                      <span className="text-xs font-semibold truncate">
                        {hostName || 'Spytify Desktop'}
                      </span>
                      <span
                        className={`text-[11px] font-medium ${
                          isConnectHostActive ? 'text-emerald-400' : 'text-zinc-500'
                        }`}
                      >
                        {isConnectHostActive
                          ? isVi
                            ? '· Đang bật'
                            : '· Active'
                          : isVi
                          ? '· Đang tắt'
                          : '· Off'}
                      </span>
                    </div>
                    <p className={`text-[11px] truncate mt-0.5 ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                      {isVi
                        ? 'Phát nhạc trên máy tính và cho phép điện thoại điều khiển từ xa'
                        : 'Play on PC speakers and allow phone remote control'}
                    </p>
                  </div>
                </div>
              </div>

              {onToggleConnectHost && (
                <button
                  type="button"
                  onClick={onToggleConnectHost}
                  className={`w-full py-2.5 px-4 rounded-xl text-xs font-semibold transition-colors cursor-pointer border ${
                    isConnectHostActive
                      ? 'bg-red-500/10 hover:bg-red-500/15 border-red-500/25 text-red-400'
                      : isLight
                      ? 'bg-slate-900 hover:bg-slate-800 border-slate-900 text-white'
                      : 'bg-white hover:bg-zinc-200 border-white text-zinc-950'
                  }`}
                >
                  {isConnectHostActive
                    ? isVi
                      ? 'Tắt chế độ Remote'
                      : 'Turn Off Remote'
                    : isVi
                    ? 'Bật chế độ Remote'
                    : 'Enable Remote Mode'}
                </button>
              )}
            </>
          ) : (
            <>
              <div
                onClick={() => {
                  onSelectTarget?.('desktop');
                }}
                className={`w-full p-3.5 rounded-xl border text-left flex items-center justify-between gap-3 transition-colors ${
                  isHostOnline ? 'cursor-pointer' : 'opacity-75'
                } ${
                  isLight
                    ? 'bg-slate-50 border-slate-200 hover:border-slate-300'
                    : 'bg-white/[0.03] border-white/[0.07] hover:border-white/[0.14]'
                }`}
              >
                <div className="flex items-center gap-3 min-w-0">
                  <span
                    className={`w-2 h-2 rounded-full shrink-0 ${
                      isHostOnline ? 'bg-emerald-400' : 'bg-zinc-600'
                    }`}
                  />
                  <div className="min-w-0">
                    <div className="flex items-center gap-2">
                      <span className="text-xs font-semibold truncate">
                        {hostName || 'Spytify Desktop'}
                      </span>
                      <span
                        className={`text-[11px] font-medium ${
                          isHostOnline ? 'text-emerald-400' : 'text-zinc-500'
                        }`}
                      >
                        {isHostOnline
                          ? isVi
                            ? '· Trực tuyến'
                            : '· Online'
                          : isVi
                          ? '· Ngoại tuyến'
                          : '· Offline'}
                      </span>
                    </div>
                    <p className={`text-[11px] truncate mt-0.5 ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                      {isVi
                        ? 'Phát ra loa máy tính (dùng điện thoại điều khiển)'
                        : 'Plays on PC speakers (controlled from phone)'}
                    </p>
                  </div>
                </div>

                {isHostOnline && (
                  <span className="text-[11px] font-medium text-emerald-400 shrink-0">
                    {isVi ? 'Đang kết nối' : 'Connected'}
                  </span>
                )}
              </div>

              <div className="flex flex-wrap items-center gap-2">
                {onOpenFullRemote && (
                  <button
                    type="button"
                    onClick={onOpenFullRemote}
                    className={`flex-1 py-2.5 px-4 rounded-xl text-xs font-semibold transition-colors cursor-pointer ${
                      isLight
                        ? 'bg-slate-900 hover:bg-slate-800 text-white'
                        : 'bg-white hover:bg-zinc-200 text-zinc-950'
                    }`}
                  >
                    {isVi ? 'Mở bảng điều khiển Remote' : 'Open Full Remote'}
                  </button>
                )}
                {onReconnectClient && (
                  <button
                    type="button"
                    onClick={onReconnectClient}
                    className={`py-2.5 px-3.5 rounded-xl border text-xs font-medium transition-colors cursor-pointer ${
                      isLight
                        ? 'bg-slate-100 hover:bg-slate-200 border-slate-200 text-slate-700'
                        : 'bg-white/[0.06] hover:bg-white/[0.12] border-white/[0.08] text-zinc-200'
                    }`}
                  >
                    {isVi ? 'Kết nối lại' : 'Reconnect'}
                  </button>
                )}
              </div>
            </>
          )}
        </div>

        {/* Quiet Info Note */}
        <div
          className={`p-3 rounded-xl mb-3.5 border text-[11px] leading-relaxed ${
            isLight
              ? 'bg-slate-50 border-slate-200 text-slate-600'
              : 'bg-white/[0.02] border-white/[0.06] text-zinc-400'
          }`}
        >
          {isVi
            ? 'Chế độ Remote dùng để điều khiển phát nhạc trên máy tính từ xa. Trên điện thoại, bạn nghe nhạc trực tiếp qua Bot Spy Jam trong phòng thoại (/p, /pa).'
            : 'Remote mode controls Spytify Desktop playback. On mobile, listen directly via the Spy Jam Bot in voice channels (/p, /pa).'}
        </div>

        {/* Footer */}
        <div
          className={`flex items-center justify-between pt-2.5 border-t text-[11px] ${
            isLight ? 'border-slate-200 text-slate-500' : 'border-white/[0.07] text-zinc-500'
          }`}
        >
          <span>
            {isVi ? 'Tự động đồng bộ bài hát và tiến độ giây' : 'Syncs track & playback position'}
          </span>
          {(!isTauriApp || isClientConnected) && (
            <button
              type="button"
              onClick={onDisconnect}
              className="text-red-400 hover:underline cursor-pointer font-medium"
            >
              {isVi ? 'Ngắt kết nối' : 'Disconnect'}
            </button>
          )}
        </div>
      </div>
    </div>
  );
};
