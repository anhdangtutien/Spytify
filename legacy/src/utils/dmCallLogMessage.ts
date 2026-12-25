import { LanguageCode, pickLang } from '../locales/i18n';

export const DM_CALL_LOG_PREFIX = '__spytify_call_log__:';

export interface DmCallLogPayload {
  status: 'active' | 'ended';
  durationSec?: number;
}

export function encodeDmCallLogContent(payload: DmCallLogPayload): string {
  const clean: DmCallLogPayload =
    payload.status === 'ended' && typeof payload.durationSec === 'number' && Number.isFinite(payload.durationSec)
      ? { status: 'ended', durationSec: Math.max(0, Math.round(payload.durationSec)) }
      : { status: payload.status };
  return `${DM_CALL_LOG_PREFIX}${JSON.stringify(clean)}`;
}

export function parseDmCallLogContent(content: string | null | undefined): DmCallLogPayload | null {
  if (!content || !content.startsWith(DM_CALL_LOG_PREFIX)) {
    return null;
  }
  const rawJson = content.slice(DM_CALL_LOG_PREFIX.length);
  try {
    const parsed = JSON.parse(rawJson) as Record<string, unknown>;
    if (!parsed || (parsed.status !== 'active' && parsed.status !== 'ended')) {
      return null;
    }
    if (parsed.status === 'active') {
      return { status: 'active' };
    }
    const rawDuration = parsed.durationSec;
    const durationSec =
      typeof rawDuration === 'number' && Number.isFinite(rawDuration)
        ? Math.max(0, Math.round(rawDuration))
        : undefined;
    return durationSec !== undefined ? { status: 'ended', durationSec } : { status: 'ended' };
  } catch {
    return null;
  }
}

export function formatDmCallLogText(payload: DmCallLogPayload, language: LanguageCode): string {
  if (payload.status === 'active') {
    return pickLang(language, {
      vi: 'đã bắt đầu cuộc gọi.',
      en: 'started a call.',
      ja: '通話を開始しました。',
      zh: '发起了通话。',
      ko: '통화를 시작했습니다.',
    });
  }

  const secs = Math.max(0, Math.round(payload.durationSec ?? 0));
  if (secs < 60) {
    return pickLang(language, {
      vi: 'đã bắt đầu cuộc gọi kéo dài trong vài giây.',
      en: 'started a call that lasted a few seconds.',
      ja: '数秒間の通話を開始しました。',
      zh: '发起了通话，持续了几秒钟。',
      ko: '몇 초간 이어진 통화를 시작했습니다.',
    });
  }

  if (secs < 3600) {
    const mins = Math.max(1, Math.round(secs / 60));
    return pickLang(language, {
      vi: `đã bắt đầu cuộc gọi kéo dài ${mins} phút.`,
      en: `started a call that lasted ${mins} ${mins === 1 ? 'minute' : 'minutes'}.`,
      ja: `${mins}分間の通話を開始しました。`,
      zh: `发起了通话，持续了 ${mins} 分钟。`,
      ko: `${mins}분간 이어진 통화를 시작했습니다.`,
    });
  }

  const hours = Math.floor(secs / 3600);
  const remMins = Math.round((secs % 3600) / 60);
  return pickLang(language, {
    vi:
      remMins > 0
        ? `đã bắt đầu cuộc gọi kéo dài ${hours} giờ ${remMins} phút.`
        : `đã bắt đầu cuộc gọi kéo dài ${hours} giờ.`,
    en:
      remMins > 0
        ? `started a call that lasted ${hours} ${hours === 1 ? 'hour' : 'hours'} ${remMins} ${remMins === 1 ? 'minute' : 'minutes'}.`
        : `started a call that lasted ${hours} ${hours === 1 ? 'hour' : 'hours'}.`,
    ja:
      remMins > 0
        ? `${hours}時間${remMins}分の通話を開始しました。`
        : `${hours}時間の通話を開始しました。`,
    zh:
      remMins > 0
        ? `发起了通话，持续了 ${hours} 小时 ${remMins} 分钟。`
        : `发起了通话，持续了 ${hours} 小时。`,
    ko:
      remMins > 0
        ? `${hours}시간 ${remMins}분간 이어진 통화를 시작했습니다.`
        : `${hours}시간 동안 이어진 통화를 시작했습니다.`,
  });
}
