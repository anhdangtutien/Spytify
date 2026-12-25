import { useState } from 'react';
import { storageGet, storageSet } from '../storage';

const STORAGE_KEY = 'spytify_member_list_visible';

/**
 * Member rail visibility with desktop/mobile default and persistence.
 * Extracted from CommunityView so the component only consumes the flag.
 */
export function useMemberListVisibility(): {
  isMemberListVisible: boolean;
  toggleMemberList: () => void;
} {
  const [isMemberListVisible, setIsMemberListVisible] = useState<boolean>(() => {
    try {
      if (typeof window !== 'undefined' && window.innerWidth < 1024) return false;
      const saved = storageGet(STORAGE_KEY);
      return saved !== null ? saved === 'true' : true;
    } catch {
      return typeof window !== 'undefined' ? window.innerWidth >= 1024 : true;
    }
  });

  const toggleMemberList = () => {
    setIsMemberListVisible(prev => {
      const next = !prev;
      storageSet(STORAGE_KEY, String(next));
      return next;
    });
  };

  return { isMemberListVisible, toggleMemberList };
}