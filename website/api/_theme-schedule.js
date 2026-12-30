// Lịch mở theme theo mùa. Nằm trong cấu hình từ xa mà app đọc công khai.
// App tự so giờ: core/src/theme_schedule.rs. Đổi mặc định thì đổi ở cả hai nơi.
export const CONFIG_ID = 'remote_config_current';
export const THEME_MODES = ['off', 'on', 'scheduled'];

const THEMES = {
  lunar: { label: 'Theme Tết', fallback: { mode: 'off', invite: true } },
  christmas: { label: 'Theme Giáng sinh', fallback: { mode: 'on', invite: false } },
};
const MAX_SPAN_MS = 366 * 86_400_000;

const isTime = (value) => Number.isSafeInteger(value) && value > 0;

function readEntry(raw, fallback) {
  if (!raw || typeof raw !== 'object' || !THEME_MODES.includes(raw.mode)) return { ...fallback };
  return {
    mode: raw.mode,
    invite: raw.invite === true,
    ...(isTime(raw.startsAt) && { startsAt: raw.startsAt }),
    ...(isTime(raw.endsAt) && { endsAt: raw.endsAt }),
  };
}

/** Lịch đang lưu, theme nào thiếu thì lấy mặc định. */
export function readThemeSchedule(raw) {
  return Object.fromEntries(
    Object.entries(THEMES).map(([theme, { fallback }]) => [theme, readEntry(raw?.[theme], fallback)])
  );
}

/** Ghép thay đổi của admin vào lịch đang lưu. Trả về `{ schedule }` hoặc `{ error }`. */
export function mergeThemeSchedule(current, changes, now = Date.now()) {
  const themes = changes && typeof changes === 'object' ? Object.keys(changes) : [];
  if (!themes.length || themes.some((theme) => !Object.hasOwn(THEMES, theme))) {
    return { error: 'Theme không hợp lệ.' };
  }
  const schedule = readThemeSchedule(current);
  for (const theme of themes) {
    const { label } = THEMES[theme];
    const next = changes[theme];
    if (!THEME_MODES.includes(next?.mode)) return { error: `${label}: chế độ không hợp lệ.` };
    const entry = { mode: next.mode, invite: next.invite === true };
    if (next.mode === 'scheduled') {
      const { startsAt, endsAt } = next;
      if (!isTime(startsAt) || !isTime(endsAt)) return { error: `${label}: cần chọn cả ngày mở và ngày đóng.` };
      if (endsAt <= startsAt) return { error: `${label}: ngày đóng phải sau ngày mở.` };
      if (endsAt <= now) return { error: `${label}: ngày đóng đã qua.` };
      if (endsAt - startsAt > MAX_SPAN_MS) return { error: `${label}: lịch dài nhất là một năm.` };
      Object.assign(entry, { startsAt, endsAt });
    } else if (next.mode === 'on') {
      // Lúc bật là mã của đợt này: bật lại lần sau thì app mời lại.
      const before = schedule[theme];
      entry.startsAt = before.mode === 'on' && before.startsAt ? before.startsAt : now;
    }
    schedule[theme] = entry;
  }
  return { schedule };
}
