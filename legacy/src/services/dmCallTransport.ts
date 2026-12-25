export const DM_P2P_FALLBACK_TIMEOUT_MS = 4500;

export function shouldPreferP2PForDmCall(opts: {
  isDmCall: boolean;
  isBotCall: boolean;
  hasLocalVideo: boolean;
  hasScreenShare: boolean;
  forceSfu?: boolean;
}): boolean {
  if (!opts.isDmCall) return false;
  if (opts.isBotCall) return false;
  if (opts.hasLocalVideo || opts.hasScreenShare) return false;
  if (opts.forceSfu) return false;
  return true;
}
