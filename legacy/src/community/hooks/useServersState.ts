import { useEffect, useState } from 'react';
import type { CommunityChannel, CommunityServer } from '../../types';
import { EMPTY_SERVER_FALLBACK, loadUserServersFromStorage } from '../../components/CommunityShared';

/**
 * Server + channel selection state for Spy Jam: restores the last opened
 * server/channel from sessionStorage, falls back to the first text channel,
 * and keeps the session markers in sync.
 */
export function useServersState(userId?: string | null) {
  const [servers, setServers] = useState<CommunityServer[]>(() => loadUserServersFromStorage(userId));

  const [selectedServer, setSelectedServer] = useState<CommunityServer>(() => {
    try {
      const savedSrvId = sessionStorage.getItem('spytify_last_community_server');
      if (savedSrvId) {
        const found = servers.find(s => s.id === savedSrvId);
        if (found) return found;
      }
    } catch {}
    return servers[0] || EMPTY_SERVER_FALLBACK;
  });

  const [selectedChannel, setSelectedChannel] = useState<CommunityChannel>(() => {
    const initialServer = selectedServer || servers[0] || EMPTY_SERVER_FALLBACK;
    try {
      const savedChId = sessionStorage.getItem('spytify_last_community_channel');
      if (savedChId) {
        const foundCh = initialServer.channels.find(c => c.id === savedChId);
        if (foundCh) return foundCh;
      }
    } catch {}
    return (
      initialServer.channels.find(channel => channel.type === 'text') ||
      initialServer.channels.find(channel => channel.type !== 'voice') ||
      initialServer.channels[0]
    );
  });

  useEffect(() => {
    try {
      if (selectedServer?.id) sessionStorage.setItem('spytify_last_community_server', selectedServer.id);
      if (selectedChannel?.id) sessionStorage.setItem('spytify_last_community_channel', selectedChannel.id);
    } catch {}
  }, [selectedServer?.id, selectedChannel?.id]);

  return {
    servers,
    setServers,
    selectedServer,
    setSelectedServer,
    selectedChannel,
    setSelectedChannel,
  };
}