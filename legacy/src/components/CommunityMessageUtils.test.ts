import { describe, expect, it } from 'vitest';
import { createMessageMergeQueue, mergeMessagesNative, sortMessagesNative } from './CommunityMessageUtils';
import type { CommunityMessage } from '../types';

const msg = (id: string, created_at: string): CommunityMessage =>
  ({ id, created_at, message: id } as unknown as CommunityMessage);

describe('CommunityMessageUtils', () => {
  it('sorts messages chronologically (JS fallback)', async () => {
    const out = await sortMessagesNative([msg('b', '2024-01-02T00:00:00Z'), msg('a', '2024-01-01T00:00:00Z')]);
    expect(out.map(m => m.id)).toEqual(['a', 'b']);
  });

  it('merges without duplicating ids (JS fallback)', async () => {
    const out = await mergeMessagesNative([msg('a', '2024-01-01T00:00:00Z')], [
      msg('a', '2024-01-01T00:00:00Z'),
      msg('b', '2024-01-02T00:00:00Z'),
    ]);
    expect(out.map(m => m.id)).toEqual(['a', 'b']);
  });

  it('serializes concurrent merges through the queue', async () => {
    let current: CommunityMessage[] = [];
    const queue = createMessageMergeQueue(merged => { current = merged; });
    await Promise.all([
      queue([msg('a', '2024-01-01T00:00:00Z')], () => current),
      queue([msg('b', '2024-01-02T00:00:00Z')], () => current),
    ]);
    expect(current.map(m => m.id)).toEqual(['a', 'b']);
  });
});