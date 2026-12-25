import { describe, expect, it } from 'vitest';
// @ts-expect-error -- @types/node is not installed in workspace dependencies
import { readFileSync } from 'node:fs';
import karaokeModalSource from '../components/KaraokeModal.tsx?raw';
import albumsViewSource from '../components/AlbumsView.tsx?raw';
import imageCropModalSource from '../components/ImageCropModal.tsx?raw';
import updateModalSource from '../components/UpdateModal.tsx?raw';
import whatsNewModalSource from '../components/WhatsNewModal.tsx?raw';
import onboardingTourSource from '../components/OnboardingTour.tsx?raw';
import audioVisualizerSource from '../components/AudioVisualizer.tsx?raw';
import communityViewSource from '../components/CommunityView.tsx?raw';
import trackTableSource from '../components/TrackTable.tsx?raw';
import iconsSource from '../components/Icons.tsx?raw';
import homeViewSource from '../components/HomeTrendingView.tsx?raw';
import heroCarouselRaw from '../components/home/HeroCarousel.tsx?raw';
// The hero markup moved into home/HeroCarousel.tsx during the Home split, so the
// contrast assertions scan both raw sources together.
const homeTrendingViewSource = homeViewSource + '\n' + heroCarouselRaw;
import equalizerModalSource from '../components/EqualizerModal.tsx?raw';
import customTitleBarSource from '../components/CustomTitleBar.tsx?raw';
import authModalSource from '../components/AuthModal.tsx?raw';
import profileViewSource from '../components/ProfileView.tsx?raw';
import playerBarSource from '../components/PlayerBar.tsx?raw';
import searchViewSource from '../components/SearchView.tsx?raw';
import aiMixViewSource from '../components/AiMixView.tsx?raw';
import christmasOverlaySource from '../components/ChristmasOverlay.tsx?raw';
import splashScreenSource from '../components/SplashScreen.tsx?raw';
import musicCatalogViewSource from '../components/MusicCatalogView.tsx?raw';
import appSource from '../App.tsx?raw';
import livekitSource from '../services/livekit.ts?raw';
import { getReadableAccentColor, formatCleanNotificationText } from '../utils/trackUtils';
import { pickLang } from '../locales/i18n';

const indexCss: string = readFileSync(new URL('../index.css', import.meta.url), 'utf8');
const indexHtml: string = readFileSync(new URL('../../index.html', import.meta.url), 'utf8');
const themeInitJs: string = readFileSync(new URL('../../public/theme-init.js', import.meta.url), 'utf8');

