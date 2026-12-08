pub const APP_CSS: &str = r#"
:root {
  color-scheme: dark;
  --accent: #ff2a55;
  --accent-hover: #e61f47;
  --emerald: #34d399;
  --bg-black: #000000;
  --bg-main: #060608;
  --bg-player: #08080c;
  --bg-surface: #0b0b10;
  --bg-card: #0e0e14;
  --bg-hover: #161620;
  --bg-active: #14141a;
  --border: #141418;
  --border-subtle: rgba(255, 255, 255, 0.08);
  --text-primary: #f4f4f6;
  --text-secondary: #a1a1aa;
  --text-muted: #71717a;
}

* {
  box-sizing: border-box;
  margin: 0;
  padding: 0;
  user-select: none;
}

html, body, #main {
  width: 100%;
  height: 100%;
  background: var(--bg-main);
  color: var(--text-primary);
  font-family: 'Plus Jakarta Sans', 'Segoe UI', system-ui, -apple-system, sans-serif;
  font-size: 13px;
  overflow: hidden;
  -webkit-font-smoothing: antialiased;
}

::-webkit-scrollbar {
  width: 6px;
  height: 6px;
}
::-webkit-scrollbar-track {
  background: transparent;
}
::-webkit-scrollbar-thumb {
  background: rgba(255, 255, 255, 0.14);
  border-radius: 999px;
}
::-webkit-scrollbar-thumb:hover {
  background: rgba(255, 255, 255, 0.32);
}

button {
  background: none;
  border: none;
  color: inherit;
  font: inherit;
  cursor: pointer;
}

input {
  font: inherit;
  color: inherit;
  outline: none;
}

.app-shell {
  display: flex;
  flex-direction: column;
  width: 100vw;
  height: 100vh;
  background: var(--bg-main);
  border: 1px solid #181820;
}

/* ─── TitleBar ───────────────────────────────────────────────────── */
.titlebar {
  height: 48px;
  min-height: 48px;
  background: var(--bg-black);
  border-bottom: 1px solid var(--border);
  display: flex;
  align-items: center;
  justify-content: space-between;
  padding-left: 12px;
  gap: 8px;
}

.titlebar-left, .titlebar-right {
  display: flex;
  align-items: center;
  gap: 6px;
  flex-shrink: 0;
}

.titlebar-center {
  flex: 1;
  display: flex;
  align-items: center;
  gap: 8px;
  min-width: 0;
}

.titlebar-drag {
  flex: 1;
  height: 48px;
  min-width: 24px;
}

.nav-circle-btn {
  width: 28px;
  height: 28px;
  border-radius: 999px;
  display: inline-flex;
  align-items: center;
  justify-content: center;
  background: rgba(255, 255, 255, 0.05);
  color: #e4e4e7;
  transition: background 0.15s ease, color 0.15s ease;
}
.nav-circle-btn:hover:not(:disabled) {
  background: rgba(255, 255, 255, 0.14);
  color: #fff;
}
.nav-circle-btn:disabled {
  opacity: 0.35;
  cursor: not-allowed;
}

.home-pill-btn {
  width: 32px;
  height: 32px;
  border-radius: 999px;
  display: inline-flex;
  align-items: center;
  justify-content: center;
  background: #14141c;
  color: var(--text-secondary);
  border: 1px solid var(--border-subtle);
  transition: all 0.15s ease;
}
.home-pill-btn:hover, .home-pill-btn.active {
  background: #1d1d28;
  color: var(--accent);
  border-color: rgba(255, 42, 85, 0.35);
}

