export const ACCOUNT_POLICY_VERSION = '2026-12-09';

export interface PolicySection {
  title: string;
  items: string[];
}

export interface PolicyCopy {
  title: string;
  updatedAt: string;
  intro: string;
  sections: PolicySection[];
}

export const ACCOUNT_POLICY_COPY: Record<'vi' | 'en', PolicyCopy> = {
  vi: {
    title: 'Điều khoản sử dụng & Chính sách tài khoản',
    updatedAt: 'Cập nhật: 09/12/2026',
    intro:
      'Khi tạo và sử dụng tài khoản Spytify (bao gồm ứng dụng Desktop và Spy Jam Web tại spytify.stream), bạn xác nhận đã đọc và đồng ý với các quy định dưới đây.',
    sections: [
      {
        title: '1. Tài khoản & Bảo mật',
        items: [
          'Bạn xác nhận đủ 13 tuổi trở lên (hoặc có sự đồng ý hợp pháp của phụ huynh/người giám hộ).',
          'Bạn tự chịu trách nhiệm bảo mật mật khẩu, tài khoản Google liên kết và mã xác thực 2 lớp (2FA); không chia sẻ, mua bán hoặc cho người khác dùng chung tài khoản.',
          'Tên người dùng (@username), tên hiển thị, ảnh đại diện và ảnh bìa không được mạo danh quản trị viên Spytify, mạo danh cá nhân khác hoặc chứa nội dung phản cảm, kích động thù hận hay lừa đảo.',
        ],
      },
      {
        title: '2. Quy tắc ứng xử trong Spy Jam (Chat, Thoại & Chia sẻ màn hình)',
        items: [
          'Nghiêm cấm quấy rối, đe dọa, xúc phạm người khác, spam tin nhắn/hình ảnh hoặc phá rối phòng thoại.',
          'Cấm tuyệt đối việc phát tán mã độc, liên kết lừa đảo (phishing), nội dung đồi trụy, bạo lực cực đoan, thông tin cá nhân người khác khi chưa được phép (doxxing) hoặc nội dung vi phạm pháp luật.',
          'Người chia sẻ màn hình hoặc mở YouTube Watch Party tự chịu trách nhiệm hoàn toàn về hình ảnh, âm thanh và nội dung mình phát trong phòng.',
          'Chủ máy chủ (Owner) và Quản trị viên (Mod) có quyền quản lý thành viên trong máy chủ riêng; quản trị Spytify có quyền tạm khóa, chấm dứt tài khoản hoặc gỡ bỏ nội dung vi phạm nghiêm trọng mà không cần báo trước.',
        ],
      },
      {
        title: '3. Nguồn phát nhạc & Bản quyền nội dung',
        items: [
          'Spytify là trình phát đa nguồn (tệp nội bộ, YouTube, SoundCloud, Audius) và không lưu trữ, phân phối hay sở hữu tệp âm thanh có bản quyền từ bên thứ ba.',
          'Bạn tự chịu trách nhiệm pháp lý đối với tệp nhạc trên thiết bị, hình ảnh tải lên khung chat và danh sách phát do bạn nhập hoặc chia sẻ.',
        ],
      },
      {
        title: '4. Quyền riêng tư & Dữ liệu cá nhân',
        items: [
          'Nguyên tắc Local-First: kho nhạc nội bộ, lịch sử cục bộ và tùy chỉnh giao diện được lưu trực tiếp trên thiết bị của bạn (SQLite).',
          'Khi đăng nhập, hệ thống chỉ lưu dữ liệu cần thiết để đồng bộ tài khoản (gồm @username, tên hiển thị, email liên kết, mã băm mật khẩu, ảnh đại diện/ảnh bìa, album đồng bộ, máy chủ và tin nhắn Spy Jam).',
          'Hạ tầng xác thực và truyền tải sử dụng Google OAuth 2.0, Supabase, gửi OTP email qua noreply@spytify.stream và thoại/màn hình thời gian thực qua LiveKit (không ghi âm hay lưu nội dung cuộc gọi).',
          'Spytify không bán dữ liệu cá nhân cho bên thứ ba và không chạy quảng cáo theo dõi hành vi.',
        ],
      },
      {
        title: '5. Giới hạn trách nhiệm & Quyền người dùng',
        items: [
          'Ứng dụng được cung cấp miễn phí theo hiện trạng (as-is); tính khả dụng của nguồn phát bên thứ ba (YouTube, SoundCloud, Audius) nằm ngoài phạm vi kiểm soát của Spytify.',
          'Bạn có quyền rời máy chủ cộng đồng mặc định bất kỳ lúc nào, tự chỉnh sửa hồ sơ hoặc gửi yêu cầu xóa tài khoản & dữ liệu đám mây qua github.com/anhdangtutien/Spytify.',
          'Chính sách có thể được cập nhật theo phiên bản mới; việc tiếp tục sử dụng tài khoản đồng nghĩa bạn đồng ý với bản cập nhật hiện hành.',
        ],
      },
    ],
  },
  en: {
    title: 'Terms of Use & Account Policy',
    updatedAt: 'Last updated: Dec 9, 2026',
    intro:
      'By creating or using a Spytify account (Desktop app and Spy Jam Web at spytify.stream), you confirm that you have read and agree to the following terms.',
    sections: [
      {
        title: '1. Accounts & Security',
        items: [
          'You confirm that you are at least 13 years old (or have legal consent from a parent/guardian).',
          'You are responsible for safeguarding your password, linked Google account, and 2FA codes; do not share, sell, or transfer your account.',
          'Usernames (@username), display names, avatars, and banners must not impersonate Spytify maintainers or other people, or contain abusive, hateful, or deceptive content.',
        ],
      },
      {
        title: '2. Spy Jam Conduct (Chat, Voice & Screen Share)',
        items: [
          'Harassment, threats, defamation, image/message spamming, and disrupting voice rooms are strictly prohibited.',
          'Distributing malware, phishing links, sexually explicit or extreme violent material, private personal information without consent (doxxing), or illegal content is strictly forbidden.',
          'Users who share their screen or host a YouTube Watch Party are solely responsible for the audio, video, and content they broadcast.',
          'Server Owners and Moderators manage members within their servers; Spytify administrators may suspend or terminate accounts and remove severely violating content without prior notice.',
        ],
      },
      {
        title: '3. Music Sources & Content Rights',
        items: [
          'Spytify is a multi-source player (local files, YouTube, SoundCloud, Audius) and does not host, distribute, or own copyrighted audio from third-party platforms.',
          'You remain legally responsible for your local audio files, uploaded chat images, and playlists you import or share.',
        ],
      },
      {
        title: '4. Privacy & Personal Data',
        items: [
          'Local-First design: your local music library, playback history, and preferences are stored directly on your device (SQLite).',
          'When signed in, only the data required to operate and sync your account is stored (@username, display name, email, salted/encrypted password hash, avatar/banner, synced albums, Spy Jam servers, and messages).',
          'Authentication and real-time transport rely on Google OAuth 2.0, Supabase, password-reset OTP email via noreply@spytify.stream, and LiveKit for voice/screen sharing (calls and streams are not recorded or stored).',
          'Spytify does not sell personal data to third parties and does not run behavioral ad tracking.',
        ],
      },
      {
        title: '5. Limitations & Your Rights',
        items: [
          'Spytify is provided free of charge "as-is"; availability of external media sources (YouTube, SoundCloud, Audius) is outside Spytify’s control.',
          'You may leave the default community server at any time, update your profile, or request account and cloud data deletion via github.com/anhdangtutien/Spytify.',
          'These terms may be updated as features evolve; continuing to use your account constitutes acceptance of the current version.',
        ],
      },
    ],
  },
};
