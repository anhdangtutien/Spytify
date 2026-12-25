// Centralised, typed label catalogue for Spy Jam UI strings.
// Keeping the 5-language objects here shrinks CommunityView and makes the copy
// easy to audit/lint instead of repeating `pickLang(language, {...})` inline.
import type { LanguageCode } from '../locales/i18n';
import { pickLang } from '../locales/i18n';

export type CommunityLabel = { vi: string; en: string; ja: string; zh: string; ko: string };

export const COMMUNITY_LABELS = {
  attachFile: {
    vi: 'Tải Lên Tệp', en: 'Upload File', ja: 'ファイルをアップロード', zh: '上传文件', ko: '파일 업로드',
  },
  attachImage: {
    vi: 'Tải Lên Ảnh', en: 'Upload Image', ja: '画像をアップロード', zh: '上传图片', ko: '이미지 업로드',
  },
  sendImage: {
    vi: 'Gửi Ảnh', en: 'Send Image', ja: '画像を送信', zh: '发送图片', ko: '이미지 보내기',
  },
  shareAlbum: {
    vi: 'Chia sẻ Album', en: 'Share Album', ja: 'アルバムを共有', zh: '分享专辑', ko: '앨범 공유',
  },
  comingSoonPoll: {
    vi: 'Tạo khảo sát — sắp có', en: 'Create poll — coming soon', ja: '投票を作成 — 近日公開', zh: '创建投票 — 即将推出', ko: '투표 만들기 — 곧 제공',
  },
  comingSoonSchedule: {
    vi: 'Lên lịch tin nhắn — sắp có', en: 'Schedule message — coming soon', ja: 'メッセージ予約 — 近日公開', zh: '定时消息 — 即将推出', ko: '메시지 예약 — 곧 제공',
  },
  comingSoonVoiceNote: {
    vi: 'Lưu Tin Nhắn Thoại — sắp có', en: 'Save voice note — coming soon', ja: 'ボイスメモ保存 — 近日公開', zh: '保存语音消息 — 即将推出', ko: '음성 메시지 저장 — 곧 제공',
  },
  attachTooltip: {
    vi: 'Đính kèm', en: 'Attach', ja: '添付', zh: '附件', ko: '첨부',
  },
  composerActions: {
    vi: 'Đính kèm / hành động', en: 'Attach / actions', ja: '添付 / アクション', zh: '附件 / 操作', ko: '첨부 / 작업',
  },
} satisfies Record<string, CommunityLabel>;

export const communityLabel = (language: LanguageCode | string, key: keyof typeof COMMUNITY_LABELS): string =>
  pickLang(language, COMMUNITY_LABELS[key]);