.search-box-wrap {
  position: relative;
  display: flex;
  align-items: center;
  width: 340px;
  max-width: 100%;
}
.search-box-wrap svg {
  position: absolute;
  left: 12px;
  color: var(--text-muted);
  pointer-events: none;
}
.search-pill-input {
  width: 100%;
  height: 32px;
  border-radius: 999px;
  background: #12121a;
  border: 1px solid var(--border-subtle);
  padding: 0 14px 0 34px;
  font-size: 12px;
  color: var(--text-primary);
  transition: border-color 0.15s ease, background 0.15s ease;
}
.search-pill-input:focus {
  border-color: var(--accent);
  background: #161622;
}
.search-pill-input::placeholder {
  color: var(--text-muted);
}

.user-pill {
  display: inline-flex;
  align-items: center;
  gap: 7px;
  padding: 4px 10px 4px 5px;
  border-radius: 999px;
  background: #12121a;
  border: 1px solid var(--border-subtle);
  font-size: 11px;
  font-weight: 600;
}
.user-avatar-img {
  width: 20px;
  height: 20px;
  border-radius: 999px;
  object-fit: cover;
}

.ghost-icon-btn {
  width: 30px;
  height: 30px;
  border-radius: 8px;
  display: inline-flex;
  align-items: center;
  justify-content: center;
  color: var(--text-secondary);
  transition: background 0.15s ease, color 0.15s ease;
}
.ghost-icon-btn:hover {
  background: rgba(255, 255, 255, 0.08);
  color: #fff;
}
.ghost-icon-btn.active {
  color: var(--accent);
  background: rgba(255, 42, 85, 0.14);
}

.win-btn {
  width: 44px;
  height: 48px;
  display: inline-flex;
  align-items: center;
  justify-content: center;
  color: var(--text-secondary);
  transition: background 0.12s ease, color 0.12s ease;
}
.win-btn:hover {
  background: rgba(255, 255, 255, 0.1);
  color: #fff;
}
.win-btn.close:hover {
  background: #dc2626;
  color: #fff;
}

/* ─── Workspace Body ─────────────────────────────────────────────── */
.workspace-body {
  flex: 1;
  min-height: 0;
  display: flex;
}

/* ─── Sidebar ────────────────────────────────────────────────────── */
.sidebar {
  width: 224px;
  min-width: 224px;
  height: 100%;
  background: var(--bg-black);
  border-right: 1px solid var(--border);
  display: flex;
  flex-direction: column;
  transition: width 0.18s ease, min-width 0.18s ease;
}
.sidebar.collapsed {
  width: 64px;
  min-width: 64px;
}

.brand-header {
  padding: 14px;
  border-bottom: 1px solid var(--border);
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 8px;
}
.sidebar.collapsed .brand-header {
  flex-direction: column;
  padding: 12px 8px;
}

.brand-left {
  display: flex;
  align-items: center;
  gap: 10px;
  cursor: pointer;
}
.brand-logo {
  width: 34px;
  height: 34px;
  border-radius: 10px;
  object-fit: cover;
}
.brand-title {
  font-size: 14px;
  font-weight: 700;
  color: #fff;
  display: flex;
  align-items: center;
  gap: 6px;
}
.pulse-dot {
  width: 6px;
  height: 6px;
  border-radius: 999px;
  background: var(--accent);
}
.emerald-dot {
  width: 6px;
  height: 6px;
  border-radius: 999px;
  background: var(--emerald);
}
.brand-sub {
  font-size: 9px;
  font-family: ui-monospace, Consolas, monospace;
  font-weight: 700;
  letter-spacing: 0.08em;
  color: var(--accent);
}

.nav-section {
  padding: 10px;
  display: flex;
  flex-direction: column;
  gap: 3px;
}
.sidebar-scroll {
  flex: 1;
  overflow-y: auto;
  padding: 4px 10px 10px;
  display: flex;
  flex-direction: column;
  gap: 3px;
}
.nav-group-label {
  padding: 10px 14px 4px;
  font-size: 10px;
  font-weight: 700;
  letter-spacing: 0.08em;
  color: #666677;
  font-family: ui-monospace, Consolas, monospace;
}

