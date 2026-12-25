import React from 'react';
import {
  X,
  Sliders,
  Radio,
  Music,
  RotateCcw,
  Upload,
  Trash2,
  Check,
} from 'lucide-react';
import { LanguageCode, pickLang } from '../../locales/i18n';
import { normalizeAvatarImage } from '../../utils/profileImage';

export interface BotCustomizerModalProps {
  isOpen: boolean;
  isLight: boolean;
  language: LanguageCode;
  editingBotTargetId: string | null;
  isServerOwner: boolean;
  baseBotIds: Set<string>;
  demandMusicBotsCount: number;
  botDraftType: 'station' | 'demand';
  setBotDraftType: (val: 'station' | 'demand') => void;
  botDraftName: string;
  setBotDraftName: (val: string) => void;
  botDraftTag: string;
  setBotDraftTag: (val: string) => void;
  botDraftListening: string;
  setBotDraftListening: (val: string) => void;
  botDraftStreamUrl: string;
  setBotDraftStreamUrl: (val: string) => void;
  botDraftBackupUrls: string;
  setBotDraftBackupUrls: (val: string) => void;
  botDraftIsLoopSingle: boolean;
  setBotDraftIsLoopSingle: (val: boolean) => void;
  botDraftAvatar: string;
  setBotDraftAvatar: (val: string) => void;
  renderAvatarContent: (name: string, avatar?: string | null) => React.ReactNode;
  onClose: () => void;
  onSubmit: (e: React.FormEvent) => void;
  onDeleteBot: (botId: string, botName: string) => void;
}

