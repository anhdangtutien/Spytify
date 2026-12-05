import React from 'react';
import { Laptop, Radio, Volume2, X, RefreshCw, Smartphone } from 'lucide-react';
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
      className="fixed inset-0 z-[120] flex items-end sm:items-center justify-center p-0 sm:p-4 bg-black/75 backdrop-blur-sm animate-in fade-in duration-200"
      onClick={onClose}
    >
      <div
        className={`w-full sm:max-w-md rounded-t-3xl sm:rounded-2xl p-5 sm:p-6 shadow-2xl transition-all border ${
          isLight ? 'bg-white text-slate-900 border-slate-200' : 'bg-[#0e0e14] text-white border-[#222230]'
        }`}
        onClick={(e) => e.stopPropagation()}
      >
        {/* Header */}
        <div className="flex items-center justify-between pb-3 mb-4 border-b border-white/10">
          <div className="flex items-center gap-2">
            <Radio className="w-5 h-5 text-emerald-400 animate-pulse" />
            <h3 className="text-base font-bold tracking-tight">
              {isVi ? 'Chế độ Remote (Điều khiển từ xa)' : 'Spytify Remote Mode'}
            </h3>
          </div>
          <button
            onClick={onClose}
            className="p-1 rounded-full text-zinc-400 hover:text-white hover:bg-white/10 transition-colors cursor-pointer"
          >
            <X className="w-4 h-4" />
          </button>
        </div>

        {/* Current status banner */}
        {currentTrack && (
          <div className={`p-3 rounded-xl mb-4 flex items-center gap-3 border ${
            isLight ? 'bg-slate-50 border-slate-200' : 'bg-[#14141e] border-white/5'
          }`}>
            <div className="w-10 h-10 rounded-lg overflow-hidden flex-shrink-0 bg-black/40">
              {currentTrack.cover_art ? (
                <img src={currentTrack.cover_art} alt="" className="w-full h-full object-cover" />
              ) : (
                <div className="w-full h-full flex items-center justify-center text-xs">🎵</div>
              )}
            </div>
            <div className="min-w-0 flex-1">
              <p className="text-xs font-bold truncate">{currentTrack.title}</p>
              <p className="text-[11px] text-zinc-400 truncate">{currentTrack.artist}</p>
            </div>
            <div className="text-[10px] font-mono px-2 py-0.5 rounded bg-emerald-500/10 text-emerald-400 border border-emerald-500/20 font-bold shrink-0">
              ON DESKTOP
            </div>
          </div>
        )}

        {/* Remote-Only Host Card */}
        <div className="space-y-3 mb-4">
          {isTauriApp ? (
            <>
              <div
                className={`w-full p-3.5 rounded-xl border flex items-center justify-between transition-all ${
                  isConnectHostActive
                    ? 'border-emerald-500/60 bg-emerald-500/10 shadow-lg'
                    : isLight
                    ? 'border-slate-200 bg-slate-50'
                    : 'border-white/10 bg-white/5'
                }`}
              >
                <div className="flex items-center gap-3.5 min-w-0">
                  <div className={`w-10 h-10 rounded-xl flex items-center justify-center shrink-0 ${
                    isConnectHostActive
                      ? 'bg-emerald-500 text-black shadow-md shadow-emerald-500/30'
                      : 'bg-white/10 text-zinc-300'
                  }`}>
                    <Laptop className="w-5 h-5" />
                  </div>
                  <div className="min-w-0">
                    <div className="flex items-center gap-2">
                      <span className="text-xs font-bold truncate">
                        {hostName || 'Spytify Desktop'}
                      </span>
                      {isConnectHostActive ? (
                        <span className="inline-flex items-center gap-1 text-[10px] font-semibold text-emerald-400">
                          <span className="w-2 h-2 rounded-full bg-emerald-400 shadow-sm shadow-emerald-400 animate-pulse" />
                          {isVi ? 'Đang bật Remote' : 'Remote Active'}
                        </span>
                      ) : (
                        <span className="text-[10px] text-zinc-500">
                          ({isVi ? 'Đang tắt' : 'Inactive'})
                        </span>
                      )}
                    </div>
                    <p className="text-[11px] text-zinc-400 truncate mt-0.5">
                      {isVi
                        ? 'Phát nhạc trên máy tính — Cho phép điện thoại điều khiển từ xa'
                        : 'Play on PC speakers — Allow phone remote control'}
                    </p>
                  </div>
                </div>
              </div>

              {onToggleConnectHost && (
                <button
                  type="button"
                  onClick={onToggleConnectHost}
                  className={`w-full py-2.5 px-4 rounded-xl text-xs font-bold transition-all cursor-pointer border ${
                    isConnectHostActive
                      ? 'bg-emerald-500/15 text-emerald-400 border-emerald-500/40 hover:bg-emerald-500/25'
                      : 'bg-emerald-500 text-black border-emerald-400 hover:bg-emerald-400 shadow-md shadow-emerald-500/20'
                  }`}
                >
                  {isConnectHostActive
                    ? (isVi ? 'Đang bật • Tắt Remote' : 'Active • Turn Off Remote')
                    : (isVi ? 'Bật chế độ Remote' : 'Enable Remote Mode')}
                </button>
              )}
            </>
          ) : (
            <>
              <div
                onClick={() => {
                  onSelectTarget?.('desktop');
                }}
                className={`w-full p-3.5 rounded-xl border text-left flex items-center justify-between transition-all ${
                  isHostOnline
                    ? 'border-emerald-500/60 bg-emerald-500/10 shadow-lg cursor-pointer'
                    : 'border-white/10 bg-white/5 opacity-75'
                }`}
              >
                <div className="flex items-center gap-3.5 min-w-0">
                  <div className={`w-10 h-10 rounded-xl flex items-center justify-center shrink-0 ${
                    isHostOnline
                      ? 'bg-emerald-500 text-black shadow-md shadow-emerald-500/30'
                      : 'bg-white/10 text-zinc-300'
                  }`}>
                    <Laptop className="w-5 h-5" />
                  </div>
                  <div className="min-w-0">
                    <div className="flex items-center gap-2">
                      <span className="text-xs font-bold truncate">
                        {hostName || 'Spytify Desktop'}
                      </span>
                      {isHostOnline ? (
                        <span className="inline-flex items-center gap-1 text-[10px] font-semibold text-emerald-400">
                          <span className="w-2 h-2 rounded-full bg-emerald-400 shadow-sm shadow-emerald-400 animate-pulse" />
                          {isVi ? 'Trực tuyến' : 'Online'}
                        </span>
                      ) : (
                        <span className="text-[10px] text-zinc-500">
                          ({isVi ? 'Ngoại tuyến' : 'Offline'})
                        </span>
                      )}
                    </div>
                    <p className="text-[11px] text-zinc-400 truncate mt-0.5">
                      {isVi
                        ? 'Phát ra loa máy tính (Dùng điện thoại làm điều khiển từ xa)'
                        : 'Plays on PC speakers (Phone acts as remote control)'}
                    </p>
                  </div>
                </div>

                {isHostOnline && (
                  <div className="flex items-center gap-1 text-emerald-400 text-xs font-bold pl-2 shrink-0">
                    <Volume2 className="w-4 h-4 animate-bounce" />
                    <span className="hidden sm:inline">{isVi ? 'Đang điều khiển' : 'Controlling'}</span>
                  </div>
                )}
              </div>

              <div className="flex flex-wrap items-center gap-2">
                {onOpenFullRemote && (
                  <button
                    type="button"
                    onClick={onOpenFullRemote}
                    className="flex-1 py-2.5 px-4 rounded-xl bg-emerald-500 hover:bg-emerald-400 text-black text-xs font-bold flex items-center justify-center gap-2 transition-all cursor-pointer shadow-md shadow-emerald-500/20"
                  >
                    <Smartphone className="w-4 h-4" />
                    <span>{isVi ? 'Mở bảng điều khiển Remote' : 'Open Full Remote'}</span>
                  </button>
                )}
                {onReconnectClient && (
                  <button
                    type="button"
                    onClick={onReconnectClient}
                    className="py-2.5 px-3.5 rounded-xl bg-white/5 hover:bg-white/10 border border-white/10 text-xs font-semibold text-zinc-200 flex items-center justify-center gap-1.5 transition-colors cursor-pointer"
                  >
                    <RefreshCw className="w-3.5 h-3.5" />
                    <span>{isVi ? 'Kết nối lại' : 'Reconnect'}</span>
                  </button>
                )}
              </div>
            </>
          )}
        </div>

        {/* Info Note Box */}
        <div className={`p-3 rounded-xl mb-4 flex items-start gap-2.5 border text-[11px] leading-relaxed ${
          isLight
            ? 'bg-emerald-50 border-emerald-200 text-emerald-900'
            : 'bg-emerald-500/5 border-emerald-500/20 text-zinc-300'
        }`}>
          <Radio className="w-4 h-4 text-emerald-400 shrink-0 mt-0.5" />
          <p>
            {isVi
              ? 'Chế độ Connect chỉ hoạt động như điều khiển từ xa (Remote) cho máy tính. Trên điện thoại, bạn nghe nhạc trực tiếp thông qua Bot Spy Jam trong phòng thoại (/p, /pa).'
              : 'Connect operates exclusively as a Remote Control for Spytify Desktop. On mobile, listen directly via the Spy Jam Bot in voice channels (/p, /pa).'}
          </p>
        </div>

        {/* Footer info */}
        <div className="flex items-center justify-between pt-2 border-t border-white/5 text-[11px] text-zinc-400">
          <span>
            {isVi
              ? 'Tự động đồng bộ tiến độ giây và bài hát'
              : 'Auto-syncs track and playback position'}
          </span>
          {(!isTauriApp || isClientConnected) && (
            <button
              type="button"
              onClick={onDisconnect}
              className="text-rose-400 hover:underline cursor-pointer"
            >
              {isVi ? 'Ngắt kết nối' : 'Disconnect'}
            </button>
          )}
        </div>
      </div>
    </div>
  );
};
