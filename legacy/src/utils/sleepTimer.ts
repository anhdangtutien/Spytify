import { LanguageCode, pickLang } from '../locales/i18n';

export const SLEEP_TIMER_END_OF_TRACK = 0;
export const SLEEP_TIMER_END_OF_ALBUM = -1;
export const MAX_CUSTOM_SLEEP_MINUTES = 1440; // 24 hours

export interface SleepTimerTrackLike {
  id?: string;
  path_or_url?: string;
  title?: string;
  artist?: string;
}

export function parseCustomSleepMinutes(hoursRaw: string, minutesRaw: string): number | null {
  const hStr = (hoursRaw ?? '').trim();
  const mStr = (minutesRaw ?? '').trim();

  if (hStr !== '' && !/^\d+$/.test(hStr)) return null;
  if (mStr !== '' && !/^\d+$/.test(mStr)) return null;

  const hours = hStr === '' ? 0 : parseInt(hStr, 10);
  const mins = mStr === '' ? 0 : parseInt(mStr, 10);
  const total = hours * 60 + mins;

  if (!Number.isFinite(total) || total <= 0) return null;
  return Math.min(MAX_CUSTOM_SLEEP_MINUTES, total);
}

export function formatSleepDurationLabel(minutes: number, language: LanguageCode): string {
  const safeMins = Math.max(1, Math.round(minutes));
  const hours = Math.floor(safeMins / 60);
  const remMins = safeMins % 60;

  if (hours <= 0) {
    return pickLang(language, {
      vi: `${safeMins} phút`,
      en: `${safeMins} ${safeMins === 1 ? 'minute' : 'minutes'}`,
      ja: `${safeMins}分`,
      zh: `${safeMins}分钟`,
      ko: `${safeMins}분`,
    });
  }

  if (remMins === 0) {
    return pickLang(language, {
      vi: `${hours} giờ`,
      en: `${hours} ${hours === 1 ? 'hour' : 'hours'}`,
      ja: `${hours}時間`,
      zh: `${hours}小时`,
      ko: `${hours}시간`,
    });
  }

  return pickLang(language, {
    vi: `${hours} giờ ${remMins} phút`,
    en: `${hours}h ${remMins}m`,
    ja: `${hours}時間${remMins}分`,
    zh: `${hours}小时${remMins}分钟`,
    ko: `${hours}시간 ${remMins}분`,
  });
}

export function formatSleepTimerRemaining(
  sleepTimerMinutes: number | null,
  remainingSecs: number | null,
  language: LanguageCode,
  compact = false
): string {
  if (sleepTimerMinutes === null) {
    return pickLang(language, {
      vi: 'Tắt',
      en: 'Off',
      ja: 'オフ',
      zh: '关',
      ko: '끔',
    });
  }

  if (sleepTimerMinutes === SLEEP_TIMER_END_OF_TRACK) {
    return compact
      ? pickLang(language, {
          vi: 'Hết bài',
          en: 'End',
          ja: '曲末',
          zh: '曲终',
          ko: '곡끝',
        })
      : pickLang(language, {
          vi: 'Hết bài',
          en: 'End of track',
          ja: '曲の終了後',
          zh: '本曲结束',
          ko: '곡 종료 시',
        });
  }

  if (sleepTimerMinutes === SLEEP_TIMER_END_OF_ALBUM) {
    return compact
      ? pickLang(language, {
          vi: 'Hết album',
          en: 'Album',
          ja: 'アルバム末',
          zh: '专辑末',
          ko: '앨범끝',
        })
      : pickLang(language, {
          vi: 'Hết album',
          en: 'End of album',
          ja: 'アルバム終了後',
          zh: '本专辑结束',
          ko: '앨범 종료 시',
        });
  }

  if (remainingSecs !== null && remainingSecs > 0) {
    const total = Math.floor(remainingSecs);
    const h = Math.floor(total / 3600);
    const m = Math.floor((total % 3600) / 60);
    const s = total % 60;
    if (h > 0) {
      return `${h}:${m.toString().padStart(2, '0')}:${s.toString().padStart(2, '0')}`;
    }
    return `${m}:${s.toString().padStart(2, '0')}`;
  }

  return `${sleepTimerMinutes}m`;
}

export function shouldStopAtEndOfAlbum(params: {
  currentTrack: SleepTimerTrackLike | null;
  queue: SleepTimerTrackLike[];
  isManualSkip: boolean;
  sleepTimerMinutes: number | null;
}): boolean {
  if (params.isManualSkip) return false;
  if (params.sleepTimerMinutes !== SLEEP_TIMER_END_OF_ALBUM) return false;

  const { currentTrack, queue } = params;
  if (!currentTrack || queue.length === 0) return true;

  const curPath = currentTrack.path_or_url;
  const curTitle = currentTrack.title?.trim().toLowerCase();
  const curArtist = currentTrack.artist?.trim().toLowerCase();

  const curIdx = queue.findIndex(t =>
    (currentTrack.id && t.id === currentTrack.id) ||
    (curPath && t.path_or_url && t.path_or_url === curPath) ||
    (curTitle &&
      curArtist &&
      t.title?.trim().toLowerCase() === curTitle &&
      t.artist?.trim().toLowerCase() === curArtist)
  );

  return curIdx === -1 || curIdx >= queue.length - 1;
}