export const BotCustomizerModal: React.FC<BotCustomizerModalProps> = ({
  isOpen,
  isLight,
  language,
  editingBotTargetId,
  isServerOwner,
  baseBotIds,
  demandMusicBotsCount,
  botDraftType,
  setBotDraftType,
  botDraftName,
  setBotDraftName,
  botDraftTag,
  setBotDraftTag,
  botDraftListening,
  setBotDraftListening,
  botDraftStreamUrl,
  setBotDraftStreamUrl,
  botDraftBackupUrls,
  setBotDraftBackupUrls,
  botDraftIsLoopSingle,
  setBotDraftIsLoopSingle,
  botDraftAvatar,
  setBotDraftAvatar,
  renderAvatarContent,
  onClose,
  onSubmit,
  onDeleteBot,
}) => {
  if (!isOpen) return null;

  return (
    <div className="fixed inset-0 z-[65] flex items-center justify-center bg-black/80 backdrop-blur-md p-4 animate-in fade-in duration-200">
      <form
        onSubmit={onSubmit}
        className={`w-full max-w-md border rounded-2xl p-6 shadow-[0_24px_64px_rgba(0,0,0,0.85)] relative max-h-[92vh] overflow-y-auto no-scrollbar ${
          isLight ? 'bg-white border-slate-200 text-slate-900' : 'bg-[#0e0e12] border-white/[0.08] text-white'
        }`}
      >
        <button
          type="button"
          onClick={onClose}
          className={`absolute top-4 right-4 w-8 h-8 rounded-lg flex items-center justify-center transition-colors cursor-pointer ${
            isLight ? 'text-slate-400 hover:text-slate-900 hover:bg-slate-100' : 'text-zinc-500 hover:text-white hover:bg-white/[0.06]'
          }`}
        >
          <X className="w-4 h-4" />
        </button>

        <div className="flex items-center gap-3 mb-4 pr-8">
          <div
            className={`w-10 h-10 rounded-xl flex items-center justify-center border shrink-0 ${
              isLight ? 'bg-slate-100 border-slate-200 text-slate-700' : 'bg-white/[0.05] border-white/[0.08] text-zinc-200'
            }`}
          >
            <Sliders className="w-4 h-4" />
          </div>
          <div>
            <h3 className="text-[15px] font-semibold tracking-tight">
              {editingBotTargetId
                ? pickLang(language, {
                    vi: 'Tùy biến cấu hình Bot',
                    en: 'Customize Bot',
                    ja: 'ボット設定をカスタマイズ',
                    zh: '自定义机器人配置',
                    ko: '봇 설정 사용자 지정',
                  })
                : pickLang(language, {
                    vi: 'Tạo Bot Âm Nhạc Mới',
                    en: 'Create Music Bot',
                    ja: '新しい音楽ボットを作成',
                    zh: '创建音乐机器人',
                    ko: '새 음악 봇 만들기',
                  })}
            </h3>
            <p className={`text-xs mt-0.5 ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
              {pickLang(language, {
                vi: 'Tùy chỉnh tên bot, logo, tag vai trò và trạng thái bài hát',
                en: 'Customize bot name, logo, role tag and playing status',
                ja: 'ボット名、ロゴ、タグ、再生ステータスを設定',
                zh: '自定义机器人名称、头像、标签与播放状态',
                ko: '봇 이름, 로고, 역할 태그 및 재생 상태 설정',
              })}
            </p>
          </div>
        </div>

        <div className="space-y-3.5 font-sans">
          <div
            className={`grid grid-cols-2 gap-1 p-1 rounded-xl border text-xs ${
              isLight ? 'bg-slate-100 border-slate-200' : 'bg-white/[0.04] border-white/[0.06]'
            }`}
          >
            <button
              type="button"
              onClick={() => {
                setBotDraftType('station');
                if (!botDraftName || botDraftName === 'Rythm') setBotDraftName('Custom Station Bot');
                if (botDraftTag === 'ON-DEMAND') setBotDraftTag('RADIO');
              }}
              className={`py-2 px-2.5 rounded-lg flex items-center justify-center gap-1.5 transition-colors cursor-pointer border ${
                botDraftType === 'station'
                  ? isLight
                    ? 'bg-white border-slate-200 text-slate-900 font-semibold shadow-sm'
                    : 'bg-white/[0.11] border-white/[0.08] text-white font-semibold shadow-sm'
                  : isLight
                  ? 'text-slate-600 hover:text-slate-900 border-transparent font-medium'
                  : 'text-zinc-400 hover:text-zinc-200 border-transparent font-medium'
              }`}
            >
              <Radio className="w-3.5 h-3.5 shrink-0" />
              <span className="truncate">
                {pickLang(language, {
                  vi: 'Bot Trạm Live',
                  en: 'Live Station Bot',
                  ja: 'ライブ局ボット',
                  zh: '直播电台机器人',
                  ko: '라이브 스테이션 봇',
                })}
              </span>
            </button>
            <button
              type="button"
              onClick={() => {
                setBotDraftType('demand');
                if (!botDraftName || botDraftName === 'Custom Station Bot') {
                  setBotDraftName(demandMusicBotsCount > 0 ? `Music Bot ${demandMusicBotsCount + 1}` : 'Rythm');
                }
                if (botDraftTag === 'RADIO') setBotDraftTag('ON-DEMAND');
                if (!botDraftListening) setBotDraftListening('Ready for /play');
              }}
              className={`py-2 px-2.5 rounded-lg flex items-center justify-center gap-1.5 transition-colors cursor-pointer border ${
                botDraftType === 'demand'
                  ? isLight
                    ? 'bg-white border-slate-200 text-slate-900 font-semibold shadow-sm'
                    : 'bg-white/[0.11] border-white/[0.08] text-white font-semibold shadow-sm'
                  : isLight
                  ? 'text-slate-600 hover:text-slate-900 border-transparent font-medium'
                  : 'text-zinc-400 hover:text-zinc-200 border-transparent font-medium'
              }`}
            >
              <Music className="w-3.5 h-3.5 shrink-0" />
              <span className="truncate">
                {pickLang(language, {
                  vi: 'Bot Yêu Cầu (/play)',
                  en: 'Request Bot (/play)',
                  ja: 'リクエスト (/play)',
                  zh: '点歌机器人 (/play)',
                  ko: '요청 봇 (/play)',
                })}
              </span>
            </button>
          </div>

          <div>
            <label className={`text-xs font-medium block mb-1.5 ${isLight ? 'text-slate-700' : 'text-zinc-300'}`}>
              {pickLang(language, {
                vi: 'Tên Bot',
                en: 'Bot Name',
                ja: 'ボット名',
                zh: '机器人名称',
                ko: '봇 이름',
              })}
            </label>
            <input
              type="text"
              required
              value={botDraftName}
              onChange={e => setBotDraftName(e.target.value)}
              placeholder={botDraftType === 'demand' ? 'Rythm, MusicDJ...' : 'Custom Station Bot, CyberHawk...'}
              className={`w-full px-3.5 py-2.5 rounded-xl text-xs border outline-none transition-colors ${
                isLight
                  ? 'bg-slate-50 border-slate-300 text-slate-900 focus:border-slate-500'
                  : 'bg-[#09090c] border-white/[0.08] text-white placeholder:text-zinc-500 focus:border-white/30'
              }`}
            />
          </div>

          <div>
            <label className={`text-xs font-medium block mb-1.5 ${isLight ? 'text-slate-700' : 'text-zinc-300'}`}>
              {pickLang(language, {
                vi: 'Tag / Vai trò của Bot',
                en: 'Bot Role Tag',
                ja: 'ボットのロールタグ',
                zh: '机器人标签 / 角色',
                ko: '봇 역할 태그',
              })}
            </label>
            <div className="flex items-center gap-1.5 flex-wrap">
              {(botDraftType === 'demand' ? ['ON-DEMAND', 'DJ', 'MUSIC'] : ['RADIO', 'DJ', 'HOST', 'PRODUCER']).map(tag => (
                <button
                  key={tag}
                  type="button"
                  onClick={() => setBotDraftTag(tag)}
                  className={`px-2.5 py-1.5 rounded-lg text-[11px] font-semibold border cursor-pointer transition-colors ${
                    botDraftTag === tag
                      ? isLight
                        ? 'bg-slate-900 border-slate-900 text-white'
                        : 'bg-white border-white text-[#09090b]'
                      : isLight
                      ? 'bg-slate-100 border-slate-200 text-slate-600 hover:text-slate-900'
                      : 'bg-white/[0.04] border-white/[0.08] text-zinc-400 hover:text-white'
                  }`}
                >
                  {tag}
                </button>
              ))}
              <input
                type="text"
                value={botDraftTag}
                onChange={e => setBotDraftTag(e.target.value)}
                placeholder={pickLang(language, {
                  vi: 'Tag khác...',
                  en: 'Custom...',
                  ja: 'その他...',
                  zh: '其他标签...',
                  ko: '직접 입력...',
                })}
                className={`w-24 px-2.5 py-1.5 rounded-lg text-xs border outline-none transition-colors ${
                  isLight
                    ? 'bg-slate-50 border-slate-300 text-slate-900 focus:border-slate-500'
                    : 'bg-[#09090c] border-white/[0.08] text-white focus:border-white/30'
                }`}
              />
            </div>
          </div>

          <div>
            <label className={`text-xs font-medium block mb-1.5 ${isLight ? 'text-slate-700' : 'text-zinc-300'}`}>
              {pickLang(language, {
                vi: 'Trạng thái nhạc đang phát',
                en: 'Listening Status',
                ja: '再生ステータス',
                zh: '当前播放状态',
                ko: '재생 상태 텍스트',
              })}
            </label>
            <input
              type="text"
              value={botDraftListening}
              onChange={e => setBotDraftListening(e.target.value)}
              placeholder={botDraftType === 'demand' ? '/play' : 'Lofi Chill 24/7, After Dark...'}
              className={`w-full px-3.5 py-2.5 rounded-xl text-xs border outline-none transition-colors ${
                isLight
                  ? 'bg-slate-50 border-slate-300 text-slate-900 focus:border-slate-500'
                  : 'bg-[#09090c] border-white/[0.08] text-white placeholder:text-zinc-500 focus:border-white/30'
              }`}
            />
          </div>

          {botDraftType === 'station' && (
            <div
              className={`space-y-3 p-3.5 rounded-xl border ${
                isLight ? 'bg-slate-50 border-slate-200' : 'bg-white/[0.025] border-white/[0.07]'
              }`}
            >
              <div>
                <label className={`text-xs font-medium block mb-1.5 ${isLight ? 'text-slate-700' : 'text-zinc-300'}`}>
                  {pickLang(language, {
                    vi: 'Link YouTube hoặc Video ID trạm phát chính',
                    en: 'Primary YouTube URL or Video ID',
                    ja: 'メインYouTube URL / 動画ID',
                    zh: '主电台 YouTube 链接或视频 ID',
                    ko: '기본 YouTube 링크 또는 영상 ID',
                  })}
                </label>
                <input
                  type="text"
                  value={botDraftStreamUrl}
                  onChange={e => setBotDraftStreamUrl(e.target.value)}
                  placeholder="https://www.youtube.com/watch?v=... or Video ID"
                  className={`w-full px-3 py-2 rounded-xl text-xs border outline-none transition-colors ${
                    isLight
                      ? 'bg-white border-slate-300 text-slate-900 focus:border-slate-500'
                      : 'bg-[#09090c] border-white/[0.08] text-white placeholder:text-zinc-500 focus:border-white/30'
                  }`}
                />
              </div>

              <div>
                <label className={`text-xs font-medium block mb-1.5 ${isLight ? 'text-slate-700' : 'text-zinc-300'}`}>
                  {pickLang(language, {
                    vi: 'Luồng phát sóng dự phòng (mỗi dòng 1 URL)',
                    en: 'Backup streams (1 URL per line)',
                    ja: 'バックアップURL（1行に1つ）',
                    zh: '备用流链接（每行一个 URL）',
                    ko: '예비 스트림 URL (줄당 1개)',
                  })}
                </label>
                <textarea
                  rows={2}
                  value={botDraftBackupUrls}
                  onChange={e => setBotDraftBackupUrls(e.target.value)}
                  placeholder="https://www.youtube.com/watch?v=..."
                  className={`w-full px-3 py-2 rounded-xl text-xs border outline-none resize-none transition-colors ${
                    isLight
                      ? 'bg-white border-slate-300 text-slate-900 focus:border-slate-500'
                      : 'bg-[#09090c] border-white/[0.08] text-white placeholder:text-zinc-500 focus:border-white/30'
                  }`}
                />
                <p className={`text-[11px] mt-1 ${isLight ? 'text-slate-500' : 'text-zinc-500'}`}>
                  {pickLang(language, {
                    vi: 'Khi xoay vòng luồng dự phòng trong phòng thoại, bot sẽ tự chuyển sang các link này.',
                    en: 'Rotating streams in voice rooms switches sequentially across these backup URLs.',
                    ja: 'ボイスルームでストリームを切り替えると順番に再生されます。',
                    zh: '在语音频道切换备用源时，机器人将依次使用这些链接。',
                    ko: '음성 방에서 예비 스트림을 전환하면 이 링크로 순서대로 재생됩니다.',
                  })}
                </p>
              </div>

              <div className="flex items-center justify-between text-xs pt-1">
                <span className={isLight ? 'text-slate-600' : 'text-zinc-400'}>
                  {pickLang(language, {
                    vi: 'Chế độ phát:',
                    en: 'Playback mode:',
                    ja: '再生モード:',
                    zh: '播放模式:',
                    ko: '재생 모드:',
                  })}
                </span>
                <button
                  type="button"
                  onClick={() => setBotDraftIsLoopSingle(!botDraftIsLoopSingle)}
                  className={`px-3 py-1.5 rounded-lg border cursor-pointer font-medium flex items-center gap-1.5 transition-colors ${
                    botDraftIsLoopSingle
                      ? isLight
                        ? 'bg-slate-900 border-slate-900 text-white'
                        : 'bg-white/[0.12] border-white/25 text-white'
                      : isLight
                      ? 'bg-white border-slate-300 text-slate-700'
                      : 'bg-white/[0.04] border-white/[0.08] text-zinc-200'
                  }`}
                >
                  {botDraftIsLoopSingle ? (
                    <>
                      <RotateCcw className="w-3.5 h-3.5" />
                      <span>
                        {pickLang(language, {
                          vi: 'Lặp lại bài đơn (Loop)',
                          en: 'Loop Single Track',
                          ja: '1曲リピート',
                          zh: '单曲循环',
                          ko: '한 곡 반복',
                        })}
                      </span>
                    </>
                  ) : (
                    <>
                      <span className="w-2 h-2 rounded-full bg-red-500" />
                      <span>
                        {pickLang(language, {
                          vi: 'Luồng Live 24/7',
                          en: 'Live Stream 24/7',
                          ja: '24/7 ライブ',
                          zh: '24/7 直播流',
                          ko: '24/7 라이브',
                        })}
                      </span>
                    </>
                  )}
                </button>
              </div>
            </div>
          )}

          {botDraftType === 'demand' && (
            <div
              className={`p-3.5 rounded-xl border text-xs space-y-2 ${
                isLight ? 'bg-slate-50 border-slate-200 text-slate-700' : 'bg-white/[0.025] border-white/[0.07] text-zinc-300'
              }`}
            >
              <p className={`font-semibold flex items-center gap-1.5 text-xs ${isLight ? 'text-slate-900' : 'text-white'}`}>
                <Music className="w-3.5 h-3.5 text-zinc-400" />
                <span>
                  {pickLang(language, {
                    vi: 'Lệnh điều khiển Bot trong kênh chat',
                    en: 'Chat Slash Commands',
                    ja: 'チャット操作コマンド',
                    zh: '频道聊天控制命令',
                    ko: '채팅 슬래시 명령어',
                  })}
                </span>
              </p>
              <div className={`grid grid-cols-2 gap-1.5 text-[11px] ${isLight ? 'text-slate-600' : 'text-zinc-400'}`}>
                <div><strong className={isLight ? 'text-slate-900' : 'text-zinc-200'}>/play</strong> [query]</div>
                <div><strong className={isLight ? 'text-slate-900' : 'text-zinc-200'}>/skip</strong> (/sk)</div>
                <div><strong className={isLight ? 'text-slate-900' : 'text-zinc-200'}>/stop</strong> (/st)</div>
                <div><strong className={isLight ? 'text-slate-900' : 'text-zinc-200'}>/queue</strong> (/q)</div>
                <div><strong className={isLight ? 'text-slate-900' : 'text-zinc-200'}>/pause</strong> (/p)</div>
                <div><strong className={isLight ? 'text-slate-900' : 'text-zinc-200'}>/loop</strong></div>
              </div>
            </div>
          )}

          <div>
            <label className={`text-xs font-medium block mb-1.5 ${isLight ? 'text-slate-700' : 'text-zinc-300'}`}>
              {pickLang(language, {
                vi: 'Logo / Avatar cho Bot',
                en: 'Bot Logo / Avatar',
                ja: 'ボットアバター',
                zh: '机器人头像',
                ko: '봇 아바타',
              })}
            </label>
            <div className="flex items-center gap-2.5">
              <div
                className={`w-10 h-10 rounded-xl overflow-hidden border flex items-center justify-center font-semibold text-sm shrink-0 ${
                  isLight ? 'bg-slate-100 border-slate-200 text-slate-900' : 'bg-[#09090c] border-white/[0.08] text-white'
                }`}
              >
                {renderAvatarContent(botDraftName || 'Bot', botDraftAvatar)}
              </div>
              <label
                className={`px-3 py-2 rounded-xl border text-xs font-medium cursor-pointer transition-colors flex items-center gap-1.5 ${
                  isLight
                    ? 'bg-slate-100 hover:bg-slate-200 border-slate-300 text-slate-800'
                    : 'bg-white/[0.05] hover:bg-white/[0.1] border-white/[0.08] text-zinc-200'
                }`}
              >
                <Upload className="w-3.5 h-3.5" />
                <span>
                  {pickLang(language, {
                    vi: 'Tải ảnh Avatar',
                    en: 'Upload Avatar',
                    ja: 'アバターをアップロード',
                    zh: '上传头像',
                    ko: '아바타 업로드',
                  })}
                </span>
                <input
                  type="file"
                  accept="image/*"
                  className="hidden"
                  onChange={e => {
                    const file = e.target.files?.[0];
                    e.target.value = '';
                    if (!file) return;
                    normalizeAvatarImage(file)
                      .then(url => setBotDraftAvatar(url))
                      .catch(() => {
                        const reader = new FileReader();
                        reader.onload = ev => {
                          if (typeof ev.target?.result === 'string') {
                            setBotDraftAvatar(ev.target.result);
                          }
                        };
                        reader.readAsDataURL(file);
                      });
                  }}
                />
              </label>
              {botDraftAvatar && (
                <button
                  type="button"
                  onClick={() => setBotDraftAvatar('')}
                  className="text-xs text-red-400 hover:text-red-300 cursor-pointer px-2 py-1 rounded-lg hover:bg-red-500/10 transition-colors"
                >
                  {pickLang(language, {
                    vi: 'Xóa ảnh',
                    en: 'Remove',
                    ja: '削除',
                    zh: '移除',
                    ko: '삭제',
                  })}
                </button>
              )}
            </div>
          </div>
        </div>

        <div
          className={`pt-4 mt-4 border-t flex items-center justify-end gap-2 ${
            isLight ? 'border-slate-200' : 'border-white/[0.07]'
          }`}
        >
          {editingBotTargetId &&
            (isServerOwner ? editingBotTargetId !== 'usr_host' : !baseBotIds.has(editingBotTargetId)) && (
              <button
                type="button"
                onClick={() => {
                  onDeleteBot(editingBotTargetId, botDraftName);
                  onClose();
                }}
                className="px-3 py-2 rounded-xl bg-red-500/10 hover:bg-red-500/20 border border-red-500/25 text-red-400 font-medium text-xs flex items-center gap-1.5 cursor-pointer mr-auto transition-colors"
              >
                <Trash2 className="w-3.5 h-3.5" />
                <span>
                  {pickLang(language, {
                    vi: 'Xóa Bot',
                    en: 'Delete Bot',
                    ja: 'ボット削除',
                    zh: '删除机器人',
                    ko: '봇 삭제',
                  })}
                </span>
              </button>
            )}
          <button
            type="button"
            onClick={onClose}
            className={`px-4 py-2 rounded-xl text-xs font-medium transition-colors cursor-pointer ${
              isLight ? 'bg-slate-100 hover:bg-slate-200 text-slate-700' : 'bg-white/[0.06] hover:bg-white/[0.11] text-zinc-300 hover:text-white'
            }`}
          >
            {pickLang(language, {
              vi: 'Hủy',
              en: 'Cancel',
              ja: 'キャンセル',
              zh: '取消',
              ko: '취소',
            })}
          </button>
          <button
            type="submit"
            className={`px-5 py-2 rounded-xl font-semibold text-xs flex items-center gap-1.5 cursor-pointer transition-colors ${
              isLight ? 'bg-slate-900 hover:bg-slate-800 text-white' : 'bg-white hover:bg-zinc-200 text-[#09090b]'
            }`}
          >
            <Check className="w-3.5 h-3.5" />
            <span>
              {pickLang(language, {
                vi: 'Lưu cấu hình Bot',
                en: 'Save Bot Config',
                ja: '設定を保存',
                zh: '保存配置',
                ko: '봇 설정 저장',
              })}
            </span>
          </button>
        </div>
      </form>
    </div>
  );
};
