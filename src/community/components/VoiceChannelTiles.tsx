import React from 'react';
import { getTranslation } from '../../locales/i18n';
import { MicOff, Monitor } from 'lucide-react';

// Extracted from CommunityView: voice-channel participant tiles under a channel.
export const VoiceChannelTiles: React.FC<any> = (props) => {
  const { ACTIVE_BOT_IDS, isVoiceActive, otherVoiceParticipants, accentColor, language, channel, currentUser, focusScreenShare, handleSelectChannel, isLight, isMuted, isScreenSharing, isUserSpeaking, myParticipantIdRef, myServerDisplayName, renderAvatarContent, resolveUserAvatar, screenShares, setMemberMenu, voiceSessionIdRef } = props;
  return (
    <>
                        {(isVoiceActive || otherVoiceParticipants.length > 0) && (
                          <div className="pl-6 space-y-1 py-0.5">
                            {isVoiceActive && (
                              <div className="flex items-center gap-1.5 text-[11px] font-semibold" style={{ color: accentColor }}>
                                <div className="relative flex-shrink-0">
                                  <span 
                                    className="w-4 h-4 rounded-full overflow-hidden border text-[9px] font-bold flex items-center justify-center text-white transition-all"
                                    style={{
                                      backgroundColor: `${accentColor}30`,
                                      borderColor: isUserSpeaking ? accentColor : `${accentColor}50`,
                                      boxShadow: isUserSpeaking ? `0 0 6px ${accentColor}` : undefined,
                                    }}
                                  >
                                    {renderAvatarContent(myServerDisplayName, currentUser?.avatar)}
                                  </span>
                                </div>
                                <span className="truncate">{myServerDisplayName} ({getTranslation(language, 'community.you')})</span>
                                {isScreenSharing && (
                                  <button
                                    type="button"
                                    onClick={(e) => {
                                      e.stopPropagation();
                                      handleSelectChannel(channel);
                                      focusScreenShare(myParticipantIdRef.current);
                                    }}
                                    className="ml-auto inline-flex items-center gap-0.5 px-1 py-0.2 rounded text-[8px] font-mono font-bold bg-red-600 text-white border border-red-400/50 cursor-pointer flex-shrink-0"
                                    title="Bạn đang chia sẻ màn hình — bấm để xem"
                                  >
                                    <Monitor className="w-2.5 h-2.5" />
                                    <span>LIVE</span>
                                  </button>
                                )}
                                {isMuted && <MicOff className={`w-2.5 h-2.5 text-red-400 flex-shrink-0 ${isScreenSharing ? '' : 'ml-auto'}`} />}
                              </div>
                            )}
  
                            {otherVoiceParticipants.map((vp: any) => {
                              const vpSharing = Boolean(vp.isScreenSharing || screenShares[vp.id]);
                              return (
                                <div 
                                  key={vp.id} 
                                  onContextMenu={(e) => {
                                    e.preventDefault();
                                    setMemberMenu({
                                      x: Math.min(e.clientX, window.innerWidth - 240),
                                      y: Math.min(e.clientY, window.innerHeight - 300),
                                      member: {
                                        id: vp.id,
                                        name: vp.name,
                                        avatar: resolveUserAvatar(vp.id, vp.avatar),
                                        role: (ACTIVE_BOT_IDS.has(vp.id) || vp.isBot) ? 'DJ' : (vp.isHost ? 'HOST' : 'MEMBER'),
                                        isHost: vp.isHost,
                                        status: 'online',
                                        listening: vp.listeningTrack ? `${vp.listeningTrack.title} - ${vp.listeningTrack.artist}` : (vp.listening || null),
                                        listeningTrack: vp.listeningTrack || null,
                                        listeningAlbumId: vp.listeningAlbumId ?? null,
                                      },
                                      fromVoice: true,
                                    });
                                  }}
                                  className={`flex items-center gap-1.5 text-[11px] p-0.5 rounded hover:bg-white/5 cursor-pointer ${isLight ? 'text-[#475569]' : 'text-[#aaa]'}`}
                                >
                                  <div className="relative flex-shrink-0">
                                    <span 
                                      className={`w-4 h-4 rounded-full overflow-hidden border text-[9px] font-bold flex items-center justify-center transition-all ${
                                        isLight ? 'bg-[#e2e8f0] text-[#0f172a]' : 'bg-[#161616] text-white'
                                      } ${vp.isSpeaking ? 'ring-1 ring-emerald-400/80 border-emerald-400/80' : isLight ? 'border-slate-300' : 'border-white/20'}`}
                                    >
                                      {renderAvatarContent(vp.name, resolveUserAvatar(vp.id, vp.avatar))}
                                    </span>
                                  </div>
                                  <span className="truncate">{vp.name}</span>
                                  {vp.id === currentUser?.id && vp.sessionId && vp.sessionId !== voiceSessionIdRef.current && (
                                    <span className={`shrink-0 px-1.5 py-0.2 rounded text-[9px] font-medium ${
                                      isLight ? 'bg-slate-200 text-slate-700' : 'bg-white/[0.08] text-zinc-300'
                                    }`}>
                                      {vp.deviceType === 'web' ? 'Web' : 'PC'}
                                    </span>
                                  )}
                                  {((vp.isHost && (ACTIVE_BOT_IDS.has(vp.id) || vp.isBot)) || channel.dj_bot_id === vp.id) && (
                                    <span className={`text-[9px] font-semibold uppercase tracking-wide px-1.5 py-0.2 rounded flex-shrink-0 ${
                                      isLight ? 'bg-slate-200 text-slate-700' : 'bg-white/[0.08] text-zinc-300'
                                    }`}>
                                      DJ
                                    </span>
                                  )}
                                  {vpSharing && (
                                    <button
                                      type="button"
                                      onClick={(e) => {
                                        e.stopPropagation();
                                        handleSelectChannel(channel);
                                        if (screenShares[vp.id]) {
                                          focusScreenShare(vp.id);
                                        }
                                      }}
                                      className="ml-auto inline-flex items-center gap-0.5 px-1 py-0.2 rounded text-[8px] font-mono font-bold bg-red-600/90 text-white border border-red-400/50 cursor-pointer flex-shrink-0 hover:bg-red-500"
                                      title={`${vp.name} đang chia sẻ màn hình — bấm để xem`}
                                    >
                                      <Monitor className="w-2.5 h-2.5" />
                                      <span>LIVE</span>
                                    </button>
                                  )}
                                  {vp.isMuted && <MicOff className={`w-2.5 h-2.5 text-red-400 flex-shrink-0 ${vpSharing ? '' : 'ml-auto'}`} />}
                                </div>
                              );
                            })}
                          </div>
                        )}
    </>
  );
};