describe('Light mode CSS & contrast safeguards', () => {
  it('sets light color-scheme and scopes inversions away from data-keep-dark regions', () => {
    expect(indexCss).toMatch(/html\.light-mode\s*\{[^}]*color-scheme:\s*light/i);
    expect(indexCss).toContain(':where(:not([data-keep-dark="true"], [data-keep-dark="true"] *))');
  });

  it('places white-text protection rules AFTER general .light-mode .text-white override', () => {
    const generalTextWhiteIdx = indexCss.indexOf('.light-mode .text-white:where(');
    expect(generalTextWhiteIdx).toBeGreaterThan(-1);

    const protectedSelectors = [
      '.light-mode .bg-slate-900.text-white',
      '.light-mode .bg-red-600.text-white',
      '.light-mode .bg-red-500.text-white',
      '.light-mode .bg-rose-500.text-white',
      '.light-mode .bg-emerald-600.text-white',
      '.light-mode .bg-black\\/80.text-white',
    ];

    for (const selector of protectedSelectors) {
      const idx = indexCss.indexOf(selector);
      expect(idx, `Missing white-text guard for ${selector}`).toBeGreaterThan(generalTextWhiteIdx);
    }
  });

  it('overrides dark-mode-only zinc text and surfaces without substring hover collisions or blanket backdrop whitening', () => {
    expect(indexCss).toContain('.light-mode .text-zinc-100:where(');
    expect(indexCss).toContain('.light-mode .text-zinc-200:where(');
    expect(indexCss).toContain('.light-mode .text-zinc-300:where(');
    expect(indexCss).toContain('.light-mode .text-white\\/90:where(');
    expect(indexCss).toContain('.light-mode .bg-zinc-950:where(');
    expect(indexCss).toContain('bg-zinc-900/');

    // Must not use substring match without token boundary or invert all .bg-black/80 modal backdrops
    expect(indexCss).not.toContain('.light-mode [class*="bg-[#0"]');
    expect(indexCss).not.toMatch(/\.light-mode\s+\.bg-black\\\/80\s*[,{]/);
  });

  it('marks dark media canvases with data-keep-dark="true" and avoids hardcoded dark inline colors in modals', () => {
    expect(albumsViewSource).toContain('data-keep-dark="true"');
    expect(imageCropModalSource).toContain('data-keep-dark="true"');
    expect(appSource).toContain('data-keep-dark="true"');

    expect(updateModalSource).not.toContain('#e4e4e7');
    expect(whatsNewModalSource).toContain('getContrastTextColor(accentColor)');
    expect(onboardingTourSource).not.toContain('rgba(255,255,255,0.22)');
  });

  it('uses a soft warm off-white palette while keeping inverted dark CTAs higher-precedence', () => {
    expect(indexCss).toContain('--light-bg-canvas: #ece9e2;');
    expect(indexCss).toContain('--light-bg-surface: #f4f2ec;');

    const bgWhiteIdx = indexCss.indexOf('.light-mode .bg-white:where(');
    const darkCtaIdx = indexCss.indexOf('.light-mode button.bg-white.text-black:where(');
    expect(bgWhiteIdx).toBeGreaterThan(-1);
    expect(darkCtaIdx).toBeGreaterThan(bgWhiteIdx);
  });

  it('adapts white and bright accent colors for Light Mode contrast while preserving Dark Mode hexes', () => {
    const srgbLin = (hexByte: string) => {
      const c = parseInt(hexByte, 16) / 255;
      return c <= 0.04045 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4);
    };
    const luminance = (hex: string) => {
      const clean = hex.replace('#', '');
      return (
        0.2126 * srgbLin(clean.slice(0, 2)) +
        0.7152 * srgbLin(clean.slice(2, 4)) +
        0.0722 * srgbLin(clean.slice(4, 6))
      );
    };

    expect(getReadableAccentColor('#FFFFFF', 'dark')).toBe('#ffffff');
    const softenedGold = getReadableAccentColor('#FFE600', 'dark');
    expect(softenedGold).toMatch(/^#[0-9a-f]{6}$/);
    expect(luminance(softenedGold)).toBeGreaterThan(luminance('#FFE600'));

    expect(getReadableAccentColor('#FFFFFF', 'light')).toBe('#1f242d');
    expect(getReadableAccentColor('#fff', 'light')).toBe('#1f242d');

    for (const brightHex of ['#FFE600', '#00E5FF', '#10B981', '#FF6B00']) {
      const adapted = getReadableAccentColor(brightHex, 'light');
      expect(adapted).toMatch(/^#[0-9a-f]{6}$/);
      expect(luminance(adapted), `${brightHex} -> ${adapted}`).toBeLessThanOrEqual(0.205);
    }

    expect(getReadableAccentColor('#FF2A55', 'light')).toBe('#ff2a55');
  });

  it('uses getReadableAccentColor in AudioVisualizer, CommunityView, and Icons and avoids inline white artist text', () => {
    expect(audioVisualizerSource).toContain('getReadableAccentColor');
    expect(communityViewSource).toContain('getReadableAccentColor');
    expect(iconsSource).toContain('getReadableAccentColor');
    expect(homeTrendingViewSource).not.toContain("color: isSelected ? accentColor : '#ffffff'");
  });

  it('keeps crossfade and toast notifications minimal and strips leading emoji/icon prefixes', () => {
    expect(formatCleanNotificationText('🔀 Chuyển bài chéo (12s): ヒグチアイ')).toBe('Chuyển bài chéo (12s): ヒグチアイ');
    expect(formatCleanNotificationText('🌟 Fresh Mode')).toBe('Fresh Mode');
    expect(formatCleanNotificationText('▶ Đang phát album: Mix')).toBe('Đang phát album: Mix');
    expect(formatCleanNotificationText('⚠️ Trình duyệt tạm dừng')).toBe('Trình duyệt tạm dừng');
    expect(formatCleanNotificationText('✅ Đã lưu album!')).toBe('Đã lưu album!');
    expect(formatCleanNotificationText('12 bài hát đã lưu')).toBe('12 bài hát đã lưu');

    expect(appSource).not.toContain('🔀');
    expect(appSource).not.toContain('<CheckCircle2');
    expect(communityViewSource).not.toContain('text-amber-400 flex-shrink-0');
  });

  it('renders AudioVisualizer and EqualizerModal canvases at HiDPI devicePixelRatio resolution', () => {
    expect(audioVisualizerSource).toContain('devicePixelRatio');
    expect(audioVisualizerSource).toContain('setTransform(dpr');
    expect(audioVisualizerSource).toContain('Math.max(2, Math.min(');
    expect(audioVisualizerSource).toContain('spytify_visualizer_style');
    expect(audioVisualizerSource).toContain("VISUALIZER_STYLES: readonly VisualizerStyle[] = ['bars', 'ribbon', 'dots']");
    expect(equalizerModalSource).toContain('devicePixelRatio');
    expect(equalizerModalSource).toContain('setTransform(dpr');
  });

  it('uses dedicated high-contrast Light Mode search surfaces and crisp placeholder contrast', () => {
    expect(customTitleBarSource).toContain('bg-[#fbfaf7]');
    expect(customTitleBarSource).toContain('border-[#bdb6a8]');
    expect(indexCss).toContain('color: #626a78 !important;');
    expect(indexCss).toContain('.light-mode .spytify-search-input');
  });

  it('prevents .bg-black/* white-text overlay rules from leaking into .fixed.inset-0 Light Mode modals', () => {
    expect(indexCss).toContain('.light-mode .bg-black\\/80:not(.fixed.inset-0) .text-white');
    expect(indexCss).not.toContain('.light-mode .bg-black\\/80 .text-white');
    expect(indexCss).toContain('input.bg-\\[\\#09090c\\]');
    expect(authModalSource).toContain('themeMode={themeMode}');
    expect(appSource).toMatch(/<AuthModal[\s\S]*themeMode=\{themeMode\}/);
  });

  it('supports Email + OTP registration without requiring Google while enforcing valid Email verification', () => {
    expect(authModalSource).toContain("activeTab === 'register'");
    expect(authModalSource).toContain('handleSendRegisterOtp');
    expect(authModalSource).toContain('handleConfirmRegisterOtp');
    expect(authModalSource).toContain('verifyEmailOtpToken');
    expect(authModalSource).toContain("'auth_register'");
    expect(authModalSource).toContain('PASSWORD_RESET_OTP_ACTIVE_KEY');
  });

  it('splits account setup and registration into info step + scroll-to-bottom Terms & Policy step', () => {
    expect(authModalSource).toContain('setupStep');
    expect(authModalSource).toContain('hasScrolledSetupPolicyToEnd');
    expect(authModalSource).toContain('isScrolledToBottom');
    expect(authModalSource).toContain('handleAdvanceSetupToPolicy');
    expect(authModalSource).toContain('handleAdvanceRegisterToPolicy');
    expect(authModalSource).not.toContain('bg-[#0b0b0e]');
  });

  it('removes stored-password reveal UI from ProfileView Security settings and AuthModal recovery hints', () => {
    expect(profileViewSource).not.toContain('showCurrentPasswordPlain');
    expect(profileViewSource).not.toContain('recoverablePassword');
    expect(profileViewSource).not.toContain("'Xem mật khẩu'");
    expect(profileViewSource).not.toContain("'Show Password'");
    expect(authModalSource).not.toContain('<strong>xem mật khẩu</strong>');
    expect(authModalSource).not.toContain('để xem / đổi mật khẩu');
  });

  it('preserves Obsidian #09090b appearance on Dark Stealth theme card when Light Mode is active', () => {
    expect(profileViewSource).toMatch(
      /data-keep-dark="true"[\s\S]*?bg-\[#09090b\][\s\S]*?profile\.darkStealth/
    );
  });

  it('uses compact Welcome to Spytify header and removes verbose SQLite technical copy from AuthModal', () => {
    expect(authModalSource).toContain("'Welcome to Spytify'");
    expect(authModalSource).not.toContain("'Spytify Account'");
    expect(authModalSource).not.toContain("t('sqliteStatus')");
    expect(authModalSource).not.toContain("t('sqliteFooter')");
  });

  it('enlarges AlbumsView grid covers and preserves obsidian 3-layer tilted vinyl hover in Light Mode', () => {
    expect(albumsViewSource).toContain('xl:grid-cols-4 2xl:grid-cols-5');
    expect(albumsViewSource).toContain('group-hover:rotate-[4.5deg]');
    expect(albumsViewSource).toContain('group-hover:-translate-y-[36%]');
    expect(albumsViewSource).toContain('<div data-keep-dark="true" className="relative aspect-square w-full shrink-0 mb-4">');
  });

  it('includes a 3:1 Profile Banner card with cropper wired to handleUpdateBanner in ProfileView and App', () => {
    expect(profileViewSource).toContain('aspect-[3/1]');
    expect(profileViewSource).toContain("'Đổi ảnh bìa (3:1)'");
    expect(profileViewSource).toContain('kind="banner"');
    expect(profileViewSource).toContain('group-hover/banner:opacity-100');
    expect(profileViewSource).toContain('showEditMediaModal');
    expect(profileViewSource).toContain('showAvatarDeleteChoices');
    expect(profileViewSource).toContain("'Avatar chữ mặc định'");
    expect(profileViewSource).toContain("'Dùng ảnh Google'");
    expect(appSource).toContain('onUpdateBanner={handleUpdateBanner}');
  });

  it('places Account Management (Pause & Delete Account) inside Account Status section in ProfileView', () => {
    const statusIdx = profileViewSource.indexOf('sectionRefs.current.account_status');
    const mgmtIdx = profileViewSource.indexOf('Account Management: Pause & Delete Account');
    const playbackIdx = profileViewSource.indexOf('SECTION 4: PLAYBACK');
    expect(statusIdx).toBeGreaterThan(-1);
    expect(mgmtIdx).toBeGreaterThan(statusIdx);
    expect(playbackIdx).toBeGreaterThan(mgmtIdx);
  });

  it('provides a Clear Cache button with confirmation pop-up modal wired to clearAppCache in ProfileView', () => {
    expect(profileViewSource).toContain('showClearCacheModal');
    expect(profileViewSource).toContain("'Dọn cache'");
    expect(profileViewSource).toContain('clearAppCache');
  });

  it('places Profile & Appearance with unified 3:1 Banner and redesigned Avatar card at the top of Settings', () => {
    expect(profileViewSource).toContain("useState<SettingsSectionKey>('profile_appearance')");
    const appearanceIdx = profileViewSource.indexOf('sectionRefs.current.profile_appearance');
    const bannerIdx = profileViewSource.indexOf('renderProfileBannerCard(true)', appearanceIdx);
    const accountIdx = profileViewSource.indexOf('sectionRefs.current.account');
    expect(appearanceIdx).toBeGreaterThan(-1);
    expect(bannerIdx).toBeGreaterThan(appearanceIdx);
    expect(accountIdx).toBeGreaterThan(bannerIdx);
  });

  it('provides a toggle switch in ProfileView and startup check gate in App for startup update notifications', () => {
    expect(profileViewSource).toContain('Thông báo cập nhật mỗi khi khởi động ứng dụng');
    expect(profileViewSource).toContain('isStartupUpdateNotifyEnabled');
    expect(profileViewSource).toContain('setStartupUpdateNotifyEnabled');
    expect(appSource).toContain('isStartupUpdateNotifyEnabled()');
  });

  it('styles Light Mode Play/Pause button as a raised white porcelain button after dark CTA inversion rules', () => {
    const darkCtaIdx = indexCss.indexOf('.light-mode button.bg-white.text-black:where(');
    const playBtnIdx = indexCss.indexOf('.light-mode button.spytify-play-btn.bg-white.text-black');
    expect(darkCtaIdx).toBeGreaterThan(-1);
    expect(playBtnIdx).toBeGreaterThan(darkCtaIdx);
    expect(playerBarSource).toContain('spytify-play-btn');
  });

  it('syncs CommunityView Jump to Present button and unread bar colors with active theme accent', () => {
    expect(communityViewSource).not.toMatch(/bg-indigo-500[\s\S]{0,120}community\.jumpToPresent/);
    expect(communityViewSource).not.toMatch(/bg-indigo-500[\s\S]{0,420}community\.markAsRead/);
    expect(communityViewSource).toMatch(/getReadableAccentColor\(accentColor, themeMode\)[\s\S]{0,400}community\.jumpToPresent/);
  });

  it('defaults themeMode and seasonalTheme to Christmas Dark Mode in App.tsx, index.html, and ProfileView', () => {
    expect(appSource).toContain("saved === 'dark' || saved === 'light' ? saved : 'dark'");
    expect(appSource).toContain("savedSeasonal === 'none' || savedSeasonal === 'christmas' ? savedSeasonal : 'christmas'");
    expect(appSource).toContain('spytify_xmas_default_v133');
    expect(appSource).toContain('spytify_theme_user_chosen_v133');
    expect(indexHtml).toContain('<meta name="theme-color" content="#06110d" />');
    expect(indexHtml).toContain('<script src="./theme-init.js"></script>');
    expect(themeInitJs).toContain("var mode = saved === 'dark' || saved === 'light' ? saved : 'dark'");
    expect(themeInitJs).toContain('spytify_xmas_default_v133');
    const christmasIdx = profileViewSource.indexOf('onSelectChristmasTheme?.()');
    const darkStealthIdx = profileViewSource.indexOf('profile.darkStealth');
    expect(christmasIdx).toBeGreaterThan(-1);
    expect(darkStealthIdx).toBeGreaterThan(christmasIdx);
  });

  it('uses getSpyAvatars(themeMode) in ProfileView and auto-adapts preset avatars in App', () => {
    expect(profileViewSource).toContain('getSpyAvatars(themeMode)');
    expect(profileViewSource).toContain('resolveThemedPresetAvatar');
    expect(appSource).toContain('resolveThemedPresetAvatar(rawAvatar, themeMode)');
  });

  it('prevents Vietnamese descender clipping on hero artist heading and removes narrow max-w cap on hero topTrackTitle', () => {
    expect(homeTrendingViewSource).toContain('leading-[1.24] pt-0.5 pb-1.5 -mb-1 drop-shadow-xl truncate');
    expect(homeTrendingViewSource).not.toContain('max-w-[120px] sm:max-w-xs');
    expect(homeTrendingViewSource).toContain('sm:flex-1 min-w-0 truncate leading-normal py-0.5');
  });

  it('renders a framed Light/Dark capsule background around the AudioVisualizer waveform canvas', () => {
    expect(audioVisualizerSource).toContain('bg-[#e9e5dc] border-[#cdc7ba]');
    expect(audioVisualizerSource).toContain('bg-[#14141e] border-white/[0.12]');
  });

  it('keeps CommunityView Jump to Present bar compact and single-line without 50% width wrap', () => {
    expect(communityViewSource).toContain('pointer-events-none absolute inset-x-2 bottom-2.5 z-30 flex justify-center');
    expect(communityViewSource).toContain('shrink-0 whitespace-nowrap rounded-full px-2 py-1 text-[10px] font-bold leading-none');
  });

  it('allows server managers to edit channel name and topic in CommunityView and prevents stray 0 auto-delete text', () => {
    expect(communityViewSource).toContain('handleOpenEditChannelModal');
    expect(communityViewSource).toContain('handleSaveChannelMetaEdit');
    expect(communityViewSource).toContain('editingChannelMeta && (');
    expect(communityViewSource).toContain('(selectedServer.auto_delete_hours ?? 0) > 0 && !isVoice');
  });

  it('avoids excess bottom scroll void padding across list and settings views', () => {
    expect(trackTableSource).not.toContain('pb-28 sm:pb-32');
    expect(homeTrendingViewSource).not.toContain('flex-1 w-full pb-16');
    expect(albumsViewSource).not.toContain('flex-1 w-full pb-16');
    expect(searchViewSource).not.toContain('flex-1 w-full pb-16');
    expect(aiMixViewSource).not.toContain('flex-1 w-full pb-16');
    expect(profileViewSource).not.toContain('space-y-10 pb-28');
    expect(profileViewSource).not.toContain('space-y-4 pb-28');
  });

  it('supports warm ivory Light Mode in KaraokeModal wired from App themeMode', () => {
    expect(karaokeModalSource).not.toContain('data-keep-dark="true"');
    expect(karaokeModalSource).toContain("bg-[#ece9e2] text-[#1f242d]");
    expect(karaokeModalSource).toContain('getReadableAccentColor');
    expect(appSource).toMatch(/<KaraokeModal[\s\S]{0,1500}themeMode=\{themeMode\}/);
  });

  it('uses compact Friends and Following rows with icon action buttons in CommunityView', () => {
    expect(communityViewSource).toContain('flex items-center gap-2.5 min-w-0 flex-1');
    expect(communityViewSource).toContain('w-7 h-7 rounded-md flex items-center justify-center');
    expect(communityViewSource).toContain('lg:w-56 xl:w-64 2xl:w-72');
  });

  it('supports Christmas theme (Silent Night & Winter Frost) with snowfall overlay and pre-paint bootstrap', () => {
    expect(indexCss).toContain('html.christmas-theme.light-mode');
    expect(indexCss).toContain('--light-bg-canvas: #edf2f8;');
    expect(indexCss).toContain('html.christmas-theme:not(.light-mode)');
    expect(indexCss).toContain('#06110d');
    expect(themeInitJs).toContain("spytify_seasonal_theme");
    expect(profileViewSource).toContain("'Giáng sinh'");
    expect(profileViewSource).toContain("'Đêm Noel (Tối)'");
    expect(profileViewSource).toContain("'Tuyết Trắng (Sáng)'");
    expect(appSource).toMatch(/<ChristmasOverlay\s+themeMode=\{themeMode\}\s+showSnow=\{christmasSnowEnabled\}\s+snowMeltEnabled=\{christmasSnowMeltEnabled\}\s*\/>/);
    expect(appSource).toContain('seasonalTheme={seasonalTheme}');
    expect(christmasOverlaySource).toContain('prefers-reduced-motion: reduce');
    expect(christmasOverlaySource).toContain('app-minimized');
    expect(indexCss).toContain('html.christmas-theme:not(.light-mode) [data-tour="spyjam-rail"]');
    expect(indexCss).toContain('html.christmas-theme:not(.light-mode) [data-tour="spyjam-channels"]');
    expect(indexCss).toContain('html.christmas-theme:not(.light-mode) .spyjam-font');
    expect(indexCss).toContain('html.christmas-theme:not(.light-mode) .bg-zinc-950');
    expect(indexCss).toContain('html.christmas-theme:not(.light-mode) [class*=" bg-[#1"]');
    expect(appSource).toContain('spytify_christmas_snow_melt');
    expect(profileViewSource).toContain('onToggleChristmasSnowMelt');
    expect(profileViewSource).toContain("'Tan tuyết: Bật'");
  });

  it('localizes Spy Jam DM and Friends strings across all 5 languages via pickLang', () => {
    expect(communityViewSource).toContain("vi: '← Bạn bè'");
    expect(communityViewSource).toContain("en: '← Friends'");
    expect(communityViewSource).toContain("ja: '← フレンド'");
    expect(communityViewSource).toContain("zh: '← 好友'");
    expect(communityViewSource).toContain("ko: '← 친구'");
    expect(communityViewSource).toContain('Start a conversation with ${activeDmFriend.display_name}');
    expect(communityViewSource).toContain("Say hello or share the song you're listening to with @${activeDmFriend.username}.");
    expect(communityViewSource).toContain("vi: 'Lời mời kết bạn'");
  });

  it('resolves pickLang across all 5 languages and leaves no vi-only ternaries in ProfileView or ImageCropModal', () => {
    const sample = {
      vi: 'Tải ảnh lên',
      en: 'Upload',
      ja: 'アップロード',
      zh: '上传',
      ko: '업로드',
    };
    expect(pickLang('vi', sample)).toBe('Tải ảnh lên');
    expect(pickLang('en-US', sample)).toBe('Upload');
    expect(pickLang('ja', sample)).toBe('アップロード');
    expect(pickLang('zh-CN', sample)).toBe('上传');
    expect(pickLang('ko', sample)).toBe('업로드');
    expect(profileViewSource).not.toMatch(/language\s*[!=]==\s*'vi'/);
    expect(imageCropModalSource).not.toMatch(/language\s*[!=]==\s*'vi'|\bisVi\b/);
  });

  it('replaces DM Share2 and Flame toolbar buttons with Paperclip file attachment support', () => {
    expect(communityViewSource).not.toContain('<Flame ');
    expect(communityViewSource).not.toContain('setDmAttachTrack');
    expect(communityViewSource).toContain('dmFileInputRef');
    expect(communityViewSource).toContain('handleSelectDmFile');
    expect(communityViewSource).toContain('handleDownloadDmFile');
    expect(communityViewSource).toContain("uploadChatFile('dm_private', currentDmRoomId, pendingDmFile)");
  });

  it('stops click propagation on Member actions toggle and puts bot actions inside the 3-dots menu', () => {
    expect(communityViewSource).toContain('const canActOnMember =');
    expect(communityViewSource).toContain('setOpenMemberActionsMenuId(prev => (prev === mem.id ? null : mem.id));');
    expect(communityViewSource).toMatch(/onClick=\{\(e\) => \{\s*e\.stopPropagation\(\);\s*setOpenMemberActionsMenuId\(prev => \(prev === mem\.id \? null : mem\.id\)\);\s*\}\}/);
    expect(communityViewSource).not.toContain("? 'Hệ thống'");
    expect(communityViewSource).toContain("vi: 'Xóa bot'");
    expect(communityViewSource).toContain('setIsBotModalOpen(true);');
    expect(communityViewSource).toContain('handleDeleteBot(mem.id, mem.name);');
  });

  it('uses non-sticky column header and clean localized sort pill in TrackTable', () => {
    expect(trackTableSource).not.toContain('Rust: {sortBy}');
    expect(trackTableSource).not.toContain('bg-black/90');
    expect(trackTableSource).not.toContain('sticky top-0');
    expect(trackTableSource).toContain("vi: 'Sắp xếp'");
    expect(trackTableSource).toContain('getSortFieldLabel(sortBy)');
  });

  it('harmonizes AlbumsView across Light Mode, Christmas Light, and Christmas Dark without hardcoded white track titles', () => {
    expect(albumsViewSource).toContain("themeMode?: 'dark' | 'light'");
    expect(albumsViewSource).toContain("seasonalTheme?: 'none' | 'christmas'");
    expect(albumsViewSource).toContain('bg-[#f6f4ef]');
    expect(albumsViewSource).toContain('bg-[#f7fafd]');
    expect(albumsViewSource).toContain('bg-[#091712]');
    expect(albumsViewSource).not.toContain("style={{ color: isCurrent ? accentColor : '#ffffff' }}");
    expect(appSource).toContain('themeMode={themeMode}');
    expect(appSource).toContain('seasonalTheme={seasonalTheme}');
  });

  it('wires Repair & Reinstall beside Check for updates in ProfileView and supports isRepair in UpdateModal without dismissing future updates', () => {
    expect(profileViewSource).toContain('fetchLatestReleaseForRepair');
    expect(profileViewSource).toContain("getTranslation(language, 'settings.repairApp')");
    expect(profileViewSource).toContain("getTranslation(language, 'settings.checkUpdate')");
    expect(updateModalSource).toContain('const isRepair = Boolean(updateInfo.isRepair);');
    expect(updateModalSource).toContain('if (updateInfo && !isRepair)');
    expect(updateModalSource).toContain("'Tải lại & Cài đè ngay'");
    expect(updateModalSource).not.toContain('#e4e4e7');
  });

  it('includes Support & Contact settings section routed strictly through email spytifycorp@gmail.com with Google email sync and no phone/Zalo links', () => {
    expect(profileViewSource).toContain("'about_contact'");
    expect(profileViewSource).toContain("getTranslation(language, 'settings.navAboutContact')");
    expect(profileViewSource).toContain('spytifycorp@gmail.com');
    expect(profileViewSource).toContain('SPYTIFY SUPPORT DESK');
    expect(profileViewSource).toContain('ticketGoogleEmail');
    expect(profileViewSource).toContain('auth.getSession');
    expect(profileViewSource).toContain('SpytifyBrandLogo');
    expect(profileViewSource).not.toContain('0817238929');
    expect(profileViewSource).not.toContain('0817 238 929');
    expect(profileViewSource).not.toContain('zalo.me');
    expect(profileViewSource).not.toMatch(/language\s*[!=]==\s*'vi'/);
  });

  it('keeps dark-overlay Sửa Hồ Sơ and close banner buttons bright white in Light Mode via data-keep-dark', () => {
    const editBtnIdx = communityViewSource.lastIndexOf("<span>{language === 'vi' ? 'Sửa Hồ Sơ' : 'Edit Profile'}</span>");
    expect(editBtnIdx).toBeGreaterThan(-1);
    const editBtnSnippet = communityViewSource.slice(Math.max(0, editBtnIdx - 700), editBtnIdx + 120);
    expect(editBtnSnippet).toContain('data-keep-dark="true"');
    expect(editBtnSnippet).toContain('text-white');
    expect(profileViewSource).toContain('<div data-keep-dark="true" className="absolute inset-0 bg-black/45');
  });

  it('keeps YouTube/SoundCloud/Audius library tabs strictly populated by actually played tracks in App', () => {
    expect(appSource).toContain("return filterPlayedTracksByOnlineSource(playedOnlineTracks, 'youtube');");
    expect(appSource).toContain("return filterPlayedTracksByOnlineSource(playedOnlineTracks, 'soundcloud');");
    expect(appSource).toContain("return filterPlayedTracksByOnlineSource(playedOnlineTracks, 'audius');");
    expect(appSource).toContain('recordPlayedOnlineTrack(prev, track)');
    expect(appSource).not.toContain('setTracks(prev => deduplicateTracks([...customQueue, ...prev]));');
    expect(appSource).not.toContain('setTracks(prev => deduplicateTracks([...albumTracks, ...prev]));');
  });

  it('re-attaches TrackTable virtual scroll when tracks load from empty and auto-rescans local folders in App', () => {
    expect(trackTableSource).toContain('const hasTracks = tracks.length > 0;');
    expect(trackTableSource).toContain('}, [hasTracks]);');
    expect(trackTableSource).toContain('ResizeObserver');
    expect(appSource).toContain('const scanSavedLocalFolders = async () =>');
    expect(appSource).toContain("if (currentView !== 'local') return;");
  });

  it('prevents DM screen share stage overlap and fixes LiveKit/P2P voice call audio synchronization', () => {
    expect(communityViewSource).toContain('className="flex-1 flex flex-col h-full min-h-0 overflow-hidden"');
    expect(communityViewSource).toContain("hasDmCompactStage ? 'px-3 py-2.5 gap-2 max-h-[78%] overflow-y-auto' : 'p-4 gap-4'");
    expect(communityViewSource).toContain('className="flex-1 min-h-0 overflow-y-auto px-4 sm:px-5 py-3 pb-4 space-y-2.5 custom-scrollbar relative z-10"');
    expect(communityViewSource).toMatch(/data-screen-share-fullscreen\s+data-keep-dark="true"/);
    expect(communityViewSource).toContain("max-h-[32vh] sm:max-h-[36vh]");

    expect(communityViewSource).toContain("'dm_escalate_livekit'");
    expect(communityViewSource).toContain('!hasConnectedP2PPeer()');
    expect(communityViewSource).toContain('Saved audio input device unavailable, falling back to default mic');
    expect(communityViewSource).toContain('livekitVoice.setAudioOutputDevice(selectedAudioOutputId)');

    expect(livekitSource).toContain('room.startAudio()');
    expect(livekitSource).toContain('audioElement.play()');
    expect(livekitSource).toContain('setAudioOutputDevice(deviceId: string)');
    expect(livekitSource).toContain('Track.Source.ScreenShareAudio');
  });

  it('prevents double-sending pasted or uploaded images in server chat and DM chat via synchronous ref locks', () => {
    expect(communityViewSource).toContain('const isSendingChatMessageRef = useRef(false);');
    expect(communityViewSource).toContain('const isSendingDmMessageRef = useRef(false);');
    expect(communityViewSource).toContain('if (isSendingChatMessageRef.current || isUploadingChatFile) return;');
    expect(communityViewSource).toContain('if (isSendingDmMessageRef.current || isUploadingDmFile) return;');
    expect(communityViewSource).toContain("pendingChatImage && pendingChatImage.startsWith('data:image/')");
    expect(communityViewSource).toContain("pendingDmImage && pendingDmImage.startsWith('data:image/')");
  });

  it('portals screen share fullscreen above ancestors and delivers remote video reliably via LiveKit without adaptiveStream pause', () => {
    expect(livekitSource).toContain('adaptiveStream: false');
    expect(livekitSource).toContain('dynacast: false');
    expect(livekitSource).toContain('remoteParticipant.videoTrackPublications.forEach');
    expect(livekitSource).toContain('RoomEvent.TrackPublished');
    expect(livekitSource).toContain('simulcast: source !== Track.Source.ScreenShare');
    expect(livekitSource).toContain('unpublishTrack(pub.track, false)');

    expect(communityViewSource).toContain('createPortal(stageNode, document.body)');
    expect(communityViewSource).toContain('document.documentElement?.requestFullscreen');
    expect(communityViewSource).not.toMatch(/videoTrack\.onended\s*=\s*\(\)\s*=>\s*\{\s*clearDmP2pFallbackTimer\(\);/);
  });

  it('synchronizes Christmas Dark (#06110d) and Light (#edf2f8) theme palette in SplashScreen and SpyJamLoadingScreen', () => {
    expect(splashScreenSource).toContain("spytify_seasonal_theme");
    expect(splashScreenSource).toContain("'#06110d'");
    expect(splashScreenSource).toContain("'#edf2f8'");
    expect(splashScreenSource).toContain('ChristmasAmbientParticles');
    expect(appSource).toMatch(/<SpyJamLoadingScreen[\s\S]{0,160}seasonalTheme=\{seasonalTheme\}/);
    expect(splashScreenSource).not.toMatch(/if\s*\(variant\s*===\s*'spyjam'\)\s*\{/);
    expect(splashScreenSource).toContain("bgColor: isLight ? '#ece9e2' : '#09090d'");
    expect(splashScreenSource).toContain('seasonalTheme={effectiveSeasonal}');
    expect(iconsSource).toContain("'#0d2219'");
    expect(musicCatalogViewSource).toMatch(/<SpyJamLoadingScreen[\s\S]{0,160}seasonalTheme=\{seasonalTheme\}[\s\S]{0,160}liquidGlass=\{liquidGlass\}/);
    expect(indexHtml).toContain('html.liquid-glass.light-mode');
  });

  it('keeps Spy Jam hover popovers opaque in Liquid Glass mode and synchronizes Spytify Artist album detail layout with AlbumsView', () => {
    expect(indexCss).toContain('html.liquid-glass [data-tour="spyjam-root"].spyjam-font');
    expect(indexCss).not.toMatch(/html\.liquid-glass \.spyjam-font:where/);
    expect(indexCss).toContain('html.liquid-glass:not(.light-mode) [data-glass-popover="true"]');
    expect(indexCss).toContain('html.liquid-glass.light-mode [data-glass-popover="true"]');
    expect(indexCss).toContain('--lg-popover-solid-bg');
    expect(communityViewSource).toContain("hoveredServerTooltip && typeof document !== 'undefined' && createPortal(");
    expect(communityViewSource).toContain('data-glass-popover="true"');
    expect(communityViewSource).toContain('w-14 ml-2 mr-2 mb-[68px] rounded-2xl border');
    expect(communityViewSource).toContain('-left-[64px]');
    expect(musicCatalogViewSource).toContain('flex-1 w-full pb-0 select-none');
    expect(musicCatalogViewSource).not.toContain('h-full overflow-y-auto no-scrollbar rounded-2xl');
    expect(musicCatalogViewSource).toContain('relative w-full rounded-2xl overflow-visible border');
    expect(musicCatalogViewSource).toContain('<Clock3 className="w-3.5 h-3.5" />');
    expect(musicCatalogViewSource).toContain('LOSSLESS');
    expect(appSource).toMatch(/<MusicCatalogView[\s\S]{0,360}seasonalTheme=\{seasonalTheme\}[\s\S]{0,160}onTogglePlay=\{handleTogglePlay\}/);
  });

  it('supports Liquid Glass mode (Obsidian Glass & Crystal Frost) with pre-paint hydration, reduced-transparency fallback, and 5-language picker', () => {
    expect(themeInitJs).toContain('spytify_liquid_glass');
    expect(themeInitJs).toContain("classList.add('liquid-glass')");
    expect(indexCss).toContain('html.liquid-glass:not(.light-mode)');
    expect(indexCss).toContain('html.liquid-glass.light-mode');
    expect(indexCss).toContain('.spytify-liquid-backdrop');
    expect(indexCss).toMatch(/\.spytify-liquid-backdrop\s*\{[\s\S]*?z-index:\s*-1;/);
    expect(indexCss).toMatch(/\.spytify-app-shell\s*\{[\s\S]*?isolation:\s*isolate;/);
    expect(indexCss).not.toContain('div:not(.fixed)');
    expect(indexCss).toContain('footer[data-tour="playerbar"]:where(:not([data-keep-dark="true"], [data-keep-dark="true"] *))::before');
    expect(indexCss).toContain('--lg-popover-bg');
    expect(indexCss).toContain('.bg-\\[\\#0c0c12\\]\\/95');
    expect(indexCss).toContain('prefers-reduced-transparency: reduce');
    expect(indexCss).toContain('html.low-power-mode.liquid-glass');
    expect(appSource).toContain('handleSelectLiquidGlassTheme');
    expect(appSource).toContain('className="spytify-liquid-backdrop"');
    expect(appSource).toContain('onSelectLiquidGlassTheme={handleSelectLiquidGlassTheme}');
    expect(appSource).toMatch(/data-keep-dark="true"[\s\S]{0,120}z-\[79\] bg-\[#050507\]/);
    expect(appSource).toMatch(/data-keep-dark="true"[^>]*z-\[85\]/);
    expect(appSource).toMatch(/<SpyJamLoadingScreen[\s\S]{0,200}liquidGlass=\{liquidGlass\}/);
    expect(splashScreenSource).toContain("variant === 'spyjam' && liquidGlass");
    expect(splashScreenSource).toContain('--lg-loading-bg');
    expect(splashScreenSource).toContain('liquidGlass={palette.isGlass}');
    expect(splashScreenSource).not.toContain('getGlassLogoTileStyle');
    expect(homeTrendingViewSource).toContain('spytify-hero-banner');
    expect(homeTrendingViewSource).toContain('spytify-hero-glass-sheen');
    expect(indexCss).toContain('html.liquid-glass:not(.light-mode) .spytify-hero-banner');
    expect(indexCss).toContain('html.liquid-glass.light-mode .spytify-hero-banner');
    expect(indexCss).toContain('html:not(.light-mode):not(.christmas-theme):not(.liquid-glass) .spytify-hero-banner');
    expect(indexCss).toContain('html.light-mode:not(.christmas-theme):not(.liquid-glass) .spytify-hero-banner');
    expect(indexCss).toContain('html.christmas-theme:not(.light-mode) .spytify-hero-banner');
    expect(indexCss).toContain('html.christmas-theme.light-mode .spytify-hero-banner');
    expect(indexCss).toContain('.spytify-settings-list > :not([hidden]) ~ :not([hidden])::before');
    expect(profileViewSource).toContain('onSelectLiquidGlassTheme');
    expect(profileViewSource).toContain("'Kính tối (Tối)'");
    expect(profileViewSource).toContain("'Kính băng (Sáng)'");
    expect(profileViewSource).toContain('select-none bg-transparent');
    expect(profileViewSource).toContain('hidden md:flex md:w-64 rounded-2xl border flex-col justify-between flex-shrink-0 overflow-hidden');
    expect(profileViewSource).toContain('${cardCls} spytify-settings-list');
    expect(profileViewSource).not.toContain('divide-y ${dividerCls}');
    expect(profileViewSource).not.toMatch(/language\s*[!=]==\s*'vi'/);
  });
});
