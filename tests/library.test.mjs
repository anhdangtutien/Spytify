// Chạy: node --test tests/
import assert from 'node:assert/strict';
import { test } from 'node:test';
import { cleanTrackIds, quotePostgrestList } from '../website/api/library.js';

test('id bài hát được thoát dấu nháy và gạch chéo ngược', () => {
  assert.equal(quotePostgrestList(['yt_1', 'https://a.b/c?d=1,2']), '"yt_1","https://a.b/c?d=1,2"');
  assert.equal(quotePostgrestList(['a"),x\\']), '"a\\"),x\\\\"');
});

test('danh sách id bỏ mục trống, trùng và giới hạn 500', () => {
  assert.deepEqual(cleanTrackIds(['a', ' a ', '', null, 'b']), ['a', 'b']);
  assert.deepEqual(cleanTrackIds('a'), []);
  assert.equal(cleanTrackIds(Array.from({ length: 600 }, (_, i) => `t${i}`)).length, 500);
});
