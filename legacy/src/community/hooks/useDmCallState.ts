import { useRef, useState } from 'react';
import type { ActiveDmRejoinBanner } from '../../utils/dmCallLifecycle';

const DM_CALL_RING_TIMEOUT_SECONDS = 45;

/**
 * DM call UI state: connection flags, ring countdown, rejoin banner and the
 * active call-log ref. Extracted from CommunityView.
 */
export function useDmCallState() {
  const [dmCallConnected, setDmCallConnected] = useState(false);
  const [dmCallHasConnectedOnce, setDmCallHasConnectedOnce] = useState(false);
  const [dmCallCountdown, setDmCallCountdown] = useState(DM_CALL_RING_TIMEOUT_SECONDS);
  const dmCallConnectedRef = useRef(false);
  dmCallConnectedRef.current = dmCallConnected;
  const dmCallHasConnectedOnceRef = useRef(false);
  dmCallHasConnectedOnceRef.current = dmCallHasConnectedOnce;
  const [dmRejoinBanner, setDmRejoinBanner] = useState<ActiveDmRejoinBanner | null>(null);
  const [dmRejoinNowMs, setDmRejoinNowMs] = useState(() => Date.now());
  const activeDmCallLogRef = useRef<{ messageId: string; roomId: string; startedAt: number } | null>(null);

  return {
    dmCallConnected,
    setDmCallConnected,
    dmCallHasConnectedOnce,
    setDmCallHasConnectedOnce,
    dmCallCountdown,
    setDmCallCountdown,
    dmCallConnectedRef,
    dmCallHasConnectedOnceRef,
    dmRejoinBanner,
    setDmRejoinBanner,
    dmRejoinNowMs,
    setDmRejoinNowMs,
    activeDmCallLogRef,
  };
}
