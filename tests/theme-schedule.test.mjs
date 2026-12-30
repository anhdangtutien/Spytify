// Chạy: node --test tests/theme-schedule.test.mjs
// Cơ sở dữ liệu là giả, không chạm máy chủ thật.
import assert from 'node:assert/strict';
import { beforeEach, test } from 'node:test';
import { resetRateLimiterForTests, signSpytifySessionToken } from '../website/api/_security.js';
import { mergeThemeSchedule, readThemeSchedule } from '../website/api/_theme-schedule.js';
import { ADMIN_CONFIRM_HEADER, ADMIN_SESSION_HEADER, signAdminToken } from '../website/api/_admin-access.js';
import adminConfig from '../website/api/admin-config.js';

process.env.SUPABASE_URL = 'https://db.test';
process.env.SUPABASE_SERVICE_ROLE_KEY = 'test-only';
process.env.SPYTIFY_SESSION_SECRET = 'test-only-session-secret';

const ADMIN = 'usr_ea9b7b2f6f64c38be1';
const AN = `usr_${'a'.repeat(18)}`;
const DAY = 86_400_000;
const NOW = Date.now();
const TET = { mode: 'scheduled', invite: true, startsAt: NOW + DAY, endsAt: NOW + 20 * DAY };

let stored;
let logs;
let readFails;

globalThis.fetch = async (url, options = {}) => {
  const target = decodeURIComponent(String(url));
  const body = options.body && JSON.parse(options.body);
  const method = options.method || 'GET';
  let data = [];
  let ok = true;
  if (target.includes('spytify_profiles')) data = [{ id: target.includes(ADMIN) ? ADMIN : AN, username: 'x' }];
  else if (target.includes('spytify_admin_audit_logs')) logs.push(body);
  else if (target.includes('spytify_direct_messages')) {
    if (method === 'GET') {
      ok = !readFails;
      data = stored ? [{ content: JSON.stringify(stored) }] : [];
    } else {
      stored = JSON.parse(body.content);
      data = [{ id: 'remote_config_current' }];
    }
  }
  return { ok, status: ok ? 200 : 500, json: async () => data, text: async () => JSON.stringify(data) };
};

beforeEach(() => {
  resetRateLimiterForTests();
  stored = { version: '1.5.8', minSupportedVersion: '1.4.0', broadcast: null };
  logs = [];
  readFails = false;
});

async function call(body, userId = ADMIN) {
  const res = {
    setHeader() {},
    end(text) {
      this.body = JSON.parse(text);
    },
  };
  const token = signSpytifySessionToken({ userId, secret: process.env.SPYTIFY_SESSION_SECRET });
  const headers = { authorization: `Bearer ${token}` };
  if (userId === ADMIN) {
    headers[ADMIN_SESSION_HEADER] = signAdminToken('session', { id: ADMIN, token_version: 1 });
    headers[ADMIN_CONFIRM_HEADER] = signAdminToken('confirm', { id: ADMIN, token_version: 1 });
  }
  await adminConfig({ method: 'POST', url: '/', query: {}, body, headers, socket: { remoteAddress: '192.0.2.1' } }, res);
  return res;
}

test('chưa đặt gì thì theme Tết tắt, Giáng sinh mở như trước giờ', () => {
  assert.deepEqual(readThemeSchedule(undefined), {
    lunar: { mode: 'off', invite: true },
    christmas: { mode: 'on', invite: false },
  });
});

test('lịch sai bị từ chối', () => {
  for (const change of [
    { mode: 'scheduled', startsAt: TET.startsAt },
    { ...TET, endsAt: TET.startsAt },
    { ...TET, startsAt: NOW - 9 * DAY, endsAt: NOW - DAY },
    { ...TET, endsAt: NOW + 900 * DAY },
    { ...TET, startsAt: '2027-01-23' },
    { mode: 'forever' },
    null,
  ]) {
    assert.ok(mergeThemeSchedule(undefined, { lunar: change }, NOW).error, JSON.stringify(change));
  }
  assert.ok(mergeThemeSchedule(undefined, { constructor: TET }, NOW).error);
  assert.ok(mergeThemeSchedule(undefined, {}, NOW).error);
});

test('bật tay giữ nguyên lúc bật, tắt rồi bật lại thì thành đợt mới', () => {
  const on = { lunar: { mode: 'on', invite: true } };
  const first = mergeThemeSchedule(undefined, on, 1000).schedule;
  assert.equal(first.lunar.startsAt, 1000);
  assert.equal(mergeThemeSchedule(first, on, 2000).schedule.lunar.startsAt, 1000);
  const off = mergeThemeSchedule(first, { lunar: { mode: 'off' } }, 3000).schedule;
  assert.equal(mergeThemeSchedule(off, on, 4000).schedule.lunar.startsAt, 4000);
});

test('lưu lịch không đụng phần cấu hình khác và có ghi nhật ký', async () => {
  const res = await call({ action: 'update_theme_schedule', changes: { lunar: TET } });
  assert.equal(res.statusCode, 200);
  assert.deepEqual(stored.themeSchedule.lunar, TET);
  assert.equal(stored.themeSchedule.christmas.mode, 'on');
  assert.equal(stored.version, '1.5.8');
  assert.equal(stored.minSupportedVersion, '1.4.0');
  assert.equal(logs[0].action, 'update_theme_schedule');
  assert.equal(logs[0].before_data.lunar.mode, 'off');
  assert.deepEqual((await call({ action: 'get_theme_schedule' })).body.schedule.lunar, TET);
});

test('phát hành hay gửi thông báo không làm mất lịch theme', async () => {
  stored.themeSchedule = { lunar: TET };
  const publish = { action: 'publish_config', config: { version: '2.0.9', themeSchedule: { lunar: { mode: 'on' } } } };
  assert.equal((await call(publish)).statusCode, 200);
  assert.equal(stored.version, '2.0.9');
  assert.deepEqual(stored.themeSchedule, { lunar: TET });
  readFails = true;
  assert.equal((await call(publish)).statusCode, 502);
});

test('người không phải admin không đổi được lịch', async () => {
  const res = await call({ action: 'update_theme_schedule', changes: { lunar: TET } }, AN);
  assert.equal(res.statusCode, 403);
  assert.equal(stored.themeSchedule, undefined);
});
