import React from 'react';
import { createPortal } from 'react-dom';
import { Copy, CornerUpLeft, Download, FileText, FolderPlus, History, MoreVertical, Music, Pencil, Pin, Play, Smile, Trash2 } from 'lucide-react';
import { pickLang } from '../../locales/i18n';
import { formatMessageTimestamp } from '../../components/CommunityMessageUtils';
import { formatChatFileSize } from '../../components/CommunityShared';
import { getReadableAccentColor } from '../../utils/trackUtils';
import { OFFICIAL_COMMUNITY_WELCOME_MESSAGE_ID } from '../../services/officialCommunityServer';
import { AlbumShareCard } from '../../components/community/AlbumShareCard';
import { MessageReactionsBar, ReplyQuotePreview } from '../../components/community/MessageReactionsBar';

// Extracted from CommunityView: one server chat message row.
const ServerMessageItemInner: React.FC<any> = (props) => {
  const { accentColor, activeServerMsgMenuId, buildReplyRef, canManageServer, currentUser, editingServerMessageId, editingServerMessageText, formatPublishedRealTime, getMsgMenuStyle, getPreferredServerChannel, handleDeleteServerMessage, handleDownloadChatFile, handleEditServerMessage, handlePlaySharedAlbum, handleSaveChatImage, handleTogglePinServerMessage, handleToggleServerReaction, highlightedMessageId, isLight, joiningServerIds, joinServerAndWelcome, jumpToMessageById, language, msg, msgMenuAnchorRectRef, onActiveServerChange, onAddToAlbum, onPlayTrack, onSaveSharedAlbum, openUserProfileById, reactionPickerMsgId, renderAvatarContent, renderChatMessageContent, resolveUserAvatar, resolveUserDisplayName, resolveUserUsername, selectedServer, setActiveServerMsgMenuId, setEditingServerMessageId, setEditingServerMessageText, setHistoryModalMessage, setIsFriendsTabActive, setLightboxImageUrl, setReactionPickerMsgId, setReplyingToServerMsg, setSelectedChannel, setSelectedServer, showVoiceToast, themeMode, displayServerName, invitedSrvId, isEveryoneMention, isInviteExpired, isLeaveMsg, isMentioned, isPureInviteLink, isWelcomeMsg, targetInvitedServer } = props;
  return (
    <div
                        id={`server-chat-message-${msg.id}`}
                        className={`group/srvmsg flex items-start gap-3 -mx-2 px-2.5 py-1.5 rounded-xl transition-colors ${
                        highlightedMessageId === msg.id
                          ? isLight
                            ? 'bg-amber-100/80 ring-1 ring-amber-400'
                            : 'bg-white/[0.12] ring-1 ring-white/30'
                          : msg.pinned
                          ? isLight
                            ? 'bg-amber-50/85 border border-amber-200/80'
                            : 'bg-amber-500/[0.07] border border-amber-500/20'
                          : isWelcomeMsg
                          ? isLight
                            ? 'bg-emerald-50/90 border border-emerald-200'
                            : 'bg-gradient-to-r from-emerald-950/35 via-[#0f1a18] to-transparent border border-emerald-500/30'
                          : isLeaveMsg
                          ? isLight
                            ? 'bg-rose-50/80 border border-rose-200/80'
                            : 'bg-white/[0.03] border border-rose-500/20'
                          : isEveryoneMention
                          ? isLight
                            ? 'bg-amber-50 border border-amber-300 shadow-sm'
                            : 'bg-yellow-400/10 border border-yellow-400/30 shadow-[inset_0_0_18px_rgba(250,204,21,0.06)]'
                          : isMentioned
                          ? isLight
                            ? 'bg-violet-50 border border-violet-200 shadow-sm'
                            : 'bg-violet-500/10 border border-violet-500/25 shadow-[inset_0_0_18px_rgba(139,92,246,0.06)]'
                          : isLight
                          ? 'hover:bg-[#f1f5f9]'
                          : 'hover:bg-[#101010]/40'
                      }`}
                    >
                      {(() => {
                        const srvAuthorDisplayName = resolveUserDisplayName(msg.user_id, msg.display_name, msg.username);
                        const srvAuthorUsername = resolveUserUsername(msg.user_id, msg.username);
                        const srvAuthorAvatar = resolveUserAvatar(msg.user_id, msg.avatar);
                        return (
                          <>
                      <div
                        onClick={() => openUserProfileById(msg.user_id, srvAuthorDisplayName, srvAuthorUsername, srvAuthorAvatar)}
                        className="w-8 h-8 rounded-lg overflow-hidden border border-white/10 flex items-center justify-center font-bold text-xs flex-shrink-0 mt-0.5 cursor-pointer hover:opacity-80 transition-opacity"
                        style={{ backgroundColor: `${accentColor}20`, color: accentColor }}
                      >
                        {renderAvatarContent(srvAuthorDisplayName, srvAuthorAvatar)}
                      </div>

                      <div className="flex-1 min-w-0">
                        <div className="flex items-center gap-2 mb-0.5 flex-wrap">
                          <span
                            onClick={() => openUserProfileById(msg.user_id, srvAuthorDisplayName, srvAuthorUsername, srvAuthorAvatar)}
                            className={`text-xs font-semibold cursor-pointer hover:opacity-80 transition-opacity ${isLight ? 'text-[#0f172a]' : 'text-white'}`}
                          >
                            {srvAuthorDisplayName}
                          </span>
                          <span className={`text-[11px] ${isLight ? 'text-slate-500' : 'text-zinc-500'}`}>@{srvAuthorUsername}</span>
                          {isWelcomeMsg && (
                            <span className="text-[10px] font-medium text-emerald-400 bg-emerald-500/10 border border-emerald-500/25 px-1.5 py-0.5 rounded-md">
                              Thành viên mới
                            </span>
                          )}
                          <span className={`text-[11px] tabular-nums ${isLight ? 'text-slate-400' : 'text-zinc-500'}`}>
                            {msg.id === OFFICIAL_COMMUNITY_WELCOME_MESSAGE_ID
                              ? formatPublishedRealTime(msg.created_at)
                              : formatMessageTimestamp(msg.created_at)}
                          </span>
                          {msg.pinned && (
                            <span className="inline-flex items-center gap-1 px-1.5 py-0.5 rounded-md bg-amber-500/15 border border-amber-500/25 text-amber-400 text-[10px] font-medium">
                              <Pin className="w-2.5 h-2.5" />
                              <span>
                                {pickLang(language, {
                                  vi: 'Đã ghim',
                                  en: 'Pinned',
                                  ja: '固定',
                                  zh: '已置顶',
                                  ko: '고정됨',
                                })}
                              </span>
                            </span>
                          )}
                          {msg.edited && (
                            <span className={`text-[10px] ${isLight ? 'text-slate-400' : 'text-zinc-500'}`}>
                              {language === 'vi' ? '(đã sửa)' : '(edited)'}
                            </span>
                          )}
                          {!isWelcomeMsg && (() => {
                            const canEditSrvMsg =
                              Boolean(currentUser?.id && (msg.user_id === currentUser.id || msg.user_id === 'usr_me')) &&
                              !isPureInviteLink;
                            const canDeleteSrvMsg = msg.user_id === currentUser?.id || canManageServer;
                            const isSrvMenuOpen = activeServerMsgMenuId === msg.id;
                            return (
                              <div className={`ml-auto relative shrink-0 flex items-center gap-0.5 transition-opacity ${isSrvMenuOpen || reactionPickerMsgId === msg.id ? 'opacity-100' : 'opacity-0 group-hover/srvmsg:opacity-100'}`}>
                                <button
                                  type="button"
                                  onClick={() => setReplyingToServerMsg(buildReplyRef(msg))}
                                  title={pickLang(language, { vi: 'Trả lời', en: 'Reply', ja: '返信', zh: '回复', ko: '답장' })}
                                  className={`p-1.5 rounded-lg transition-colors cursor-pointer ${
                                    isLight ? 'hover:bg-slate-200 text-slate-500 hover:text-slate-900' : 'hover:bg-white/10 text-zinc-400 hover:text-white'
                                  }`}
                                >
                                  <CornerUpLeft className="w-3.5 h-3.5" />
                                </button>
                                <button
                                  type="button"
                                  onClick={() => setReactionPickerMsgId((prev: any) => (prev === msg.id ? null : msg.id))}
                                  title={pickLang(language, { vi: 'Thả cảm xúc', en: 'React', ja: 'リアクション', zh: '回应', ko: '반응' })}
                                  className={`p-1.5 rounded-lg transition-colors cursor-pointer ${
                                    reactionPickerMsgId === msg.id
                                      ? 'bg-white/15 text-white'
                                      : isLight
                                      ? 'hover:bg-slate-200 text-slate-500 hover:text-slate-900'
                                      : 'hover:bg-white/10 text-zinc-400 hover:text-white'
                                  }`}
                                >
                                  <Smile className="w-3.5 h-3.5" />
                                </button>
                                <button
                                  type="button"
                                  onClick={(e) => {
                                    e.stopPropagation();
                                    msgMenuAnchorRectRef.current = e.currentTarget.getBoundingClientRect();
                                    setActiveServerMsgMenuId(isSrvMenuOpen ? null : msg.id);
                                  }}
                                  className={`p-1.5 rounded-lg transition-colors cursor-pointer ${
                                    isSrvMenuOpen
                                      ? isLight
                                        ? 'bg-slate-200 text-slate-900'
                                        : 'bg-white/15 text-white'
                                      : isLight
                                      ? 'hover:bg-slate-200 text-slate-500 hover:text-slate-900'
                                      : 'hover:bg-white/10 text-zinc-400 hover:text-white'
                                  }`}
                                  title={language === 'vi' ? 'Tùy chọn tin nhắn' : 'Message actions'}
                                >
                                  <MoreVertical className="w-3.5 h-3.5" />
                                </button>

                                {isSrvMenuOpen && typeof document !== 'undefined' && createPortal(
                                  <>
                                    <div
                                      style={{ position: 'fixed', inset: 0, zIndex: 9990 }}
                                      onClick={(e) => {
                                        e.stopPropagation();
                                        setActiveServerMsgMenuId(null);
                                      }}
                                    />
                                    <div
                                      onClick={(e) => e.stopPropagation()}
                                      style={getMsgMenuStyle(msgMenuAnchorRectRef.current, 208, 236)}
                                      className={`spyjam-font rounded-xl border shadow-2xl p-1 backdrop-blur-xl animate-in fade-in zoom-in-95 duration-100 ${
                                        isLight
                                          ? 'bg-white border-slate-200 text-slate-800'
                                          : 'bg-[#141419] border-white/[0.08] text-zinc-200'
                                      }`}
                                    >
                                      {canManageServer && (
                                        <button
                                          type="button"
                                          onClick={() => {
                                            setActiveServerMsgMenuId(null);
                                            handleTogglePinServerMessage(msg);
                                          }}
                                          className={`w-full text-left px-2.5 py-1.5 rounded-lg text-xs font-medium flex items-center gap-2 cursor-pointer transition-colors ${
                                            isLight ? 'hover:bg-slate-100 text-slate-800' : 'hover:bg-white/[0.06] text-zinc-200'
                                          }`}
                                        >
                                          <Pin className={`w-3.5 h-3.5 ${msg.pinned ? 'text-amber-400' : 'text-zinc-400'}`} />
                                          <span>
                                            {msg.pinned
                                              ? pickLang(language, {
                                                  vi: 'Bỏ ghim tin nhắn',
                                                  en: 'Unpin message',
                                                  ja: 'ピン留め解除',
                                                  zh: '取消置顶',
                                                  ko: '고정 해제',
                                                })
                                              : pickLang(language, {
                                                  vi: 'Ghim tin nhắn',
                                                  en: 'Pin message',
                                                  ja: 'メッセージを固定',
                                                  zh: '置顶消息',
                                                  ko: '메시지 고정',
                                                })}
                                          </span>
                                        </button>
                                      )}
                                      {canEditSrvMsg && (
                                        <button
                                          type="button"
                                          onClick={() => {
                                            setActiveServerMsgMenuId(null);
                                            setEditingServerMessageId(msg.id);
                                            setEditingServerMessageText(msg.content || '');
                                          }}
                                          className={`w-full text-left px-2.5 py-1.5 rounded-lg text-xs font-medium flex items-center gap-2 cursor-pointer transition-colors ${
                                            isLight ? 'hover:bg-slate-100 text-slate-800' : 'hover:bg-white/[0.06] text-zinc-200'
                                          }`}
                                        >
                                          <Pencil className="w-3.5 h-3.5 text-zinc-400" />
                                          <span>
                                            {pickLang(language, {
                                              vi: 'Chỉnh sửa tin nhắn',
                                              en: 'Edit message',
                                              ja: 'メッセージを編集',
                                              zh: '编辑消息',
                                              ko: '메시지 수정',
                                            })}
                                          </span>
                                        </button>
                                      )}
                                      <button
                                        type="button"
                                        onClick={() => {
                                          setActiveServerMsgMenuId(null);
                                          setHistoryModalMessage(msg);
                                        }}
                                        className={`w-full text-left px-2.5 py-1.5 rounded-lg text-xs font-medium flex items-center gap-2 cursor-pointer transition-colors ${
                                          isLight ? 'hover:bg-slate-100 text-slate-800' : 'hover:bg-white/[0.06] text-zinc-200'
                                        }`}
                                      >
                                        <History className="w-3.5 h-3.5 text-zinc-400" />
                                        <span>
                                          {pickLang(language, {
                                            vi: 'Xem lịch sử tin nhắn',
                                            en: 'View message history',
                                            ja: 'メッセージ履歴を見る',
                                            zh: '查看消息历史',
                                            ko: '메시지 기록 보기',
                                          })}
                                        </span>
                                      </button>
                                      {msg.content && (
                                        <button
                                          type="button"
                                          onClick={() => {
                                            setActiveServerMsgMenuId(null);
                                            try { navigator.clipboard.writeText(msg.content); } catch {}
                                            showVoiceToast(
                                              pickLang(language, {
                                                vi: 'Đã sao chép nội dung tin nhắn',
                                                en: 'Copied message text',
                                                ja: 'メッセージをコピーしました',
                                                zh: '已复制消息内容',
                                                ko: '메시지를 복사했습니다',
                                              })
                                            );
                                          }}
                                          className={`w-full text-left px-2.5 py-1.5 rounded-lg text-xs font-medium flex items-center gap-2 cursor-pointer transition-colors ${
                                            isLight ? 'hover:bg-slate-100 text-slate-800' : 'hover:bg-white/[0.06] text-zinc-200'
                                          }`}
                                        >
                                          <Copy className="w-3.5 h-3.5 text-zinc-400" />
                                          <span>
                                            {pickLang(language, {
                                              vi: 'Sao chép nội dung',
                                              en: 'Copy text',
                                              ja: 'テキストをコピー',
                                              zh: '复制内容',
                                              ko: '텍스트 복사',
                                            })}
                                          </span>
                                        </button>
                                      )}
                                      {canDeleteSrvMsg && (
                                        <button
                                          type="button"
                                          onClick={() => {
                                            setActiveServerMsgMenuId(null);
                                            handleDeleteServerMessage(msg.id);
                                          }}
                                          className="w-full text-left px-2.5 py-1.5 rounded-lg text-xs font-medium flex items-center gap-2 hover:bg-red-500/10 text-red-400 cursor-pointer transition-colors"
                                        >
                                          <Trash2 className="w-3.5 h-3.5 text-red-400" />
                                          <span>
                                            {pickLang(language, {
                                              vi: 'Xóa tin nhắn',
                                              en: 'Delete message',
                                              ja: 'メッセージを削除',
                                              zh: '删除消息',
                                              ko: '메시지 삭제',
                                            })}
                                          </span>
                                        </button>
                                      )}
                                    </div>
                                  </>,
                                  document.body
                                )}
                              </div>
                            );
                          })()}
                        </div>

                        {msg.reply_to && (
                          <ReplyQuotePreview
                            replyTo={msg.reply_to}
                            isLight={isLight}
                            accentColor={getReadableAccentColor(accentColor, themeMode)}
                            onJumpToMessage={jumpToMessageById}
                            language={language}
                          />
                        )}

                        {editingServerMessageId === msg.id ? (
                          <div className="mt-1 space-y-1.5">
                            <input
                              type="text"
                              autoFocus
                              value={editingServerMessageText}
                              onChange={(e) => setEditingServerMessageText(e.target.value)}
                              onKeyDown={(e) => {
                                if (e.key === 'Enter' && !e.shiftKey) {
                                  e.preventDefault();
                                  handleEditServerMessage(msg.id, editingServerMessageText);
                                } else if (e.key === 'Escape') {
                                  setEditingServerMessageId(null);
                                  setEditingServerMessageText('');
                                }
                              }}
                              className={`w-full px-3 py-1.5 rounded-lg text-xs border outline-none ${
                                isLight
                                  ? 'bg-white border-slate-300 text-slate-900 focus:border-slate-500'
                                  : 'bg-[#16161c] border-white/[0.12] text-white focus:border-white/30'
                              }`}
                            />
                            <div className="flex items-center justify-end gap-1.5 text-[11px]">
                              <button
                                type="button"
                                onClick={() => {
                                  setEditingServerMessageId(null);
                                  setEditingServerMessageText('');
                                }}
                                className={`px-2.5 py-1 rounded-md font-medium cursor-pointer transition-colors ${
                                  isLight ? 'text-slate-600 hover:bg-slate-200/70' : 'text-zinc-400 hover:bg-white/[0.08] hover:text-white'
                                }`}
                              >
                                {language === 'vi' ? 'Hủy' : 'Cancel'}
                              </button>
                              <button
                                type="button"
                                disabled={!editingServerMessageText.trim()}
                                onClick={() => handleEditServerMessage(msg.id, editingServerMessageText)}
                                className={`px-3 py-1 rounded-md font-semibold cursor-pointer transition-colors disabled:opacity-40 ${
                                  isLight ? 'bg-slate-900 hover:bg-slate-800 text-white' : 'bg-white hover:bg-zinc-200 text-black'
                                }`}
                              >
                                {language === 'vi' ? 'Lưu' : 'Save'}
                              </button>
                            </div>
                          </div>
                        ) : (
                          msg.content && !isPureInviteLink && (
                            <p
                              className={`text-xs leading-relaxed break-words whitespace-pre-wrap ${
                                isWelcomeMsg
                                  ? isLight
                                    ? 'text-emerald-900 font-semibold'
                                    : 'text-emerald-300 font-medium'
                                  : isLight
                                  ? 'text-[#334155]'
                                  : 'text-[#ddd]'
                              }`}
                            >
                              {renderChatMessageContent(msg.content)}
                            </p>
                          )
                        )}

                        {invitedSrvId && (
                          <div
                            className={`mt-2 max-w-sm p-3 rounded-2xl border flex items-center justify-between gap-3 shadow-md ${
                              isInviteExpired
                                ? isLight
                                  ? 'bg-slate-100 border-slate-300 opacity-60'
                                  : 'bg-[#111111] border-white/10 opacity-60'
                                : isLight
                                ? 'bg-emerald-50/80 border-emerald-200'
                                : 'bg-[#0a1416] border-emerald-500/30'
                            }`}
                          >
                            <div className="flex items-center gap-2.5 truncate min-w-0">
                              <div
                                className={`w-9 h-9 rounded-xl flex items-center justify-center font-bold text-xs shrink-0 border ${
                                  isInviteExpired
                                    ? 'bg-zinc-800 border-zinc-700 text-zinc-500'
                                    : 'bg-emerald-500/20 border-emerald-500/40 text-emerald-400'
                                }`}
                              >
                                {displayServerName.charAt(0).toUpperCase()}
                              </div>
                              <div className="truncate min-w-0">
                                <span
                                  className={`text-[9px] font-mono font-bold uppercase tracking-wider block ${
                                    isInviteExpired ? 'text-zinc-500' : 'text-emerald-400'
                                  }`}
                                >
                                  {isInviteExpired
                                    ? language === 'vi'
                                      ? '⏰ LỜI MỜI ĐÃ HẾT HẠN (QUÁ 24H)'
                                      : '⏰ INVITE EXPIRED (OVER 24H)'
                                    : language === 'vi'
                                    ? '📩 LỜI MỜI THAM GIA MÁY CHỦ'
                                    : '📩 SERVER INVITE'}
                                </span>
                                <p
                                  className={`text-xs font-bold truncate ${
                                    isInviteExpired ? 'text-zinc-400 line-through' : isLight ? 'text-slate-900' : 'text-white'
                                  }`}
                                >
                                  {displayServerName}
                                </p>
                              </div>
                            </div>
                            {(() => {
                              const isJoiningThisServer = Boolean(invitedSrvId && joiningServerIds.includes(invitedSrvId));
                              const isAlreadyJoinedServer = Boolean(
                                targetInvitedServer &&
                                  currentUser &&
                                  targetInvitedServer.member_ids?.includes(currentUser.id) &&
                                  !(targetInvitedServer.kicked_ids || []).includes(currentUser.id)
                              );
                              if (isInviteExpired) {
                                return (
                                  <button
                                    type="button"
                                    disabled
                                    className="px-3.5 py-1.5 rounded-xl bg-zinc-800 text-zinc-500 font-bold text-xs font-mono shrink-0 cursor-not-allowed border border-white/5"
                                  >
                                    {language === 'vi' ? 'Đã hết hạn' : 'Expired'}
                                  </button>
                                );
                              }
                              if (isAlreadyJoinedServer && targetInvitedServer) {
                                return (
                                  <button
                                    type="button"
                                    onClick={() => {
                                      setIsFriendsTabActive(false);
                                      setSelectedServer(targetInvitedServer);
                                      setSelectedChannel(getPreferredServerChannel(targetInvitedServer, currentUser!.id));
                                      onActiveServerChange?.(targetInvitedServer);
                                    }}
                                    className="px-3.5 py-1.5 rounded-xl bg-white/10 hover:bg-white/20 text-white font-bold text-xs font-mono shrink-0 cursor-pointer border border-white/15 transition-colors"
                                  >
                                    {language === 'vi' ? 'Mở máy chủ' : 'Open Server'}
                                  </button>
                                );
                              }
                              return (
                                <button
                                  type="button"
                                  disabled={isJoiningThisServer}
                                  onClick={() => joinServerAndWelcome(invitedSrvId, undefined, isInviteExpired)}
                                  className="px-3.5 py-1.5 rounded-xl bg-emerald-500 hover:bg-emerald-400 disabled:opacity-60 disabled:cursor-wait text-black font-bold text-xs font-mono shrink-0 cursor-pointer shadow-md shadow-emerald-500/25 transition-transform hover:scale-105 active:scale-95"
                                >
                                  {isJoiningThisServer
                                    ? (language === 'vi' ? 'Đang vào...' : 'Joining...')
                                    : (language === 'vi' ? 'Tham gia' : 'Join')}
                                </button>
                              );
                            })()}
                          </div>
                        )}

                        {/* Embedded Track Card */}
                        {msg.track_embed && (
                          <div className={`mt-2 max-w-sm p-2.5 rounded-xl border transition-colors flex items-center justify-between gap-3 shadow-md ${
                            isLight ? 'bg-[#ffffff] border-[#cbd5e1] hover:border-[#94a3b8]' : 'bg-[#111111] border-[#222234] hover:border-white/30'
                          }`}>
                            <div className="flex items-center gap-2.5 truncate">
                              <div className={`w-9 h-9 rounded-lg overflow-hidden flex items-center justify-center flex-shrink-0 ${
                                isLight ? 'bg-[#f1f5f9]' : 'bg-[#1a1a26]'
                              }`}>
                                {msg.track_embed.cover_art ? (
                                  <img src={msg.track_embed.cover_art} alt="cover" className="w-full h-full object-cover" />
                                ) : (
                                  <Music className="w-4 h-4 text-[#888]" />
                                )}
                              </div>
                              <div className="truncate">
                                <p className={`text-xs font-bold truncate ${isLight ? 'text-[#0f172a]' : 'text-white'}`}>{msg.track_embed.title}</p>
                                <p className={`text-[10px] font-mono truncate ${isLight ? 'text-[#64748b]' : 'text-[#888]'}`}>{msg.track_embed.artist}</p>
                              </div>
                            </div>

                            <div className="flex items-center gap-1.5 flex-shrink-0">
                              {onAddToAlbum && (
                                <button
                                  type="button"
                                  onClick={() => onAddToAlbum(msg.track_embed!)}
                                  className={`p-2 rounded-lg transition-all cursor-pointer ${
                                    isLight ? 'bg-[#f1f5f9] hover:bg-slate-200 text-[#0f172a]' : 'bg-white/10 hover:bg-white/20 text-white'
                                  }`}
                                  title={language === 'vi' ? 'Thêm vào Album' : 'Add to Album'}
                                >
                                  <FolderPlus className="w-3.5 h-3.5" />
                                </button>
                              )}
                              <button
                                onClick={() => onPlayTrack({ ...msg.track_embed!, is_downloaded: false })}
                                className={`p-2 rounded-lg transition-all cursor-pointer ${
                                  isLight ? 'bg-[#f1f5f9] hover:bg-[#0f172a] text-[#0f172a] hover:text-white' : 'bg-white/10 hover:bg-white text-white hover:text-black'
                                }`}
                                title="Phát bài này"
                              >
                                <Play className="w-3.5 h-3.5 fill-current" />
                              </button>
                            </div>
                          </div>
                        )}
                        {/* Embedded Attached Image */}
                        {msg.image_url && (
                          <div className="mt-2 relative inline-block group/img">
                            <img
                              src={msg.image_url}
                              alt={language === 'vi' ? 'Ảnh đính kèm' : 'Attached image'}
                              onClick={() => setLightboxImageUrl(msg.image_url!)}
                              className="max-w-[320px] max-h-[260px] rounded-xl object-cover cursor-pointer hover:opacity-95 transition-all border border-white/10 shadow-lg hover:scale-[1.01]"
                            />
                            <button
                              type="button"
                              onClick={(e) => {
                                e.stopPropagation();
                                handleSaveChatImage(msg.image_url!);
                              }}
                              title={language === 'vi' ? 'Lưu ảnh về máy' : 'Save image'}
                              aria-label={language === 'vi' ? 'Lưu ảnh về máy' : 'Save image'}
                              className="absolute top-2 right-2 p-1.5 rounded-lg bg-black/75 hover:bg-black/95 border border-white/15 text-white opacity-0 group-hover/img:opacity-100 transition-opacity cursor-pointer shadow-lg"
                            >
                              <Download className="w-3.5 h-3.5" />
                            </button>
                          </div>
                        )}
                        {msg.file_attachment && (
                          <div className={`mt-2 flex max-w-sm items-center gap-3 rounded-xl border p-3 ${
                            isLight ? 'border-slate-200 bg-slate-50' : 'border-white/10 bg-[#15151d]'
                          }`}>
                            <FileText className={`h-5 w-5 shrink-0 ${isLight ? 'text-slate-500' : 'text-zinc-300'}`} />
                            <div className="min-w-0 flex-1">
                              <p className={`truncate text-xs font-semibold ${isLight ? 'text-slate-900' : 'text-white'}`}>
                                {msg.file_attachment.name}
                              </p>
                              <p className="text-[10px] text-zinc-500">
                                {formatChatFileSize(msg.file_attachment.size)}
                              </p>
                            </div>
                            <button
                              type="button"
                              onClick={() => handleDownloadChatFile(
                                msg.file_attachment!,
                                msg.server_id || selectedServer.id,
                                msg.channel_id
                              )}
                              className={`shrink-0 rounded-lg p-2 transition-colors ${
                                isLight ? 'text-slate-600 hover:bg-slate-200' : 'text-zinc-300 hover:bg-white/10'
                              }`}
                              title="Tải tệp xuống"
                              aria-label={`Tải ${msg.file_attachment.name} xuống`}
                            >
                              <Download className="h-4 w-4" />
                            </button>
                          </div>
                        )}

                        {msg.album_embed && (
                          <AlbumShareCard
                            album={msg.album_embed}
                            onPlayAlbum={handlePlaySharedAlbum}
                            onSaveAlbum={onSaveSharedAlbum}
                            isLight={isLight}
                            accentColor={getReadableAccentColor(accentColor, themeMode)}
                            language={language}
                          />
                        )}

                        <MessageReactionsBar
                          reactions={msg.reactions}
                          currentUserId={currentUser?.id}
                          onToggleReaction={emoji => handleToggleServerReaction(msg, emoji)}
                          isPickerOpen={reactionPickerMsgId === msg.id}
                          onTogglePicker={() =>
                            setReactionPickerMsgId((prev: any) => (prev === msg.id ? null : msg.id))
                          }
                          isLight={isLight}
                          accentColor={getReadableAccentColor(accentColor, themeMode)}
                          language={language}
                        />
                      </div>
                          </>
                        );
                      })()}
                      </div>
  );
};

export const ServerMessageItem = React.memo(ServerMessageItemInner);
ServerMessageItem.displayName = 'ServerMessageItem';
