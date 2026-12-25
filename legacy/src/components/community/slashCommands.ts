export interface SlashCommandItem {
  id: string;
  name: string;
  syntax: string;
  alias?: string;
  description: string;
  category: 'Âm nhạc' | 'Điều khiển' | 'Thông tin';
  insertText: string;
}

export const BOT_SLASH_COMMANDS: SlashCommandItem[] = [
  {
    id: 'cmd_play',
    name: '/play',
    syntax: '/play [@id_bot] <tên bài hoặc link YouTube>',
    alias: '/p',
    description: 'Gọi bot yêu cầu đầu tiên (hoặc chỉ định @id_bot) vào phòng thoại phát nhạc',
    category: 'Âm nhạc',
    insertText: '/play ',
  },
  {
    id: 'cmd_p',
    name: '/p',
    syntax: '/p [@id_bot] <tên bài hoặc link YouTube>',
    alias: '/play',
    description: 'Lệnh tắt: Gọi bot đầu tiên hoặc /p @id_bot <tên bài / link> để phát nhạc',
    category: 'Âm nhạc',
    insertText: '/p ',
  },
  {
    id: 'cmd_pa',
    name: '/pa',
    syntax: '/pa [@id_bot] [tên album]',
    alias: '/playalbum',
    description: 'Hiển thị Album của bạn — chọn album để bot phát toàn bộ nhạc trong album',
    category: 'Âm nhạc',
    insertText: '/pa ',
  },
  {
    id: 'cmd_skip',
    name: '/skip',
    syntax: '/skip [@id_bot]',
    alias: '/sk',
    description: 'Bỏ qua bài hiện tại, phát bài tiếp theo trong hàng đợi',
    category: 'Điều khiển',
    insertText: '/skip',
  },
  {
    id: 'cmd_sk',
    name: '/sk',
    syntax: '/sk [@id_bot]',
    alias: '/skip',
    description: 'Lệnh tắt: Bỏ qua bài hát hiện tại',
    category: 'Điều khiển',
    insertText: '/sk',
  },
  {
    id: 'cmd_stop',
    name: '/stop',
    syntax: '/stop [@id_bot]',
    alias: '/st',
    description: 'Dừng phát nhạc, dọn sạch hàng đợi & bot rời phòng thoại',
    category: 'Điều khiển',
    insertText: '/stop',
  },
  {
    id: 'cmd_st',
    name: '/st',
    syntax: '/st [@id_bot]',
    alias: '/stop',
    description: 'Lệnh tắt: Dừng phát nhạc và bot rời phòng thoại',
    category: 'Điều khiển',
    insertText: '/st',
  },
  {
    id: 'cmd_queue',
    name: '/queue',
    syntax: '/queue [@id_bot]',
    alias: '/q',
    description: 'Xem danh sách bài hát đang chờ trong hàng đợi',
    category: 'Thông tin',
    insertText: '/queue',
  },
  {
    id: 'cmd_q',
    name: '/q',
    syntax: '/q [@id_bot]',
    alias: '/queue',
    description: 'Lệnh tắt: Xem danh sách hàng đợi',
    category: 'Thông tin',
    insertText: '/q',
  },
  {
    id: 'cmd_pause',
    name: '/pause',
    syntax: '/pause [@id_bot]',
    description: 'Tạm dừng phát nhạc trong phòng thoại',
    category: 'Điều khiển',
    insertText: '/pause',
  },
  {
    id: 'cmd_resume',
    name: '/resume',
    syntax: '/resume [@id_bot]',
    description: 'Tiếp tục phát nhạc đang tạm dừng',
    category: 'Điều khiển',
    insertText: '/resume',
  },
  {
    id: 'cmd_loop',
    name: '/loop',
    syntax: '/loop [@id_bot]',
    alias: '/l',
    description: 'Bật hoặc tắt chế độ phát lặp lại bài hát hiện tại (Single Track Loop)',
    category: 'Điều khiển',
    insertText: '/loop',
  },
  {
    id: 'cmd_l',
    name: '/l',
    syntax: '/l [@id_bot]',
    alias: '/loop',
    description: 'Lệnh tắt: Bật/tắt lặp lại bài hát hiện tại',
    category: 'Điều khiển',
    insertText: '/l',
  },
  {
    id: 'cmd_help',
    name: '/help',
    syntax: '/help',
    description: 'Xem hướng dẫn sử dụng bot và danh sách câu lệnh',
    category: 'Thông tin',
    insertText: '/help',
  },
];

/** Filter bot slash commands matching a leading `/` query. */
export function filterSlashCommands(inputText: string): SlashCommandItem[] {
  if (!inputText.startsWith('/') || inputText.includes(' ')) return [];
  const slashFilter = inputText.trim().toLowerCase();
  if (!slashFilter) return [];
  return BOT_SLASH_COMMANDS.filter(
    c =>
      c.name.toLowerCase().startsWith(slashFilter) ||
      Boolean(c.alias && c.alias.toLowerCase().startsWith(slashFilter))
  );
}

/** Match `/command @bot_query` when picking a target music bot. */
export function matchSlashBotMention(inputText: string): RegExpMatchArray | null {
  return inputText.match(
    /^(\/(?:pa|playalbum|p|play|sk|skip|st|stop|q|queue|pause|resume|l|loop)\s+)@([^\s]*)$/i
  );
}

/** Match `/pa [@bot] [album query]` when picking a user album to enqueue. */
export function matchPlayAlbumQuery(inputText: string): RegExpMatchArray | null {
  return inputText.match(/^(\/(?:pa|playalbum)\s+(?:@[^\s]+\s+)?)(.*)$/i);
}