.nav-item {
  width: 100%;
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 8px;
  padding: 9px 11px;
  border-radius: 8px;
  border-left: 2px solid transparent;
  color: #888899;
  font-size: 12px;
  font-weight: 500;
  transition: all 0.14s ease;
}
.sidebar.collapsed .nav-item {
  justify-content: center;
  padding: 10px 6px;
}
.nav-item:hover {
  background: #0e0e12;
  color: #fff;
}
.nav-item.active {
  background: var(--bg-active);
  border-left-color: var(--accent);
  color: #fff;
  font-weight: 600;
}
.nav-item-left {
  display: flex;
  align-items: center;
  gap: 10px;
  min-width: 0;
}
.nav-item-label {
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
}

.badge-pill {
  font-size: 9px;
  font-family: ui-monospace, Consolas, monospace;
  font-weight: 700;
  padding: 2px 6px;
  border-radius: 5px;
  border: 1px solid rgba(255, 255, 255, 0.1);
  background: rgba(255, 255, 255, 0.06);
  color: var(--text-secondary);
}
.badge-yt {
  background: rgba(239, 68, 68, 0.16);
  border-color: rgba(239, 68, 68, 0.32);
  color: #ef4444;
}
.badge-sc {
  background: rgba(251, 146, 60, 0.16);
  border-color: rgba(251, 146, 60, 0.32);
  color: #fb923c;
}
.badge-aud {
  background: rgba(255, 255, 255, 0.08);
  border-color: rgba(255, 255, 255, 0.15);
  color: #e4e4e7;
}
.badge-emerald {
  background: rgba(52, 211, 153, 0.16);
  border-color: rgba(52, 211, 153, 0.35);
  color: var(--emerald);
}
.badge-crimson {
  background: rgba(255, 42, 85, 0.16);
  border-color: rgba(255, 42, 85, 0.35);
  color: var(--accent);
}

.sidebar-footer {
  padding: 10px 14px;
  border-top: 1px solid var(--border);
  display: flex;
  align-items: center;
  justify-content: space-between;
  font-size: 10px;
  font-family: ui-monospace, Consolas, monospace;
  color: #666;
}

/* ─── Main Content ───────────────────────────────────────────────── */
.main-content {
  flex: 1;
  min-width: 0;
  height: 100%;
  background: var(--bg-main);
  overflow-y: auto;
  padding: 22px 26px;
}

.main-content.spyjam-shell {
  padding: 0;
  overflow: hidden;
  display: flex;
}

