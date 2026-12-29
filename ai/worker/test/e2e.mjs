// Chạy Worker thật trong workerd, với mô hình ngôn ngữ giả. Chạy sau `worker-build --release`:
//   npm i --no-save miniflare@4.20260529.0
//   node test/e2e.mjs <catalog.bin tạo từ ví dụ fake_catalog>
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { Miniflare } from 'miniflare';

const root = path.resolve(import.meta.dirname, '../build');
const walk = (dir) =>
  fs.readdirSync(dir, { withFileTypes: true }).flatMap((f) => {
    if (f.name.startsWith('.')) return [];
    const full = path.join(dir, f.name);
    return f.isDirectory() ? walk(full) : [full];
  });
const entry = path.join(root, 'index.js');
const modules = [entry, ...walk(root).filter((f) => f !== entry && /\.(js|wasm)$/.test(f))].map((file) => ({
  type: file.endsWith('.wasm') ? 'CompiledWasm' : 'ESModule',
  path: file,
}));
const catalog = fs.readFileSync(process.argv[2]);
const album = {
  reply: 'Đã rõ.',
  album: {
    title: 'Đêm mưa',
    songs: 6,
    examples: [{ title: 'Bài 5', artist: 'Ca sĩ 1' }, { title: 'Bịa', artist: 'Bịa' }],
  },
};
// JSON.stringify không thoát chữ có dấu, còn script nhúng thì cần chỉ có ASCII.
const ascii = (value) =>
  JSON.stringify(JSON.stringify(value)).replace(/[^\x20-\x7e]/g, (c) => `\\u${c.charCodeAt(0).toString(16).padStart(4, '0')}`);

const mf = new Miniflare({
  workers: [
    {
      name: 'main',
      modulesRoot: root,
      modules,
      compatibilityDate: '2026-04-01',
      serviceBindings: { ASSETS: () => new Response(catalog) },
      wrappedBindings: { AI: { scriptName: 'fake-ai' } },
    },
    {
      name: 'fake-ai',
      modules: true,
      script: `export default () => { class Ai { async run(model, input) {
        const hello = input.messages.at(-1).content.startsWith('hello');
        return { choices: [{ message: { content: hello ? ${ascii({ reply: 'Chào bạn.' })} : ${ascii(album)} } }] };
      } } return new Ai(); }`,
    },
  ],
});
async function post(route, body) {
  const text = typeof body === 'string' ? body : JSON.stringify(body);
  const res = await mf.dispatchFetch(`http://ai${route}`, { method: 'POST', body: text });
  return { status: res.status, ...(await res.json()) };
}
const say = (content, role = 'user') => ({ messages: [{ role, content }] });

try {
  const seeds = [{ title: 'Bài 99 (Official MV)', artist: 'Ca sĩ 33 - Topic' }, { title: 'zz', artist: 'zz' }];
  const found = await post('/recommend', { seeds, limit: 3 });
  assert.deepEqual([found.status, found.matched, found.tracks.length], [200, 1, 3]);
  assert.equal((await post('/recommend', { seeds: seeds.slice(1) })).matched, 0);
  assert.deepEqual(await post('/chat', say('hello')), { status: 200, ok: true, reply: 'Chào bạn.', album: null, noMatch: false });
  const made = await post('/chat', say('nhạc mưa'));
  assert.equal(made.reply, 'Đã rõ.');
  assert.deepEqual([made.album.title, made.album.tracks.length], ['Đêm mưa', 6]);
  assert.deepEqual(made.album.tracks[0], { title: 'Bài 5', artist: 'Ca sĩ 1' });
  assert.equal((await post('/chat', say('x', 'system'))).status, 400);
  assert.equal((await post('/recommend', 'hỏng')).status, 400);
  assert.equal((await post('/khac', {})).status, 404);
  console.log('Đạt');
} finally {
  await mf.dispose();
}
