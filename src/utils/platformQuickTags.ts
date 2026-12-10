import { LanguageCode, pickLang } from '../locales/i18n';

export type OnlinePlatformKey = 'youtube' | 'soundcloud' | 'audius';

export interface PlatformQuickTag {
  id: string;
  label: string;
  query: string;
  trendingCategory?: string;
  isTrending?: boolean;
}

/**
 * Returns 7 curated Trending + Music Genre quick-discovery chips per online platform
 * across all 5 supported languages (avoiding hardcoded individual artist names).
 */
export function getPlatformQuickTags(
  platform: OnlinePlatformKey,
  language: LanguageCode,
  year: number = new Date().getFullYear()
): PlatformQuickTag[] {
  if (platform === 'youtube') {
    return [
      {
        id: 'yt_trending',
        label: pickLang(language, {
          vi: 'Thịnh hành YouTube',
          en: 'YouTube Trending',
          ja: 'YouTube 急上昇',
          zh: 'YouTube 热门趋势',
          ko: 'YouTube 인기 급상승',
        }),
        query: `youtube music trending hits ${year} official audio`,
        trendingCategory: 'all',
        isTrending: true,
      },
      {
        id: 'yt_vpop',
        label: pickLang(language, {
          vi: 'V-Pop Thịnh Hành',
          en: 'V-Pop Hits',
          ja: 'V-Pop ヒッツ',
          zh: '越南流行 V-Pop',
          ko: 'V-Pop 히트',
        }),
        query: `vpop hits ${year} official audio`,
        trendingCategory: 'vpop',
      },
      {
        id: 'yt_usuk',
        label: pickLang(language, {
          vi: 'US/UK Pop',
          en: 'US/UK Pop',
          ja: '洋楽ポップ',
          zh: '欧美流行',
          ko: 'US/UK 팝',
        }),
        query: `us uk pop top hits ${year} official audio`,
        trendingCategory: 'usuk',
      },
      {
        id: 'yt_kpop',
        label: pickLang(language, {
          vi: 'K-Pop Viral',
          en: 'K-Pop Viral',
          ja: 'K-Pop バイラル',
          zh: '韩流 K-Pop',
          ko: 'K-Pop 바이럴',
        }),
        query: `kpop viral hits ${year} official audio`,
        trendingCategory: 'kpop',
      },
      {
        id: 'yt_jpop',
        label: pickLang(language, {
          vi: 'J-Pop & Anime',
          en: 'J-Pop & Anime',
          ja: 'J-Pop・アニメ',
          zh: 'J-Pop 与动漫',
          ko: 'J-Pop & 애니',
        }),
        query: `jpop anime opening hits ${year} official audio`,
        trendingCategory: 'jpop',
      },
      {
        id: 'yt_lofi',
        label: pickLang(language, {
          vi: 'Lo-Fi & Chill',
          en: 'Lo-Fi & Chill',
          ja: 'Lo-Fi・チル',
          zh: 'Lo-Fi 与松弛',
          ko: 'Lo-Fi & 칠',
        }),
        query: 'lofi hip hop chill beats study',
        trendingCategory: 'lofi',
      },
      {
        id: 'yt_hiphop',
        label: pickLang(language, {
          vi: 'Hip-Hop & R&B',
          en: 'Hip-Hop & R&B',
          ja: 'ヒップホップ＆R&B',
          zh: '说唱与 R&B',
          ko: '힙합 & R&B',
        }),
        query: `hip hop r&b top hits ${year} official audio`,
        trendingCategory: 'hiphop',
      },
    ];
  }

  if (platform === 'soundcloud') {
    return [
      {
        id: 'sc_trending',
        label: pickLang(language, {
          vi: 'Thịnh hành SoundCloud',
          en: 'SoundCloud Trending',
          ja: 'SoundCloud トレンド',
          zh: 'SoundCloud 热门趋势',
          ko: 'SoundCloud 인기 차트',
        }),
        query: `trending hits remix ${year}`,
        trendingCategory: 'soundcloud',
        isTrending: true,
      },
      {
        id: 'sc_remix',
        label: pickLang(language, {
          vi: 'Remix & Mashup',
          en: 'Remix & Mashup',
          ja: 'リミックス＆マッシュアップ',
          zh: '混音与串烧',
          ko: '리믹스 & 매시업',
        }),
        query: `viral remix mashup ${year}`,
      },
      {
        id: 'sc_indie',
        label: pickLang(language, {
          vi: 'Indie & Chill',
          en: 'Indie & Bedroom Pop',
          ja: 'インディー＆チル',
          zh: '独立与卧室流行',
          ko: '인디 & 칠',
        }),
        query: 'indie bedroom pop chill',
      },
      {
        id: 'sc_rap',
        label: pickLang(language, {
          vi: 'Rap & Underground',
          en: 'Underground Rap',
          ja: 'アンダーグラウンド・ラップ',
          zh: '地下说唱与 Trap',
          ko: '언더그라운드 랩',
        }),
        query: 'underground rap hip hop trap',
      },
      {
        id: 'sc_lofi',
        label: pickLang(language, {
          vi: 'Lo-Fi Beats',
          en: 'Lo-Fi Beats',
          ja: 'Lo-Fi ビーツ',
          zh: 'Lo-Fi 节拍',
          ko: 'Lo-Fi 비트',
        }),
        query: 'lofi hip hop beats chill',
      },
      {
        id: 'sc_house',
        label: pickLang(language, {
          vi: 'Deep House Mix',
          en: 'Deep House Mix',
          ja: 'ディープハウス・ミックス',
          zh: '深邃浩室混音',
          ko: '딥 하우스 믹스',
        }),
        query: 'deep house club dj mix',
      },
      {
        id: 'sc_acoustic',
        label: pickLang(language, {
          vi: 'Acoustic & Cover',
          en: 'Acoustic & Cover',
          ja: 'アコースティック＆カバー',
          zh: '原声与翻唱',
          ko: '어쿠스틱 & 커버',
        }),
        query: 'acoustic guitar cover chill',
      },
    ];
  }

  return [
    {
      id: 'au_trending',
      label: pickLang(language, {
        vi: 'Thịnh hành Audius',
        en: 'Audius Trending',
        ja: 'Audius トレンド',
        zh: 'Audius 热门榜单',
        ko: 'Audius 인기 차트',
      }),
      query: 'trending electronic hits',
      trendingCategory: 'audius',
      isTrending: true,
    },
    {
      id: 'au_edm',
      label: pickLang(language, {
        vi: 'EDM & Festival',
        en: 'EDM & Festival',
        ja: 'EDM・フェス',
        zh: '电子舞曲与电音节',
        ko: 'EDM & 페스티벌',
      }),
      query: 'edm festival electronic',
    },
    {
      id: 'au_house',
      label: pickLang(language, {
        vi: 'House & Techno',
        en: 'House & Techno',
        ja: 'ハウス＆テクノ',
        zh: '浩室与科技舞曲',
        ko: '하우스 & 테크노',
      }),
      query: 'deep house techno electronic',
    },
    {
      id: 'au_futurebass',
      label: pickLang(language, {
        vi: 'Future Bass & Trap',
        en: 'Future Bass & Trap',
        ja: 'フューチャーベース＆トラップ',
        zh: '未来贝斯与 Trap',
        ko: '퓨처 베이스 & 트랩',
      }),
      query: 'future bass trap',
    },
    {
      id: 'au_synthwave',
      label: pickLang(language, {
        vi: 'Synthwave Đêm',
        en: 'Synthwave & Retro',
        ja: 'シンセウェーブ',
        zh: '合成器波复古',
        ko: '신스웨이브',
      }),
      query: 'synthwave retrowave cyber',
    },
    {
      id: 'au_phonk',
      label: pickLang(language, {
        vi: 'Phonk & Bass',
        en: 'Phonk & Bass',
        ja: 'Phonk・ベース',
        zh: 'Phonk 与重低音',
        ko: '펑크 & 베이스',
      }),
      query: 'phonk bass boosted',
    },
    {
      id: 'au_lofi',
      label: pickLang(language, {
        vi: 'Lo-Fi & Ambient',
        en: 'Lo-Fi & Ambient',
        ja: 'Lo-Fi・アンビエント',
        zh: 'Lo-Fi 与氛围音乐',
        ko: 'Lo-Fi & 앰비언트',
      }),
      query: 'lofi ambient study beats',
    },
  ];
}