/* ─── Hero Artist Showcase Banner (HomeTrendingView style) ───────── */
.hero-showcase {
  position: relative;
  border-radius: 18px;
  border: 1px solid rgba(255, 255, 255, 0.1);
  background: radial-gradient(circle at 82% 35%, rgba(255, 42, 85, 0.24), transparent 55%),
              linear-gradient(125deg, #0d0d14 0%, #09090d 60%, #14080e 100%);
  padding: 24px 28px;
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 24px;
  overflow: hidden;
  box-shadow: 0 20px 50px rgba(0, 0, 0, 0.55);
}

.hero-left {
  display: flex;
  flex-direction: column;
  gap: 10px;
  min-width: 0;
  flex: 1;
}

.hero-kicker {
  display: inline-flex;
  align-items: center;
  gap: 6px;
  width: fit-content;
  font-size: 10px;
  font-weight: 700;
  font-family: ui-monospace, Consolas, monospace;
  letter-spacing: 0.08em;
  color: var(--accent);
  background: rgba(255, 42, 85, 0.12);
  border: 1px solid rgba(255, 42, 85, 0.3);
  padding: 3px 9px;
  border-radius: 999px;
}

.hero-title {
  font-size: 28px;
  font-weight: 800;
  letter-spacing: -0.02em;
  color: #fff;
  line-height: 1.15;
}

.hero-sub {
  font-size: 12.5px;
  color: var(--text-secondary);
}

.hero-actions {
  display: flex;
  align-items: center;
  gap: 10px;
  margin-top: 4px;
}

.btn-primary-cta {
  display: inline-flex;
  align-items: center;
  gap: 8px;
  padding: 10px 20px;
  border-radius: 12px;
  background: var(--accent);
  color: #fff;
  font-size: 12.5px;
  font-weight: 700;
  box-shadow: 0 8px 24px rgba(255, 42, 85, 0.32);
  transition: transform 0.15s ease, background 0.15s ease;
}
.btn-primary-cta:hover {
  background: var(--accent-hover);
  transform: scale(1.03);
}

.btn-secondary-pill {
  display: inline-flex;
  align-items: center;
  gap: 6px;
  padding: 8px 14px;
  border-radius: 999px;
  background: rgba(255, 255, 255, 0.06);
  border: 1px solid var(--border-subtle);
  color: var(--text-secondary);
  font-size: 11.5px;
  font-weight: 600;
  transition: all 0.15s ease;
}
.btn-secondary-pill:hover {
  background: rgba(255, 255, 255, 0.12);
  color: #fff;
}
.btn-secondary-pill.active {
  background: #fff;
  color: #000;
  border-color: #fff;
}

.hero-right {
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 10px;
  flex-shrink: 0;
}

.hero-art-box {
  width: 168px;
  height: 168px;
  border-radius: 20px;
  overflow: hidden;
  border: 2px solid rgba(255, 255, 255, 0.18);
  box-shadow: 0 18px 40px rgba(0, 0, 0, 0.7);
  background: #12121a;
  cursor: pointer;
}
.hero-art-box img {
  width: 100%;
  height: 100%;
  object-fit: cover;
}

.hero-dots {
  display: flex;
  align-items: center;
  gap: 6px;
  padding: 4px 10px;
  border-radius: 999px;
  background: rgba(0, 0, 0, 0.65);
  border: 1px solid var(--border-subtle);
}
.hero-dot {
  width: 6px;
  height: 6px;
  border-radius: 999px;
  background: rgba(255, 255, 255, 0.3);
  transition: all 0.2s ease;
}
.hero-dot.active {
  width: 18px;
  background: var(--accent);
}

/* ─── Cache Strip & Section Headers ──────────────────────────────── */
.cache-strip {
  margin-top: 14px;
  padding: 9px 14px;
  border-radius: 12px;
  background: #0b0b11;
  border: 1px solid var(--border-subtle);
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 12px;
  font-size: 11.5px;
  color: var(--text-secondary);
}
.cache-strip-left {
  display: flex;
  align-items: center;
  gap: 8px;
}

.section-header {
  display: flex;
  align-items: center;
  justify-content: space-between;
  border-bottom: 1px solid #161620;
  padding-bottom: 8px;
  margin-top: 22px;
  margin-bottom: 12px;
}
.section-title-group {
  display: flex;
  align-items: center;
  gap: 8px;
  font-size: 14px;
  font-weight: 700;
  color: #fff;
}

.chip-row {
  display: flex;
  flex-wrap: wrap;
  gap: 8px;
  margin-bottom: 14px;
}

/* ─── Card Shelves & Track Table ─────────────────────────────────── */
.card-shelf {
  display: grid;
  grid-template-columns: repeat(auto-fill, minmax(150px, 1fr));
  gap: 12px;
}

.square-card {
  padding: 10px;
  border-radius: 14px;
  background: #09090d;
  border: 1px solid #181822;
  display: flex;
  flex-direction: column;
  gap: 8px;
  text-align: left;
  transition: transform 0.16s ease, background 0.16s ease, border-color 0.16s ease;
}
.square-card:hover {
  background: #13131b;
  border-color: rgba(255, 255, 255, 0.18);
  transform: translateY(-2px);
}
.square-card.active {
  border-color: var(--accent);
  box-shadow: 0 0 18px rgba(255, 42, 85, 0.2);
}

.square-card-img-wrap {
  position: relative;
  width: 100%;
  aspect-ratio: 1 / 1;
  border-radius: 10px;
  overflow: hidden;
  background: #14141d;
  display: flex;
  align-items: center;
  justify-content: center;
}
.square-card-img-wrap img {
  width: 100%;
  height: 100%;
  object-fit: cover;
}
.card-play-fab {
  position: absolute;
  right: 8px;
  bottom: 8px;
  width: 34px;
  height: 34px;
  border-radius: 999px;
  background: var(--accent);
  color: #fff;
  display: flex;
  align-items: center;
  justify-content: center;
  opacity: 0;
  transform: translateY(4px);
  transition: all 0.16s ease;
  box-shadow: 0 6px 16px rgba(0, 0, 0, 0.6);
}
.square-card:hover .card-play-fab,
.square-card.active .card-play-fab {
  opacity: 1;
  transform: translateY(0);
}

.card-title {
  font-size: 12.5px;
  font-weight: 700;
  color: #fff;
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
}
.square-card.active .card-title {
  color: var(--accent);
}
.card-sub {
  font-size: 11px;
  color: var(--text-muted);
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
}

.track-table {
  display: flex;
  flex-direction: column;
  gap: 4px;
}

.track-row {
  display: flex;
  align-items: center;
  gap: 12px;
  padding: 7px 10px;
  border-radius: 10px;
  transition: background 0.12s ease;
}
.track-row:hover {
  background: #12121a;
}
.track-row.active {
  background: rgba(255, 42, 85, 0.12);
}

.track-row-main {
  flex: 1;
  min-width: 0;
  display: flex;
  align-items: center;
  gap: 12px;
  text-align: left;
}
.track-idx {
  width: 24px;
  text-align: center;
  font-size: 11px;
  font-family: ui-monospace, Consolas, monospace;
  color: var(--text-muted);
}
.track-row.active .track-idx {
  color: var(--accent);
  font-weight: 700;
}

.track-cover {
  width: 42px;
  height: 42px;
  border-radius: 8px;
  overflow: hidden;
  background: #14141d;
  border: 1px solid var(--border-subtle);
  display: flex;
  align-items: center;
  justify-content: center;
  flex-shrink: 0;
}
.track-cover img {
  width: 100%;
  height: 100%;
  object-fit: cover;
}
.track-meta {
  flex: 1;
  min-width: 0;
}
.track-title {
  font-size: 13px;
  font-weight: 600;
  color: #fff;
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
}
.track-row.active .track-title {
  color: var(--accent);
}
.track-artist {
  font-size: 11px;
  color: var(--text-muted);
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
  margin-top: 2px;
}
.track-dur {
  width: 46px;
  text-align: right;
  font-size: 11px;
  font-family: ui-monospace, Consolas, monospace;
  color: var(--text-muted);
}

/* ─── Spy Jam 3-Column Discord Layout ────────────────────────────── */
.spyjam-layout {
  display: flex;
  width: 100%;
  height: 100%;
}
.spyjam-rail-left {
  width: 220px;
  min-width: 220px;
  background: #040406;
  border-right: 1px solid var(--border);
  padding: 12px;
  display: flex;
  flex-direction: column;
  gap: 10px;
}
.spyjam-center {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
  background: var(--bg-main);
}
.spyjam-rail-right {
  width: 226px;
  min-width: 226px;
  background: #040406;
  border-left: 1px solid var(--border);
  padding: 12px;
  display: flex;
  flex-direction: column;
  gap: 10px;
}
.spyjam-chat-header {
  height: 46px;
  padding: 0 16px;
  border-bottom: 1px solid var(--border);
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 8px;
}
.spyjam-messages {
  flex: 1;
  overflow-y: auto;
  padding: 16px;
  display: flex;
  flex-direction: column;
  gap: 12px;
}
.spyjam-msg-item {
  display: flex;
  flex-direction: column;
  gap: 3px;
}
.spyjam-msg-head {
  display: flex;
  align-items: baseline;
  gap: 6px;
}
.spyjam-chat-input-bar {
  padding: 12px 16px;
  border-top: 1px solid var(--border);
  display: flex;
  align-items: center;
  gap: 8px;
}
.voice-card {
  padding: 11px;
  border-radius: 12px;
  background: rgba(52, 211, 153, 0.08);
  border: 1px solid rgba(52, 211, 153, 0.28);
  display: flex;
  flex-direction: column;
  gap: 8px;
}

/* ─── Bottom PlayerBar ───────────────────────────────────────────── */
.playerbar {
  height: 84px;
  min-height: 84px;
  background: var(--bg-player);
  border-top: 1px solid var(--border);
  padding: 0 18px;
  display: grid;
  grid-template-columns: 1fr 1.4fr 1fr;
  align-items: center;
  gap: 16px;
}
.player-left {
  display: flex;
  align-items: center;
  gap: 12px;
  min-width: 0;
}
.player-art {
  width: 52px;
  height: 52px;
  border-radius: 10px;
  overflow: hidden;
  background: #14141c;
  border: 1px solid var(--border-subtle);
  display: flex;
  align-items: center;
  justify-content: center;
  flex-shrink: 0;
}
.player-art img {
  width: 100%;
  height: 100%;
  object-fit: cover;
}
.player-center {
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 6px;
}
.transport-row {
  display: flex;
  align-items: center;
  gap: 12px;
}
.circle-play-btn {
  width: 36px;
  height: 36px;
  border-radius: 999px;
  background: var(--accent);
  color: #fff;
  display: inline-flex;
  align-items: center;
  justify-content: center;
  box-shadow: 0 4px 14px rgba(255, 42, 85, 0.35);
  transition: transform 0.12s ease, background 0.12s ease;
}
.circle-play-btn:hover {
  background: var(--accent-hover);
  transform: scale(1.06);
}
.seek-row {
  width: 100%;
  display: flex;
  align-items: center;
  gap: 10px;
}
.time-label {
  font-size: 10.5px;
  font-family: ui-monospace, Consolas, monospace;
  color: var(--text-muted);
  min-width: 34px;
}
.player-right {
  display: flex;
  align-items: center;
  justify-content: flex-end;
  gap: 6px;
}

input[type="range"].spytify-range {
  -webkit-appearance: none;
  appearance: none;
  height: 4px;
  border-radius: 999px;
  background: rgba(255, 255, 255, 0.14);
  cursor: pointer;
  flex: 1;
}
input[type="range"].spytify-range::-webkit-slider-thumb {
  -webkit-appearance: none;
  appearance: none;
  width: 11px;
  height: 11px;
  border-radius: 999px;
  background: var(--accent);
  cursor: pointer;
}
input[type="range"].spytify-range:hover::-webkit-slider-thumb {
  background: #fff;
}

/* ─── Mini Player Mode ───────────────────────────────────────────── */
.mini-shell {
  width: 100vw;
  height: 100vh;
  background: #06060a;
  border: 1px solid rgba(255, 255, 255, 0.1);
  padding: 10px 12px;
  display: flex;
  flex-direction: column;
  justify-content: space-between;
}
.mini-top {
  display: flex;
  align-items: center;
  justify-content: space-between;
  font-size: 10px;
  font-family: ui-monospace, Consolas, monospace;
  color: var(--text-secondary);
}
.mini-mid {
  display: flex;
  align-items: center;
  gap: 10px;
}

/* Hidden playback containers for YouTube IFrame & SoundCloud Widget */
#spytify-media-dock {
  position: fixed;
  left: -9999px;
  top: -9999px;
  width: 2px;
  height: 2px;
  opacity: 0.001;
  pointer-events: none;
}
"#;
