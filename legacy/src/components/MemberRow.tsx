import React from 'react';
import { Crown, MoreVertical } from 'lucide-react';
import { INITIAL_USERS } from './CommunityShared';
import { MarqueeText } from './MarqueeText';
import { getTranslation } from '../locales/i18n';

// Extracted from CommunityView: one member row in the right member rail.
const MemberRowInner: React.FC<any> = (props) => {
  const { mem, isLight, language, selectedServer, currentUser, myBio, myUserThought, myParticipantIdRef, hoverTimeoutRef, realtimeUserPresences, registeredUsers, resolveMemberTags, setHoveredProfile, setMemberMenu, renderAvatarContent, resolveUserAvatar, renderStatusDot, isMemberServerOwner, isMemberModerator, openUserProfileById } = props;
  return (
                        <div
                          key={mem.id}
                          onClick={() => openUserProfileById(mem.id, mem.name, undefined, mem.avatar, mem.role)}
                          onMouseEnter={(e) => {
                            if (hoverTimeoutRef.current) clearTimeout(hoverTimeoutRef.current);
                            const rect = e.currentTarget.getBoundingClientRect();
                            const isMe = mem.id === 'usr_me' || (currentUser && mem.id === currentUser.id) || (myParticipantIdRef.current && mem.id === myParticipantIdRef.current);
                            const tags = resolveMemberTags(mem.id, selectedServer);
                            const userProfile = registeredUsers.find((u: any) => u.id === mem.id) || INITIAL_USERS.find(u => u.id === mem.id);
                            const memberBio = isMe ? myBio : (realtimeUserPresences[mem.id]?.bio || userProfile?.bio || (mem as any).bio || 'Thành viên cộng đồng Spytify.');
                            const memberThought = isMe ? myUserThought : (
                              realtimeUserPresences[mem.id]?.thought ??
                              realtimeUserPresences[mem.id]?.custom_status ??
                              userProfile?.thought ??
                              userProfile?.custom_status ??
                              (mem as any).thought ??
                              (mem as any).custom_status ??
                              null
                            );
                            setHoveredProfile({
                              member: {
                                ...mem,
                                thought: memberThought,
                              },
                              rect,
                              tags,
                              bio: memberBio,
                            });
                          }}
                          onMouseLeave={() => {
                            hoverTimeoutRef.current = setTimeout(() => {
                              setHoveredProfile(null);
                            }, 220);
                          }}
                          onContextMenu={(e) => {
                            e.preventDefault();
                            setMemberMenu({
                              x: Math.min(e.clientX, window.innerWidth - 220),
                              y: Math.min(e.clientY, window.innerHeight - 240),
                              member: mem,
                            });
                          }}
                          className={`flex flex-col px-2 py-1.5 rounded-lg transition-colors cursor-pointer group ${
                            isLight ? 'hover:bg-slate-200/70' : 'hover:bg-white/[0.05]'
                          }`}
                        >
                          <div className="flex items-center gap-2.5">
                            <div className="relative flex-shrink-0">
                              <div
                                className={`w-8 h-8 rounded-full overflow-hidden border flex items-center justify-center font-semibold text-xs ${
                                  isLight ? 'bg-white border-slate-200 text-slate-900' : 'bg-zinc-900 border-white/[0.08] text-white'
                                }`}
                              >
                                {renderAvatarContent(mem.name, resolveUserAvatar(mem.id, mem.avatar))}
                              </div>
                              {renderStatusDot(mem.status, 'sm')}
                            </div>
                            <div className="truncate flex-1 min-w-0">
                              <div className="flex items-center gap-1.5">
                                <MarqueeText text={mem.name} wrapperClassName="flex-1 min-w-0" className={`text-[13px] font-medium ${isLight ? 'text-slate-900' : 'text-zinc-200'}`} />
                                {isMemberServerOwner(mem.id) && (
                                  <span
                                    title={language === 'vi' ? `Chủ Server ${selectedServer.name}` : `Server Owner of ${selectedServer.name}`}
                                    className={`text-[9px] font-semibold uppercase tracking-wide px-1.5 py-0.5 rounded flex-shrink-0 ${
                                      isLight ? 'bg-amber-100 text-amber-800' : 'bg-amber-500/12 text-amber-300/90'
                                    }`}
                                  >
                                    {language === 'vi' ? 'Chủ' : 'Owner'}
                                  </span>
                                )}
                                {!isMemberServerOwner(mem.id) && isMemberModerator(mem.id) && (
                                  <span
                                    title={language === 'vi' ? `Điều hành viên (Mod) tại ${selectedServer.name}` : `Moderator at ${selectedServer.name}`}
                                    className={`text-[9px] font-semibold uppercase tracking-wide px-1.5 py-0.5 rounded flex-shrink-0 ${
                                      isLight ? 'bg-slate-200 text-slate-700' : 'bg-white/[0.08] text-zinc-300'
                                    }`}
                                  >
                                    Mod
                                  </span>
                                )}
                              </div>
                              {(mem as any).custom_status && (
                                <p className="text-[11px] text-zinc-400 truncate mt-0.5">
                                  {(mem as any).custom_status}
                                </p>
                              )}
                              {mem.listening && (
                                <div className={`text-[11px] flex items-center gap-1.5 mt-0.5 min-w-0 ${isLight ? 'text-slate-500' : 'text-zinc-400'}`}>
                                  <span className="w-1.5 h-1.5 rounded-full bg-emerald-400/80 shrink-0" />
                                  <MarqueeText text={mem.listening} wrapperClassName="flex-1 min-w-0" className="text-[11px]" />
                                </div>
                              )}
                            </div>
    
                            {/* 3-dots Menu Button */}
                            <button
                              onClick={(e) => {
                                e.stopPropagation();
                                const rect = e.currentTarget.getBoundingClientRect();
                                setMemberMenu({
                                  x: Math.min(rect.left - 180, window.innerWidth - 220),
                                  y: Math.min(rect.bottom + 4, window.innerHeight - 240),
                                  member: mem,
                                });
                              }}
                              title={mem.id === 'usr_me' ? (language === 'vi' ? 'Tùy chỉnh trạng thái & Biệt danh Server' : 'Edit status & server nickname') : getTranslation(language, 'community.inviteToVoice')}
                              className="p-1 rounded hover:bg-white/10 text-zinc-500 hover:text-white opacity-0 group-hover:opacity-100 transition-opacity ml-auto cursor-pointer flex-shrink-0"
                            >
                              <MoreVertical className="w-3.5 h-3.5" />
                            </button>
                          </div>
                        </div>
  );
};

export const MemberRow = React.memo(MemberRowInner);
MemberRow.displayName = 'MemberRow';
