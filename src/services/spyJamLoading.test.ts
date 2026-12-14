import { describe, expect, it } from 'vitest';
import appSource from '../App.tsx?raw';
import communityViewSource from '../components/CommunityView.tsx?raw';
import communitySharedSource from '../components/CommunityShared.tsx?raw';

describe('Spy Jam loading screen timing and local/cloud reconciliation', () => {
  it('keeps the loading screen visible for at least 1.5s and until the initial data load settles', () => {
    expect(appSource).toContain('const SPYJAM_MIN_LOADING_MS = 1500;');
    expect(appSource).toContain('const SPYJAM_MAX_LOADING_MS = 10000;');
    expect(appSource).toContain('const spyJamSplashStartedAtRef = useRef<number>(0);');
    expect(appSource).toContain('const handleSpyJamDataReady = useCallback(() => {');
    expect(appSource).toContain('SPYJAM_MIN_LOADING_MS - (Date.now() - startedAt)');
    expect(appSource).toContain('scheduleSpyJamSplashDismiss(remainingMs, remainingMs + 200);');
    // Mounting CommunityView alone no longer dismisses the splash; data readiness does.
    expect(appSource).toContain('onInitialDataReady={handleSpyJamDataReady}');
    expect(appSource).toContain('}, SPYJAM_MAX_LOADING_MS);');
    // CommunityView signals readiness only after BOTH the selected server's cloud
    // messages AND the community sync (servers/channels, profiles, read state, DMs)
    // settled — local cache is kept, cloud updates are reconciled into it.
    expect(communitySharedSource).toContain('onInitialDataReady?: () => void;');
    expect(communityViewSource).toContain("const initialDataPartsRef = useRef({ channelMessages: false, communitySync: false });");
    expect(communityViewSource).toContain("const signalInitialDataPart = useCallback((part: 'channelMessages' | 'communitySync') => {");
    expect(communityViewSource).toContain("signalInitialDataPart('channelMessages');");
    expect(communityViewSource).toContain("signalInitialDataPart('communitySync');");
    expect(communityViewSource).toContain('syncCloudProfilesAndFollows().finally(markInitialCommunitySyncDone);');
    expect(communityViewSource).toContain('syncIncomingCloudDms(true).finally(markInitialCommunitySyncDone);');
    expect(communityViewSource).toContain('.finally(() => {');
  });

  it('reconciles cached Spy Jam messages with the cloud instead of trusting local cache blindly', () => {
    // Cloud rows are authoritative; stale local rows are pruned, only fresh
    // optimistic own messages (<12s) and recent local bot replies survive.
    expect(communityViewSource).toContain('// Đối chiếu 1 chiều Cloud -> Cache cục bộ');
    expect(communityViewSource).toContain('fetchCloudDirectMessagesAuthoritative(`spytify_srv_chat_${currentSrvId}`)');
    expect(communityViewSource).toContain('const isRecentOptimisticOwn');
    expect(communityViewSource).toContain('persistServerMessagesCache(currentUser.id, merged);');
    // Server list, channels, members, invites and audit come from the cloud audit
    // and override the locally cached servers.
    expect(communityViewSource).toContain('fetchCloudServerMembershipAudit(currentUser.id)');
    expect(communityViewSource).toContain('mergeServerWithCloud');
  });
});
