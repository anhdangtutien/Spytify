import React, { useEffect, useRef, useState } from 'react';
import { PhoneCall, PhoneOff, MessageSquare, X, Layers } from 'lucide-react';
import { LanguageCode, pickLang } from '../locales/i18n';
import { getContrastTextColor } from '../utils/trackUtils';
import {
  IncomingVoiceInviteItem,
  getVoiceInviteKey,
  isDmVoiceInvite,
  orderVoiceInviteDeck,
  resolveNextSelectedInviteKey,
} from '../utils/voiceInviteQueue';

export interface VoiceInviteDeckProps {
  invites: IncomingVoiceInviteItem[];
  anchor: 'top-right' | 'bottom-right';
  isLight: boolean;
  accentColor: string;
  language: LanguageCode;
  onAccept: (inv: IncomingVoiceInviteItem) => void;
  onDecline: (inv: IncomingVoiceInviteItem) => void;
  renderAvatar?: (name: string, avatar?: string | null) => React.ReactNode;
}

const STEP_X_PX = 12;
const STEP_Y_PX = 20;

export const VoiceInviteDeck: React.FC<VoiceInviteDeckProps> = ({
  invites,
  anchor,
  isLight,
  accentColor,
  language,
  onAccept,
  onDecline,
  renderAvatar,
}) => {
  const initialKey = invites[0] ? getVoiceInviteKey(invites[0]) : null;
  const [selectedKey, setSelectedKey] = useState<string | null>(initialKey);
  const [hoveredKey, setHoveredKey] = useState<string | null>(null);
  const selectedKeyRef = useRef<string | null>(initialKey);
  const prevInvitesRef = useRef<IncomingVoiceInviteItem[]>(invites);

  useEffect(() => {
    const prevInvites = prevInvitesRef.current;
    prevInvitesRef.current = invites;
    const nextKey = resolveNextSelectedInviteKey(prevInvites, invites, selectedKeyRef.current);
    selectedKeyRef.current = nextKey;
    setSelectedKey(nextKey);
    setHoveredKey((prevHovered) => {
      if (!prevHovered || prevHovered === nextKey) return null;
      return invites.some((item) => getVoiceInviteKey(item) === prevHovered)
        ? prevHovered
        : null;
    });
  }, [invites]);

  if (invites.length === 0) return null;

  const orderedInvites = orderVoiceInviteDeck(invites, selectedKey);
  const extraCount = orderedInvites.length - 1;
  const isTopAnchor = anchor === 'top-right';

  const selectCard = (key: string) => {
    selectedKeyRef.current = key;
    setSelectedKey(key);
    setHoveredKey(null);
  };

  const getCardMeta = (inv: IncomingVoiceInviteItem) => {
    const invIsDm = isDmVoiceInvite(inv);
    const cardTitle = invIsDm
      ? pickLang(language, {
          vi: 'Cuộc gọi thoại đến',
          en: 'Incoming Voice Call',
          ja: '着信通話',
          zh: '语音来电',
          ko: '수신 음성 통화',
        })
      : inv.isTextRoom
      ? pickLang(language, {
          vi: 'Lời mời phòng chat',
          en: 'Chat Room Invite',
          ja: 'チャットルーム招待',
          zh: '聊天室邀请',
          ko: '채팅방 초대',
        })
      : pickLang(language, {
          vi: 'Lời mời phòng thoại',
          en: 'Voice Room Invite',
          ja: 'ボイスルーム招待',
          zh: '语音频道邀请',
          ko: '음성 방 초대',
        });

    const compactContext = invIsDm
      ? pickLang(language, {
          vi: 'Cuộc gọi riêng',
          en: 'Private Call',
          ja: '個別通話',
          zh: '私密通话',
          ko: '개인 통화',
        })
      : inv.channelName || inv.serverName;

    const subtitleNode = invIsDm ? (
      pickLang(language, {
        vi: 'Đang gọi thoại riêng cho bạn...',
        en: 'Calling you privately...',
        ja: 'プライベート通話を発信中...',
        zh: '正在向你发起私密通话...',
        ko: '개인 음성 통화를 거는 중...',
      })
    ) : (
      <>
        {inv.channelName}
        {inv.serverName ? ` • ${inv.serverName}` : ''}
      </>
    );

    return { invIsDm, cardTitle, compactContext, subtitleNode };
  };

  const renderCardBody = (
    inv: IncomingVoiceInviteItem,
    isBackgroundCard: boolean
  ) => {
    const { cardTitle, subtitleNode } = getCardMeta(inv);

    return (
      <>
        <div className="flex items-start gap-3">
          <div className="relative shrink-0">
            <div
              className={`w-11 h-11 rounded-xl overflow-hidden border-2 flex items-center justify-center text-sm font-bold shadow-md ${
                isLight ? 'bg-slate-100 text-slate-800' : 'bg-white/5 text-white'
              }`}
              style={{ borderColor: accentColor }}
            >
              {renderAvatar ? (
                renderAvatar(inv.fromUserName, inv.fromUserAvatar)
              ) : inv.fromUserAvatar ? (
                <img
                  src={inv.fromUserAvatar}
                  alt={inv.fromUserName}
                  referrerPolicy="no-referrer"
                  className="w-full h-full object-cover"
                />
              ) : (
                <span className="text-sm font-extrabold uppercase">
                  {(inv.fromUserName || '?').slice(0, 2)}
                </span>
              )}
            </div>
            <span
              className="absolute -bottom-1 -right-1 p-1 rounded-full shadow"
              style={{
                backgroundColor: accentColor,
                color: getContrastTextColor(accentColor),
              }}
            >
              {inv.isTextRoom ? (
                <MessageSquare className="w-2.5 h-2.5 fill-current animate-pulse" />
              ) : (
                <PhoneCall className="w-2.5 h-2.5 fill-current animate-pulse" />
              )}
            </span>
          </div>

          <div className="min-w-0 flex-1">
            <div className="flex items-center justify-between gap-1.5">
              <div className="flex items-center gap-1.5 min-w-0">
                <span
                  className="w-2 h-2 rounded-full animate-ping shrink-0"
                  style={{ backgroundColor: accentColor }}
                />
                <span
                  className="text-[10px] font-mono font-bold uppercase tracking-wider truncate"
                  style={{ color: accentColor }}
                >
                  {cardTitle}
                </span>
              </div>

              <div className="flex items-center gap-1 shrink-0">
                {!isBackgroundCard && extraCount > 0 && orderedInvites[1] && (
                  <button
                    type="button"
                    onClick={(e) => {
                      e.stopPropagation();
                      selectCard(getVoiceInviteKey(orderedInvites[1]));
                    }}
                    className={`px-1.5 py-0.5 rounded-full text-[10px] font-mono font-bold flex items-center gap-1 cursor-pointer transition-colors border ${
                      isLight
                        ? 'bg-slate-100 hover:bg-slate-200 border-slate-300 text-slate-700'
                        : 'bg-white/10 hover:bg-white/20 border-white/15 text-zinc-200'
                    }`}
                    title={pickLang(language, {
                      vi: 'Chuyển sang thẻ tiếp theo',
                      en: 'Switch to next invite',
                      ja: '次の招待に切り替え',
                      zh: '切换到下一个邀请',
                      ko: '다음 초대로 전환',
                    })}
                  >
                    <Layers className="w-2.5 h-2.5" />
                    <span>1/{orderedInvites.length}</span>
                  </button>
                )}

                <button
                  type="button"
                  tabIndex={isBackgroundCard ? -1 : undefined}
                  onClick={() => onDecline(inv)}
                  className={`p-0.5 rounded cursor-pointer transition-colors ${
                    isLight
                      ? 'text-slate-400 hover:text-slate-700 hover:bg-slate-100'
                      : 'text-zinc-400 hover:text-white hover:bg-white/10'
                  }`}
                  title={pickLang(language, {
                    vi: 'Đóng / Từ chối',
                    en: 'Close / Decline',
                    ja: '閉じる / 拒否',
                    zh: '关闭 / 拒绝',
                    ko: '닫기 / 거절',
                  })}
                >
                  <X className="w-3.5 h-3.5" />
                </button>
              </div>
            </div>

            <p
              className={`text-xs font-extrabold truncate mt-0.5 ${
                isLight ? 'text-slate-900' : 'text-white'
              }`}
            >
              {inv.fromUserName}
            </p>
            <p
              className={`text-[11px] truncate ${
                isLight ? 'text-slate-600' : 'text-zinc-300'
              }`}
            >
              {subtitleNode}
            </p>
          </div>
        </div>

        <div className="grid grid-cols-2 gap-2 w-full mt-3">
          <button
            type="button"
            tabIndex={isBackgroundCard ? -1 : undefined}
            onClick={() => onDecline(inv)}
            className={`py-1.5 px-3 rounded-xl text-[11px] font-bold font-mono border flex items-center justify-center gap-1.5 cursor-pointer transition-colors ${
              isLight
                ? 'border-slate-300 hover:bg-slate-100 text-slate-700'
                : 'border-white/10 hover:bg-rose-500/15 text-zinc-300 hover:text-rose-300'
            }`}
          >
            <PhoneOff className="w-3.5 h-3.5 text-rose-400" />
            <span>
              {pickLang(language, {
                vi: 'Từ chối',
                en: 'Decline',
                ja: '拒否',
                zh: '拒绝',
                ko: '거절',
              })}
            </span>
          </button>

          <button
            type="button"
            tabIndex={isBackgroundCard ? -1 : undefined}
            onClick={() => onAccept(inv)}
            style={{
              backgroundColor: accentColor,
              color: getContrastTextColor(accentColor),
            }}
            className="py-1.5 px-3 rounded-xl text-[11px] font-bold font-mono flex items-center justify-center gap-1.5 transition-transform hover:scale-[1.02] active:scale-95 cursor-pointer shadow-md"
          >
            {inv.isTextRoom ? (
              <MessageSquare className="w-3.5 h-3.5 fill-current" />
            ) : (
              <PhoneCall className="w-3.5 h-3.5 fill-current" />
            )}
            <span>
              {inv.isTextRoom
                ? pickLang(language, {
                    vi: 'Vào phòng',
                    en: 'Join Room',
                    ja: '入室する',
                    zh: '进入房间',
                    ko: '방 입장',
                  })
                : pickLang(language, {
                    vi: 'Vào ngay',
                    en: 'Join Now',
                    ja: '今すぐ参加',
                    zh: '立即加入',
                    ko: '지금 참여',
                  })}
            </span>
          </button>
        </div>
      </>
    );
  };

  return (
    <div
      className="relative"
      style={
        extraCount > 0
          ? {
              paddingTop: `${extraCount * STEP_Y_PX}px`,
              paddingRight: `${extraCount * STEP_X_PX}px`,
            }
          : undefined
      }
    >
      {orderedInvites.map((inv, idx) => {
        const invKey = getVoiceInviteKey(inv);
        const isFront = idx === 0;

        if (isFront) {
          return (
            <div
              key={invKey}
              className={`relative z-30 rounded-2xl border p-3.5 backdrop-blur-xl transition-all duration-200 ease-out ${
                isLight
                  ? 'bg-white/[0.98] border-slate-300 text-slate-900'
                  : 'bg-[#11121e]/[0.98] border-[#31324a] text-white'
              } ${
                isTopAnchor
                  ? 'animate-in fade-in slide-in-from-top-2 duration-200'
                  : 'animate-in fade-in slide-in-from-bottom-4 duration-200'
              }`}
              style={{
                boxShadow: isLight
                  ? `0 18px 38px rgba(15,23,42,0.18), 0 0 0 1px ${accentColor}38`
                  : `0 20px 44px rgba(0,0,0,0.82), 0 0 0 1px ${accentColor}40`,
              }}
            >
              {renderCardBody(inv, false)}
            </div>
          );
        }

        const isHovered = hoveredKey === invKey;
        const { compactContext } = getCardMeta(inv);
        const idleOpacity = idx === 1 ? 0.92 : 0.82;

        return (
          <div
            key={invKey}
            role="button"
            tabIndex={0}
            aria-label={`${inv.fromUserName} - ${compactContext}`}
            onMouseEnter={() => setHoveredKey(invKey)}
            onMouseLeave={() =>
              setHoveredKey((prev) => (prev === invKey ? null : prev))
            }
            onClick={() => selectCard(invKey)}
            onKeyDown={(e) => {
              if (e.key === 'Enter' || e.key === ' ') {
                e.preventDefault();
                selectCard(invKey);
              }
            }}
            className={`absolute rounded-2xl border overflow-hidden cursor-pointer pointer-events-auto transition-all duration-200 ease-out select-none focus:outline-none ${
              isLight
                ? 'bg-slate-100/95 border-slate-300/90 text-slate-800'
                : 'bg-[#0b0c16]/95 border-[#25263a] text-zinc-200'
            }`}
            style={{
              width: `calc(100% - ${extraCount * STEP_X_PX}px)`,
              height: `calc(100% - ${extraCount * STEP_Y_PX}px)`,
              left: `${idx * STEP_X_PX}px`,
              top: `${(extraCount - idx) * STEP_Y_PX}px`,
              zIndex: 30 - idx * 10,
              opacity: isHovered ? 1 : idleOpacity,
              transform: isHovered ? 'translate(5px, -5px)' : 'translate(0, 0)',
              borderColor: isHovered ? accentColor : undefined,
              boxShadow: isHovered
                ? isLight
                  ? `0 16px 34px rgba(15,23,42,0.22), 0 0 0 1px ${accentColor}70`
                  : `0 18px 38px rgba(0,0,0,0.88), 0 0 0 1px ${accentColor}75`
                : isLight
                ? '0 8px 20px rgba(15,23,42,0.12)'
                : '0 10px 24px rgba(0,0,0,0.6)',
            }}
          >
            {/* Top 20px peeking preview strip */}
            <div className="h-5 px-2.5 flex items-center gap-1.5 text-[10px] font-semibold truncate pointer-events-none">
              <span
                className="w-1.5 h-1.5 rounded-full shrink-0"
                style={{ backgroundColor: accentColor }}
              />
              {inv.isTextRoom ? (
                <MessageSquare
                  className="w-2.5 h-2.5 shrink-0"
                  style={{ color: accentColor }}
                />
              ) : (
                <PhoneCall
                  className="w-2.5 h-2.5 shrink-0"
                  style={{ color: accentColor }}
                />
              )}
              <span className="truncate font-bold">{inv.fromUserName}</span>
              {compactContext && (
                <span
                  className={`truncate font-normal ${
                    isLight ? 'text-slate-500' : 'text-zinc-400'
                  }`}
                >
                  • {compactContext}
                </span>
              )}
            </div>

            {/* Non-interactive lower card body */}
            <div className="px-3.5 pb-3.5 pt-1 opacity-60 pointer-events-none">
              {renderCardBody(inv, true)}
            </div>
          </div>
        );
      })}
    </div>
  );
};
