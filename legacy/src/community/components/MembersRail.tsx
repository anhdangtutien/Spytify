import React from 'react';
import { X } from 'lucide-react';
import { getTranslation } from '../../locales/i18n';
import { MemberRow } from '../../components/MemberRow';
import { MemberSectionHeader } from '../../components/MemberSectionHeader';

// Extracted from CommunityView: right-rail member list (header + bots / online / offline).
const MembersRailInner: React.FC<any> = (props) => {
  const { hasActiveServer, isMemberListVisible, toggleMemberList, language, isLight, selectedServer, onlineMembers, botMembers, humanOnlineMembers, humanOfflineMembers, hoverTimeoutRef, isMemberModerator, isMemberServerOwner, myBio, myParticipantIdRef, myUserThought, openUserProfileById, realtimeUserPresences, registeredUsers, renderAvatarContent, renderStatusDot, resolveMemberTags, resolveUserAvatar, setHoveredProfile, setMemberMenu, currentUser } = props;
  return (
    <>
        {hasActiveServer && (
          <div 
            data-tour="spyjam-active"
            className={`flex flex-col overflow-y-auto no-scrollbar text-xs select-none transition-all duration-300 ease-in-out md:border-t ${
              isLight ? 'bg-[#f1f5f9] md:border-black/[0.06]' : 'bg-[#080808] md:border-white/[0.06]'
            } ${
              isMemberListVisible 
                ? 'fixed inset-y-0 right-0 z-40 lg:static w-56 lg:w-52 px-3 pb-3 pt-0 opacity-100 flex-shrink-0 shadow-2xl lg:shadow-none pt-[env(safe-area-inset-top,0px)] lg:pt-0 pb-[env(safe-area-inset-bottom,0px)] lg:pb-3' 
                : 'w-0 p-0 opacity-0 overflow-hidden pointer-events-none'
            }`}
          >
            <div className={`h-12 -mx-3 px-3 flex-shrink-0 flex items-center justify-between mb-2 border-b ${isLight ? 'border-black/[0.06]' : 'border-white/[0.05]'}`}>
              <div className="truncate pr-1">
                <p className={`text-[10px] font-mono font-bold uppercase tracking-wider ${isLight ? 'text-[#64748b]' : 'text-[#888]'}`}>
                  {language === 'vi' ? 'THÀNH VIÊN' : 'MEMBERS'} — {onlineMembers.length}
                </p>
                <p className="text-[9px] font-mono text-[#666] truncate">
                  {selectedServer.name}
                </p>
              </div>
              <button
                onClick={toggleMemberList}
                title={getTranslation(language, 'community.toggleMemberList')}
                className={`p-1 rounded transition-colors cursor-pointer shrink-0 ${
                  isLight ? 'hover:bg-[#e2e8f0] text-[#64748b] hover:text-[#0f172a]' : 'hover:bg-[#161616] text-[#666] hover:text-white'
                }`}
              >
                <X className="w-3.5 h-3.5" />
              </button>
            </div>
  
            {/* 1. SECTION: BOT PHÁT NHẠC */}
            {botMembers.length > 0 && (
              <div className="mb-3">
            <MemberSectionHeader label={language === 'vi' ? 'Bot phát nhạc' : 'Music Bots'} count={botMembers.length} className={`px-2 pt-1.5 pb-1 text-[11px] font-semibold uppercase tracking-wider tabular-nums ${isLight ? 'text-slate-500' : 'text-zinc-500'}`} />
                <div className="space-y-0.5">
                  {botMembers.map((mem: any) => {
                    return (
                <MemberRow {...{ mem, isLight, language, selectedServer, currentUser, myBio, myUserThought, myParticipantIdRef, hoverTimeoutRef, realtimeUserPresences, registeredUsers, resolveMemberTags, setHoveredProfile, setMemberMenu, renderAvatarContent, resolveUserAvatar, renderStatusDot, isMemberServerOwner, isMemberModerator, openUserProfileById }} />
                    );
                  })}
                </div>
              </div>
            )}
  
            {/* 2. SECTION: THÀNH VIÊN TRỰC TUYẾN */}
            {humanOnlineMembers.length > 0 && (
              <div className="mb-3">
            <MemberSectionHeader label={language === 'vi' ? 'Trực tuyến' : 'Online'} count={humanOnlineMembers.length} className={`px-2 pt-2 pb-1 text-[11px] font-semibold uppercase tracking-wider tabular-nums ${isLight ? 'text-slate-500' : 'text-zinc-500'}`} />
                <div className="space-y-0.5">
                  {humanOnlineMembers.map((mem: any) => {
                    return (
                <MemberRow {...{ mem, isLight, language, selectedServer, currentUser, myBio, myUserThought, myParticipantIdRef, hoverTimeoutRef, realtimeUserPresences, registeredUsers, resolveMemberTags, setHoveredProfile, setMemberMenu, renderAvatarContent, resolveUserAvatar, renderStatusDot, isMemberServerOwner, isMemberModerator, openUserProfileById }} />
                    );
                  })}
                </div>
              </div>
            )}
  
            {/* 3. SECTION: THÀNH VIÊN NGOẠI TUYẾN */}
            {humanOfflineMembers.length > 0 && (
              <div>
            <MemberSectionHeader label={language === 'vi' ? 'Ngoại tuyến' : 'Offline'} count={humanOfflineMembers.length} className={`px-2 pt-2 pb-1 text-[11px] font-semibold uppercase tracking-wider tabular-nums ${isLight ? 'text-slate-400' : 'text-zinc-500'}`} />
                <div className="space-y-0.5">
                  {humanOfflineMembers.map((mem: any) => {
                    return (
                <MemberRow {...{ mem, isLight, language, selectedServer, currentUser, myBio, myUserThought, myParticipantIdRef, hoverTimeoutRef, realtimeUserPresences, registeredUsers, resolveMemberTags, setHoveredProfile, setMemberMenu, renderAvatarContent, resolveUserAvatar, renderStatusDot, isMemberServerOwner, isMemberModerator, openUserProfileById }} />
                    );
                  })}
                </div>
              </div>
            )}
          </div>
        )}
    </>
  );
};

export const MembersRail = React.memo(MembersRailInner);
MembersRail.displayName = 'MembersRail';
