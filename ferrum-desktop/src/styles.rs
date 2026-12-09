pub const APP_CSS: &str = r#"
:root {
  color-scheme: dark;
  --accent: #ff2a55;
  --accent-hover: #e61f47;
  --emerald: #34d399;
  --bg-black: #000000;
  --bg-main: #060608;
  --bg-player: #08080c;
  --bg-card: #0c0c10;
  --bg-card-alt: #09090d;
  --bg-hover: #14141c;
  --bg-active: #14141a;
  --border: #141418;
  --border-subtle: rgba(255, 255, 255, 0.08);
  --text-primary: #ffffff;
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
  font-family: 'Plus Jakarta Sans', 'Be Vietnam Pro', 'Inter', -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif;
  font-size: 13px;
  letter-spacing: -0.015em;
  font-feature-settings: "cv02", "cv03", "cv04", "cv11";
  overflow: hidden;
  -webkit-font-smoothing: antialiased;
}

::-webkit-scrollbar,
*::-webkit-scrollbar {
  display: none !important;
  width: 0 !important;
  height: 0 !important;
}
::-webkit-scrollbar-track,
*::-webkit-scrollbar-track {
  background: transparent !important;
}
::-webkit-scrollbar-thumb,
*::-webkit-scrollbar-thumb {
  background: transparent !important;
}
* {
  scrollbar-width: none !important;
  -ms-overflow-style: none !important;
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
  border: none;
  box-shadow: none;
  background: transparent;
}

@keyframes spytify-ping {
  75%, 100% {
    transform: scale(1.9);
    opacity: 0;
  }
}

.app-shell {
  position: relative;
  display: flex;
  flex-direction: column;
  width: 100vw;
  height: 100vh;
  background: var(--bg-main);
  border: 1px solid #181820;
  color: var(--text-primary);
}

/* ─── Soft Warm Light Mode Parity (v1.3.2 Paper Off-White) ──────── */
.app-shell.light-mode {
  color-scheme: light;
  --bg-black: #f4f2ec;
  --bg-main: #ece9e2;
  --bg-player: #f4f2ec;
  --bg-card: #f4f2ec;
  --bg-card-alt: #f4f2ec;
  --bg-hover: #e5e1d8;
  --bg-active: #e5e1d8;
  --border: #d8d3c8;
  --border-subtle: rgba(31, 36, 45, 0.12);
  --text-primary: #1f242d;
  --text-secondary: #434a56;
  --text-muted: #69707d;
  border-color: #d8d3c8;
}
.app-shell.light-mode .search-pill-wrap,
.app-shell.light-mode .home-pill-btn,
.app-shell.light-mode .user-pill,
.app-shell.light-mode .lang-pill {
  background: #e5e1d8;
  color: #3f3f46;
}
.app-shell.light-mode .home-pill-btn.active {
  background: #18181b;
  color: #ffffff;
  box-shadow: 0 2px 8px rgba(0, 0, 0, 0.16);
}
.app-shell.light-mode .search-pill-wrap .search-icon-btn {
  color: #3f3f46;
}
.app-shell.light-mode .titlebar-remote-pill {
  background: #ece9e2;
  border-color: #d8d3c8;
  color: #1f242d;
}
.app-shell.light-mode .titlebar-remote-pill:hover {
  background: #e5e1d8;
  color: #18181b;
  border-color: #c8c2b4;
}
.app-shell.light-mode .titlebar-circle-btn,
.app-shell.light-mode .menu-circle-btn,
.app-shell.light-mode .win-btn {
  color: #52525b;
}
.app-shell.light-mode .sidebar {
  background: #f4f2ec;
  border-right-color: #d8d3c8;
}
.app-shell.light-mode .brand-header,
.app-shell.light-mode .sidebar-footer {
  border-color: #d8d3c8;
}
.app-shell.light-mode .nav-item {
  color: #52525b;
}
.app-shell.light-mode .nav-item:hover {
  background: #ece9e2;
  color: #18181b;
}
.app-shell.light-mode .nav-item.active {
  background: #e5e1d8;
  color: #18181b;
  border-left-color: var(--accent-ink);
}

/* ─── TitleBar (CustomTitleBar.tsx exact) ───────────────────────── */
.titlebar {
  height: 48px;
  min-height: 48px;
  background: var(--bg-black);
  border-bottom: 1px solid #181820;
  display: grid;
  grid-template-columns: 1fr minmax(0, 560px) 1fr;
  align-items: center;
  padding-left: 10px;
  gap: 8px;
  position: relative;
  z-index: 50;
}
.app-shell.light-mode .titlebar {
  border-bottom-color: #d8d3c8;
}

.titlebar-left, .titlebar-right {
  display: flex;
  align-items: center;
  gap: 5px;
  min-width: 0;
  position: relative;
}
.titlebar-right {
  justify-content: flex-end;
}

.titlebar-center {
  width: 100%;
  max-width: 560px;
  padding: 0 8px;
  display: flex;
  align-items: center;
  justify-content: flex-start;
  gap: 8px;
  min-width: 0;
}

.search-pill-slot {
  flex: 1;
  min-width: 0;
  max-width: 500px;
  height: 32px;
  display: flex;
  align-items: center;
  justify-content: flex-start;
}

.titlebar-drag {
  flex: 1;
  height: 48px;
  min-width: 20px;
}

.menu-circle-btn {
  width: 32px;
  height: 32px;
  border-radius: 999px;
  display: inline-flex;
  align-items: center;
  justify-content: center;
  color: #a1a1aa;
  transition: all 0.15s ease;
}
.menu-circle-btn:hover {
  background: rgba(255, 255, 255, 0.1);
  color: #fff;
}

.dropdown-menu {
  position: absolute;
  top: 40px;
  left: 0;
  width: 230px;
  border-radius: 12px;
  background: #14141c;
  border: 1px solid rgba(255, 255, 255, 0.12);
  box-shadow: 0 20px 50px rgba(0, 0, 0, 0.75);
  padding: 6px;
  z-index: 120;
  display: flex;
  flex-direction: column;
  gap: 2px;
}
.dropdown-item {
  width: 100%;
  display: flex;
  align-items: center;
  gap: 10px;
  padding: 8px 10px;
  border-radius: 8px;
  font-size: 12px;
  font-weight: 500;
  color: #d4d4d8;
  text-align: left;
  transition: background 0.12s ease, color 0.12s ease;
}
.dropdown-item:hover {
  background: rgba(255, 255, 255, 0.08);
  color: #fff;
}
.dropdown-item.danger {
  color: #fb7185;
}
.dropdown-item.danger:hover {
  background: rgba(244, 63, 94, 0.16);
}
.dropdown-sep {
  height: 1px;
  background: rgba(255, 255, 255, 0.08);
  margin: 4px 0;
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
  transition: all 0.15s ease;
}
.nav-circle-btn:hover:not(:disabled) {
  background: rgba(255, 255, 255, 0.15);
  color: #fff;
}
.nav-circle-btn:disabled {
  opacity: 0.38;
  cursor: not-allowed;
}

.home-pill-btn {
  width: 32px;
  height: 32px;
  border-radius: 999px;
  display: inline-flex;
  align-items: center;
  justify-content: center;
  background: #1f1f26;
  color: #d4d4d8;
  transition: transform 0.15s ease, background 0.15s ease, color 0.15s ease;
  flex-shrink: 0;
}
.home-pill-btn:hover {
  background: #282832;
  color: #fff;
}
.home-pill-btn.active {
  background: #ffffff;
  color: #000000;
  box-shadow: 0 2px 10px rgba(255, 255, 255, 0.18);
}

/* Carpet Unroll Search Pill */
.search-pill-wrap {
  position: relative;
  display: flex;
  align-items: center;
  justify-content: flex-start;
  height: 32px;
  border-radius: 999px;
  overflow: hidden;
  background: #1f1f26;
  border: 1px solid transparent;
  width: 100%;
  max-width: 32px;
  transition: max-width 420ms cubic-bezier(0.22, 1, 0.36, 1), background-color 260ms ease, border-color 260ms ease;
  will-change: max-width;
  flex-shrink: 0;
  cursor: pointer;
}
.search-pill-wrap:hover {
  background: #282832;
}
.search-pill-wrap.expanded {
  max-width: 500px;
  border-color: rgba(255, 255, 255, 0.12);
  background: #1f1f26;
  cursor: text;
}
.search-pill-wrap.expanded:focus-within {
  border-color: rgba(255, 255, 255, 0.28);
  background: #262630;
}

.search-icon-btn {
  width: 32px;
  height: 32px;
  border-radius: 999px;
  display: inline-flex;
  align-items: center;
  justify-content: center;
  color: #d4d4d8;
  flex-shrink: 0;
}
.search-pill-input {
  flex: 1;
  min-width: 200px;
  height: 100%;
  border: none !important;
  outline: none !important;
  box-shadow: none !important;
  -webkit-appearance: none;
  appearance: none;
  background: transparent;
  font-size: 12px;
  font-weight: 500;
  color: inherit;
  padding-right: 54px;
  opacity: 0;
  pointer-events: none;
  transition: opacity 280ms ease-out;
}
.search-pill-wrap.expanded .search-pill-input {
  opacity: 1;
  pointer-events: auto;
}
.search-pill-input::placeholder {
  color: #a1a1aa;
}
.search-trailing {
  position: absolute;
  right: 6px;
  display: flex;
  align-items: center;
  gap: 4px;
  opacity: 0;
  pointer-events: none;
  transition: opacity 200ms ease-out;
}
.search-pill-wrap.expanded .search-trailing {
  opacity: 1;
  pointer-events: auto;
  transition-delay: 100ms;
}
.search-trail-btn {
  width: 22px;
  height: 22px;
  border-radius: 999px;
  display: inline-flex;
  align-items: center;
  justify-content: center;
  color: #a1a1aa;
}
.search-trail-btn:hover {
  background: rgba(255, 255, 255, 0.12);
  color: #fff;
}

.lang-pill, .user-pill {
  display: inline-flex;
  align-items: center;
  gap: 6px;
  height: 30px;
  padding: 0 10px;
  border-radius: 999px;
  background: #1f1f26;
  border: 1px solid rgba(255, 255, 255, 0.08);
  font-size: 11px;
  font-weight: 600;
  color: #e4e4e7;
  transition: background 0.15s ease;
}
.lang-pill:hover, .user-pill:hover {
  background: #282832;
}
.user-pill {
  padding-left: 5px;
}
.user-avatar-img {
  width: 20px;
  height: 20px;
  border-radius: 999px;
  object-fit: cover;
}
.titlebar-remote-pill {
  display: inline-flex;
  align-items: center;
  gap: 6px;
  height: 30px;
  padding: 0 11px;
  border-radius: 999px;
  font-size: 11px;
  font-weight: 600;
  color: #d4d4d8;
  background: #1f1f26;
  border: 1px solid rgba(255, 255, 255, 0.08);
  margin-right: 2px;
  transition: all 0.15s ease;
}
.titlebar-remote-pill:hover {
  background: #282832;
  color: #ffffff;
  border-color: rgba(255, 255, 255, 0.15);
}
.titlebar-remote-pill.active {
  background: rgba(255, 255, 255, 0.09);
  border-color: rgba(255, 255, 255, 0.18);
  color: #ffffff;
}
.remote-pill-dot {
  width: 6px;
  height: 6px;
  border-radius: 50%;
  background: #52525b;
  flex-shrink: 0;
}
.titlebar-remote-pill.active .remote-pill-dot {
  background: #34d399;
}
.titlebar-circle-btn {
  width: 32px;
  height: 32px;
  border-radius: 999px;
  display: inline-flex;
  align-items: center;
  justify-content: center;
  color: #a1a1aa;
  transition: background 0.15s ease, color 0.15s ease;
}
.titlebar-circle-btn:hover {
  background: rgba(255, 255, 255, 0.1);
  color: #ffffff;
}
.titlebar-avatar-btn {
  width: 32px;
  height: 32px;
  border-radius: 999px;
  overflow: hidden;
  background: #1f1f26;
  border: 1px solid rgba(255, 255, 255, 0.16);
  display: inline-flex;
  align-items: center;
  justify-content: center;
  padding: 0;
  color: #a1a1aa;
  transition: transform 0.15s ease, border-color 0.15s ease;
}
.titlebar-avatar-btn:hover {
  transform: scale(1.06);
  border-color: rgba(255, 255, 255, 0.35);
}
.titlebar-avatar-btn img {
  width: 100%;
  height: 100%;
  object-fit: cover;
}
.lang-dropdown-menu {
  position: absolute;
  top: 40px;
  right: 0;
  width: 156px;
  border-radius: 12px;
  background: #14141c;
  border: 1px solid rgba(255, 255, 255, 0.12);
  box-shadow: 0 20px 50px rgba(0, 0, 0, 0.78);
  padding: 5px;
  z-index: 125;
  display: flex;
  flex-direction: column;
  gap: 2px;
}
.nav-count-plain {
  font-size: 10px;
  font-variant-numeric: tabular-nums;
  color: #666677;
  font-weight: 500;
}

.ghost-icon-btn {
  width: 30px;
  height: 30px;
  border-radius: 8px;
  display: inline-flex;
  align-items: center;
  justify-content: center;
  color: #888899;
  transition: background 0.15s ease, color 0.15s ease;
  flex-shrink: 0;
}
.ghost-icon-btn:hover {
  background: rgba(255, 255, 255, 0.08);
  color: var(--text-primary);
}
.ghost-icon-btn.active {
  color: var(--accent);
  background: color-mix(in srgb, var(--accent) 16%, transparent);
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
  position: relative;
}

/* ─── Sidebar (Sidebar.tsx exact) ────────────────────────────────── */
.sidebar {
  width: 224px;
  min-width: 224px;
  height: 100%;
  background: var(--bg-black);
  border-right: 1px solid var(--border);
  display: flex;
  flex-direction: column;
  transition: width 0.2s ease, min-width 0.2s ease;
  z-index: 20;
}
.sidebar.collapsed {
  width: 64px;
  min-width: 64px;
}

.brand-header {
  padding: 14px 16px;
  border-bottom: 1px solid var(--border);
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 8px;
}
.sidebar.collapsed .brand-header {
  justify-content: center;
  padding: 12px 8px;
}
.brand-left {
  display: flex;
  align-items: center;
  gap: 11px;
  cursor: pointer;
}
.brand-logo {
  width: 36px;
  height: 36px;
  border-radius: 11px;
  object-fit: cover;
}
.brand-title {
  font-size: 14px;
  font-weight: 700;
  color: var(--text-primary);
  display: flex;
  align-items: center;
  gap: 6px;
}
.brand-left:hover .brand-title {
  color: #00E5FF;
}
.pulse-dot-wrap {
  position: relative;
  width: 6px;
  height: 6px;
  display: inline-flex;
  align-items: center;
  justify-content: center;
}
.pulse-dot-ping {
  position: absolute;
  inset: 0;
  border-radius: 999px;
  background: var(--accent);
  animation: spytify-ping 1.5s cubic-bezier(0, 0, 0.2, 1) infinite;
}
.pulse-dot {
  position: relative;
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
  font-size: 10px;
  font-variant-numeric: tabular-nums;
  font-weight: 700;
  letter-spacing: 0.08em;
  color: var(--accent);
  margin-top: 1px;
}

.nav-section {
  padding: 12px;
  display: flex;
  flex-direction: column;
  gap: 2px;
}
.sidebar.collapsed .nav-section {
  padding: 8px;
}
.sidebar-scroll {
  flex: 1;
  overflow-y: auto;
  padding: 4px 12px 12px;
  display: flex;
  flex-direction: column;
  gap: 2px;
}
.sidebar.collapsed .sidebar-scroll {
  padding: 6px 8px;
}
.nav-group-row {
  padding: 12px 16px 4px;
  display: flex;
  align-items: center;
  justify-content: space-between;
  font-size: 10px;
  font-weight: 600;
  letter-spacing: 0.08em;
  color: #666677;
  font-variant-numeric: tabular-nums;
  text-transform: uppercase;
}

.nav-item {
  width: 100%;
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 8px;
  padding: 9px 12px;
  border-radius: 8px;
  border-left: 2px solid transparent;
  color: #888899;
  font-size: 12px;
  font-weight: 500;
  transition: all 0.15s ease;
}
.sidebar.collapsed .nav-item {
  justify-content: center;
  padding: 10px 6px;
}
.nav-item:hover {
  background: #0e0e12;
  color: var(--text-primary);
}
.nav-item.active {
  background: var(--bg-active);
  border-left-color: var(--accent);
  color: var(--text-primary);
  font-weight: 600;
}
.nav-item-left {
  display: flex;
  align-items: center;
  gap: 11px;
  min-width: 0;
}
.nav-item-label {
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
}

.badge-pill {
  font-size: 9px;
  font-variant-numeric: tabular-nums;
  font-weight: 700;
  padding: 1.5px 6px;
  border-radius: 5px;
  border: 1px solid rgba(255, 255, 255, 0.1);
  background: rgba(255, 255, 255, 0.06);
  color: var(--text-secondary);
}
.badge-yt {
  background: rgba(220, 38, 38, 0.15);
  border-color: rgba(239, 68, 68, 0.3);
  color: #ef4444;
}
.badge-sc {
  background: rgba(249, 115, 22, 0.15);
  border-color: rgba(249, 115, 22, 0.3);
  color: #fb923c;
}
.badge-aud {
  background: rgba(255, 255, 255, 0.08);
  border-color: rgba(255, 255, 255, 0.12);
  color: #d4d4d8;
}
.badge-emerald {
  background: rgba(52, 211, 153, 0.16);
  border-color: rgba(52, 211, 153, 0.35);
  color: var(--emerald);
}
.badge-crimson {
  background: color-mix(in srgb, var(--accent) 16%, transparent);
  border-color: color-mix(in srgb, var(--accent) 35%, transparent);
  color: var(--accent);
}

.sidebar-footer {
  padding: 9px 14px;
  border-top: 1px solid var(--border);
  display: flex;
  align-items: center;
  justify-content: space-between;
  font-size: 10px;
  font-variant-numeric: tabular-nums;
  color: #666;
}
.version-chip {
  padding: 2px 6px;
  border-radius: 5px;
  background: #101014;
  border: 1px solid #202028;
  color: #888;
  font-size: 9px;
  font-weight: 700;
}
.version-chip:hover {
  background: #181822;
  color: #fff;
}

/* ─── Main Content ───────────────────────────────────────────────── */
.main-content {
  flex: 1;
  min-width: 0;
  height: 100%;
  background: var(--bg-main);
  overflow-y: auto;
  padding: 24px 28px 48px;
}
.main-content.spyjam-shell {
  padding: 0;
  overflow: hidden;
  display: flex;
}

/* ─── HomeTrendingView.tsx Exact Layout ──────────────────────────── */
.smartdj-header {
  display: flex;
  align-items: center;
  justify-content: space-between;
  border-bottom: 1px solid rgba(255, 255, 255, 0.06);
  padding-bottom: 14px;
  margin-bottom: 24px;
}
.smartdj-meta-row {
  display: flex;
  align-items: center;
  gap: 10px;
  margin-bottom: 5px;
}
.smartdj-pill {
  display: inline-flex;
  align-items: center;
  gap: 6px;
  font-size: 11px;
  font-weight: 600;
  font-variant-numeric: tabular-nums;
  padding: 2px 10px;
  border-radius: 999px;
  color: var(--accent-ink, var(--accent));
  background: color-mix(in srgb, var(--accent) 12%, transparent);
  border: 1px solid color-mix(in srgb, var(--accent) 26%, transparent);
}
.app-shell.light-mode .smartdj-pill {
  background: rgba(31, 36, 45, 0.05);
  border-color: #d8d3c8;
}
.smartdj-h1 {
  font-size: 22px;
  font-weight: 700;
  letter-spacing: -0.02em;
  color: var(--text-primary);
}

/* Hero Showcase Billboard */
.hero-billboard {
  position: relative;
  width: 100%;
  height: 268px;
  border-radius: 22px;
  overflow: hidden;
  background: #09090e;
  border: 1px solid rgba(255, 255, 255, 0.1);
  box-shadow: 0 24px 55px rgba(0, 0, 0, 0.6);
  display: flex;
  align-items: center;
  justify-content: space-between;
  padding: 26px 32px;
  gap: 24px;
  margin-bottom: 26px;
}
.hero-backdrop-img {
  position: absolute;
  inset: 0;
  width: 100%;
  height: 100%;
  object-fit: cover;
  filter: grayscale(100%);
  opacity: 0.16;
  transform: scale(1.06);
  pointer-events: none;
}
.hero-backdrop-grad {
  position: absolute;
  inset: 0;
  background: linear-gradient(to right, #09090e 0%, rgba(9, 9, 14, 0.84) 55%, rgba(9, 9, 14, 0.35) 100%);
  pointer-events: none;
}
.hero-left {
  position: relative;
  z-index: 2;
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
  gap: 12px;
}
.hero-badges {
  display: flex;
  align-items: center;
  gap: 8px;
}
.hero-artist-badge {
  display: inline-flex;
  align-items: center;
  gap: 6px;
  font-size: 11px;
  font-weight: 700;
  font-variant-numeric: tabular-nums;
  letter-spacing: 0.06em;
  text-transform: uppercase;
  padding: 4px 10px;
  border-radius: 999px;
  color: var(--accent);
  background: color-mix(in srgb, var(--accent) 16%, transparent);
  border: 1px solid color-mix(in srgb, var(--accent) 36%, transparent);
}
.hero-rank-badge {
  font-size: 11px;
  font-variant-numeric: tabular-nums;
  font-weight: 700;
  padding: 3px 9px;
  border-radius: 999px;
  background: rgba(255, 255, 255, 0.1);
  border: 1px solid rgba(255, 255, 255, 0.12);
  color: #f4f4f6;
}
.hero-title {
  font-size: 40px;
  font-weight: 900;
  letter-spacing: -0.03em;
  color: #ffffff;
  line-height: 1.08;
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
}
.hero-meta {
  display: flex;
  align-items: center;
  gap: 10px;
  font-size: 13px;
  color: #d4d4d8;
}
.hero-right {
  position: relative;
  z-index: 2;
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 10px;
  flex-shrink: 0;
}
.hero-art-box {
  position: relative;
  width: 184px;
  height: 184px;
  border-radius: 22px;
  overflow: hidden;
  border: 2px solid rgba(255, 255, 255, 0.2);
  box-shadow: 0 20px 45px rgba(0, 0, 0, 0.75);
  background: #12121a;
  cursor: pointer;
}
.hero-art-box img {
  width: 100%;
  height: 100%;
  object-fit: cover;
  transition: transform 0.35s ease;
}
.hero-art-box:hover img {
  transform: scale(1.06);
}
.hero-dots {
  display: flex;
  align-items: center;
  gap: 6px;
  padding: 4px 10px;
  border-radius: 999px;
  background: rgba(0, 0, 0, 0.72);
  border: 1px solid rgba(255, 255, 255, 0.1);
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

.btn-primary-cta {
  display: inline-flex;
  align-items: center;
  gap: 8px;
  padding: 10px 20px;
  border-radius: 12px;
  background: var(--accent);
  color: var(--accent-fg, #fff);
  font-size: 13px;
  font-weight: 700;
  box-shadow: 0 8px 24px color-mix(in srgb, var(--accent) 35%, transparent);
  transition: transform 0.15s ease, opacity 0.15s ease;
  width: fit-content;
}
.btn-primary-cta:hover {
  transform: scale(1.03);
  opacity: 0.94;
}

.btn-secondary-pill {
  display: inline-flex;
  align-items: center;
  gap: 6px;
  padding: 7px 13px;
  border-radius: 12px;
  background: rgba(255, 255, 255, 0.06);
  border: 1px solid rgba(255, 255, 255, 0.1);
  color: var(--text-secondary);
  font-size: 12px;
  font-weight: 600;
  transition: all 0.15s ease;
}
.btn-secondary-pill:hover {
  background: rgba(255, 255, 255, 0.12);
  color: var(--text-primary);
}
.btn-secondary-pill.active {
  background: #ffffff;
  color: #09090b;
  border-color: #ffffff;
}

/* Section Headers */
.section-header {
  display: flex;
  align-items: center;
  justify-content: space-between;
  border-bottom: 1px solid #161620;
  padding-bottom: 10px;
  margin-bottom: 14px;
  gap: 12px;
}
.app-shell.light-mode .section-header {
  border-bottom-color: #e2e8f0;
}
.section-title-group {
  display: flex;
  align-items: center;
  gap: 10px;
  font-size: 14px;
  font-weight: 700;
  color: var(--text-primary);
}
.trending-icon-tile {
  width: 28px;
  height: 28px;
  border-radius: 8px;
  display: inline-flex;
  align-items: center;
  justify-content: center;
  color: var(--accent-ink, var(--accent));
  background: color-mix(in srgb, var(--accent) 16%, transparent);
}

/* Recent Artists 1-Row Horizontal Shelf */
.artist-h-scroll {
  display: flex;
  align-items: stretch;
  gap: 12px;
  overflow-x: auto;
  padding: 4px 2px 10px;
  margin-bottom: 24px;
}
.artist-h-card {
  width: 146px;
  min-width: 146px;
  padding: 11px;
  border-radius: 16px;
  background: var(--bg-card-alt);
  border: 1px solid #181822;
  display: flex;
  flex-direction: column;
  align-items: center;
  text-align: center;
  cursor: pointer;
  transition: all 0.18s ease;
}
.artist-h-card:hover {
  background: var(--bg-hover);
  transform: translateY(-2px);
}
.artist-h-card.active {
  border-color: var(--accent);
  box-shadow: 0 0 18px color-mix(in srgb, var(--accent) 26%, transparent);
}
.artist-card-img-wrap {
  position: relative;
  width: 100%;
  aspect-ratio: 1 / 1;
  border-radius: 14px;
  overflow: hidden;
  background: #12121a;
  border: 1px solid rgba(255, 255, 255, 0.1);
  margin-bottom: 9px;
}
.artist-card-img-wrap img {
  width: 100%;
  height: 100%;
  object-fit: cover;
}
.mix-tag {
  position: absolute;
  top: 6px;
  left: 6px;
  font-size: 8.5px;
  font-variant-numeric: tabular-nums;
  font-weight: 700;
  text-transform: uppercase;
  padding: 2px 6px;
  border-radius: 6px;
  background: rgba(0, 0, 0, 0.78);
  border: 1px solid rgba(255, 255, 255, 0.14);
  color: #e4e4e7;
  opacity: 0;
  transition: opacity 150ms ease;
}
.artist-h-card:hover .mix-tag {
  opacity: 1;
}
.card-play-fab {
  position: absolute;
  right: 7px;
  bottom: 7px;
  width: 32px;
  height: 32px;
  border-radius: 10px;
  background: var(--accent);
  color: var(--accent-fg, #fff);
  display: flex;
  align-items: center;
  justify-content: center;
  opacity: 0;
  transform: translateY(4px);
  transition: all 0.16s ease;
}
.artist-h-card:hover .card-play-fab,
.artist-h-card.active .card-play-fab {
  opacity: 1;
  transform: translateY(0);
}
.card-title {
  width: 100%;
  font-size: 12px;
  font-weight: 700;
  color: var(--text-primary);
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
}
.artist-h-card.active .card-title {
  color: var(--accent);
}
.card-sub {
  width: 100%;
  font-size: 10px;
  font-variant-numeric: tabular-nums;
  color: var(--text-muted);
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
  margin-top: 2px;
}

/* Genre Dropdown Menu */
.genre-dropdown-wrap {
  position: relative;
}
.genre-dropdown-panel {
  position: absolute;
  left: 0;
  top: 38px;
  width: 268px;
  max-height: 350px;
  overflow-y: auto;
  padding: 6px;
  border-radius: 16px;
  background: rgba(12, 12, 18, 0.96);
  backdrop-filter: blur(18px);
  border: 1px solid rgba(255, 255, 255, 0.14);
  box-shadow: 0 24px 55px rgba(0, 0, 0, 0.8);
  z-index: 90;
  display: flex;
  flex-direction: column;
  gap: 2px;
}
.genre-opt {
  width: 100%;
  text-align: left;
  padding: 8px 11px;
  border-radius: 10px;
  font-size: 12px;
  color: #d4d4d8;
  display: flex;
  align-items: center;
  justify-content: space-between;
}
.genre-opt:hover {
  background: rgba(255, 255, 255, 0.09);
  color: #fff;
}
.genre-opt.active {
  background: #ffffff;
  color: #09090b;
  font-weight: 700;
}

/* Top 10 Trending 2-Zone Layout */
.top10-showcase {
  display: flex;
  gap: 16px;
  align-items: stretch;
}
.champion-card {
  width: 320px;
  min-width: 320px;
  border-radius: 18px;
  background: var(--bg-card);
  border: 1px solid var(--border-subtle);
  padding: 18px;
  display: flex;
  flex-direction: column;
  justify-content: space-between;
  cursor: pointer;
  transition: border-color 0.15s ease;
}
.champion-card:hover {
  border-color: rgba(255, 255, 255, 0.2);
}
.champion-card.active {
  border-color: var(--accent);
}
.champion-top {
  display: flex;
  align-items: center;
  justify-content: space-between;
  font-size: 11px;
  font-weight: 600;
  color: var(--text-secondary);
}
.champion-art {
  position: relative;
  width: 196px;
  height: 196px;
  margin: 16px auto;
  border-radius: 14px;
  overflow: hidden;
  border: 1px solid var(--border-subtle);
  background: #14141c;
  box-shadow: 0 14px 35px rgba(0, 0, 0, 0.5);
}
.champion-art img {
  width: 100%;
  height: 100%;
  object-fit: cover;
}
.champion-play-btn {
  width: 100%;
  height: 36px;
  border-radius: 10px;
  background: var(--accent);
  color: #fff;
  font-size: 12px;
  font-weight: 700;
  display: flex;
  align-items: center;
  justify-content: center;
  gap: 8px;
  margin-top: 12px;
}

.runnerups-panel {
  flex: 1;
  min-width: 0;
  border-radius: 18px;
  background: var(--bg-card);
  border: 1px solid var(--border-subtle);
  padding: 10px;
  display: grid;
  grid-template-columns: repeat(auto-fill, minmax(280px, 1fr));
  gap: 4px 10px;
  align-content: start;
}
.runner-row {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 8px;
  padding: 7px 10px;
  border-radius: 10px;
  transition: background 0.12s ease;
}
.runner-row:hover {
  background: rgba(255, 255, 255, 0.05);
}
.runner-row.active {
  background: rgba(255, 255, 255, 0.08);
}

/* Track Table & Rows */
.chip-row {
  display: flex;
  flex-wrap: wrap;
  gap: 8px;
  margin-bottom: 14px;
}
.track-table {
  width: 100%;
  display: flex;
  flex-direction: column;
  gap: 0;
}
.track-row {
  display: flex;
  align-items: center;
  gap: 10px;
  padding: 7px 10px;
  border-radius: 10px;
  transition: background 0.12s ease;
}
.track-row:hover {
  background: rgba(255, 255, 255, 0.05);
}
.track-row.active {
  background: color-mix(in srgb, var(--accent) 14%, transparent);
}
.track-grid-row {
  width: 100%;
  height: 54px;
  display: grid;
  grid-template-columns: 40px minmax(0, 1.35fr) minmax(0, 1fr) 92px 128px;
  align-items: center;
  gap: 10px;
  padding: 0 12px;
  border-left: 2px solid transparent;
  border-bottom: 1px solid rgba(255, 255, 255, 0.045);
  border-radius: 6px;
  transition: background 0.12s ease;
  cursor: pointer;
}
.track-grid-row:hover {
  background: rgba(255, 255, 255, 0.035);
}
.track-grid-row.active {
  border-left-color: var(--accent);
  background: color-mix(in srgb, var(--accent) 12%, transparent);
}
.track-grid-row.active .track-title {
  color: var(--accent);
}
.track-table.compact .track-grid-row {
  grid-template-columns: 32px minmax(0, 1fr) 112px;
  height: 50px;
  padding: 0 8px;
}
.track-col-title {
  display: flex;
  align-items: center;
  gap: 11px;
  min-width: 0;
}
.track-col-artist {
  display: flex;
  flex-direction: column;
  min-width: 0;
}
.track-col-source {
  display: flex;
  justify-content: center;
}
.track-col-actions {
  display: flex;
  align-items: center;
  justify-content: flex-end;
  gap: 4px;
}
.track-head-btn {
  display: inline-flex;
  align-items: center;
  gap: 4px;
  text-align: left;
  color: inherit;
  font-size: inherit;
  font-weight: inherit;
  letter-spacing: inherit;
  text-transform: inherit;
}
.track-head-btn:hover {
  color: #ffffff;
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
  font-variant-numeric: tabular-nums;
  color: var(--text-muted);
  flex-shrink: 0;
}
.track-row.active .track-idx,
.runner-row.active .track-idx {
  color: var(--accent);
  font-weight: 700;
}
.track-cover {
  width: 38px;
  height: 38px;
  border-radius: 7px;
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
  color: var(--text-primary);
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
}
.track-row.active .track-title,
.runner-row.active .track-title {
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
  width: 44px;
  text-align: right;
  font-size: 11px;
  font-variant-numeric: tabular-nums;
  color: var(--text-muted);
}

/* ─── Profile, Albums & Local Views ──────────────────────────────── */
.settings-grid {
  display: grid;
  grid-template-columns: repeat(auto-fit, minmax(260px, 1fr));
  gap: 14px;
  margin-top: 16px;
}
.settings-card {
  padding: 18px;
  border-radius: 16px;
  background: var(--bg-card);
  border: 1px solid var(--border-subtle);
  display: flex;
  flex-direction: column;
  gap: 12px;
}
.swatch-row {
  display: flex;
  gap: 10px;
  flex-wrap: wrap;
}
.swatch-btn {
  width: 28px;
  height: 28px;
  border-radius: 999px;
  border: 2px solid transparent;
  transition: transform 0.15s ease;
}
.swatch-btn:hover {
  transform: scale(1.1);
}
.swatch-btn.active {
  border-color: #ffffff;
  box-shadow: 0 0 12px rgba(255, 255, 255, 0.45);
}

.plain-input {
  height: 36px;
  border-radius: 10px;
  background: #12121a;
  border: 1px solid var(--border-subtle);
  padding: 0 12px;
  font-size: 12px;
  color: var(--text-primary);
  flex: 1;
}
.plain-input:focus {
  border-color: var(--accent);
}

/* ─── Spy Jam 3-Column Layout ────────────────────────────────────── */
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
  background: #0e0e15;
}
.spyjam-rail-right {
  width: 226px;
  min-width: 226px;
  background: #0a0a10;
  border-left: 1px solid var(--border);
  padding: 12px;
  display: flex;
  flex-direction: column;
  gap: 10px;
}
.spyjam-send-btn {
  width: 34px;
  height: 34px;
  border-radius: 10px;
  background: #1c1c28;
  border: 1px solid rgba(255, 255, 255, 0.1);
  color: #e4e4e7;
  display: inline-flex;
  align-items: center;
  justify-content: center;
  flex-shrink: 0;
  transition: background 0.15s ease, color 0.15s ease;
}
.spyjam-send-btn:hover {
  background: #282838;
  color: #ffffff;
}
.spyjam-chat-header {
  height: 46px;
  padding: 0 16px;
  border-bottom: 1px solid var(--border);
  display: flex;
  align-items: center;
  justify-content: space-between;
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
  position: relative;
  padding: 12px 16px;
  border-top: 1px solid var(--border);
  display: flex;
  align-items: center;
  gap: 8px;
}

/* ─── Slide-in Drawers & Popovers (Queue, Lyrics, Audio Settings) ── */
.queue-backdrop {
  position: fixed;
  inset: 0;
  background: rgba(0, 0, 0, 0.58);
  backdrop-filter: blur(4px);
  z-index: 58;
}
.side-drawer {
  position: absolute;
  top: 0;
  right: 0;
  bottom: 0;
  width: 450px;
  max-width: 100vw;
  background: #09090b;
  border-left: 1px solid rgba(255, 255, 255, 0.1);
  box-shadow: -24px 0 64px rgba(0, 0, 0, 0.78);
  z-index: 60;
  display: flex;
  flex-direction: column;
}
.drawer-head {
  padding: 14px 18px;
  border-bottom: 1px solid rgba(255, 255, 255, 0.08);
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 10px;
  background: rgba(9, 9, 11, 0.88);
}
.drawer-body {
  flex: 1;
  overflow-y: auto;
  padding: 16px 18px;
  display: flex;
  flex-direction: column;
  gap: 16px;
}
.queue-icon-tile {
  width: 32px;
  height: 32px;
  border-radius: 9px;
  background: rgba(255, 255, 255, 0.05);
  border: 1px solid rgba(255, 255, 255, 0.1);
  color: #d4d4d8;
  display: inline-flex;
  align-items: center;
  justify-content: center;
  flex-shrink: 0;
}
.queue-now-card {
  display: flex;
  align-items: center;
  gap: 12px;
  padding: 11px 12px;
  border-radius: 16px;
  border: 1px solid rgba(255, 255, 255, 0.1);
  background: rgba(24, 24, 27, 0.5);
}
.queue-now-art {
  position: relative;
  width: 48px;
  height: 48px;
  border-radius: 12px;
  overflow: hidden;
  border: 1px solid rgba(255, 255, 255, 0.1);
  background: #09090b;
  display: flex;
  align-items: center;
  justify-content: center;
  flex-shrink: 0;
}
.queue-now-art img {
  width: 100%;
  height: 100%;
  object-fit: cover;
}
.queue-now-spin-overlay {
  position: absolute;
  inset: 0;
  background: rgba(0, 0, 0, 0.42);
  display: flex;
  align-items: center;
  justify-content: center;
  color: rgba(255, 255, 255, 0.85);
}
.queue-src-filters {
  display: flex;
  flex-wrap: wrap;
  gap: 6px;
  margin-bottom: 6px;
}
.queue-src-chip {
  display: inline-flex;
  align-items: center;
  gap: 5px;
  padding: 4px 9px;
  border-radius: 999px;
  font-size: 10.5px;
  font-weight: 600;
  border: 1px solid rgba(255, 255, 255, 0.08);
  background: rgba(255, 255, 255, 0.03);
  color: var(--text-muted);
  transition: all 0.12s ease;
}
.queue-src-chip.active {
  background: rgba(255, 255, 255, 0.1);
  border-color: rgba(255, 255, 255, 0.22);
  color: #ffffff;
}
.lyric-line {
  font-size: 14px;
  line-height: 1.5;
  color: #71717a;
  padding: 4px 6px;
  border-radius: 8px;
  transition: all 0.2s ease;
}
.lyric-line.active {
  color: #ffffff;
  font-size: 16px;
  font-weight: 700;
  background: color-mix(in srgb, var(--accent) 16%, transparent);
}

.audio-popover {
  position: absolute;
  right: 18px;
  bottom: 94px;
  width: 280px;
  padding: 14px;
  border-radius: 16px;
  background: #12121a;
  border: 1px solid rgba(255, 255, 255, 0.14);
  box-shadow: 0 20px 50px rgba(0, 0, 0, 0.8);
  z-index: 100;
  display: flex;
  flex-direction: column;
  gap: 10px;
}

/* ─── Bottom PlayerBar (PlayerBar.tsx Top Timeline & Slide Minimize) */
.playerbar-shell {
  position: relative;
  height: 56px;
  min-height: 56px;
  background: #060608;
  border-top: 1px solid #14141a;
  overflow: hidden;
  flex-shrink: 0;
  z-index: 70;
  transition: height 420ms cubic-bezier(0.22, 1, 0.36, 1), min-height 420ms cubic-bezier(0.22, 1, 0.36, 1);
  will-change: height;
}
.playerbar-shell.minimized {
  height: 32px;
  min-height: 32px;
}
.app-shell.light-mode .playerbar-shell {
  background: #ffffff;
  border-top-color: #e2e8f0;
}
.playerbar-minibar {
  position: absolute;
  top: 0;
  left: 0;
  right: 0;
  height: 32px;
  padding: 0 16px;
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 12px;
  cursor: pointer;
  transform: translateY(-100%);
  opacity: 0;
  pointer-events: none;
  transition: transform 360ms cubic-bezier(0.22, 1, 0.36, 1), opacity 180ms ease, background-color 200ms ease;
  will-change: transform, opacity;
}
.playerbar-shell.minimized .playerbar-minibar {
  transform: translateY(0%);
  opacity: 1;
  pointer-events: auto;
  z-index: 20;
  transition: transform 420ms cubic-bezier(0.22, 1, 0.36, 1) 40ms, opacity 240ms ease 80ms, background-color 200ms ease;
}
.playerbar-minibar:hover {
  background: #0c0c12;
}
.app-shell.light-mode .playerbar-minibar:hover {
  background: #f1f5f9;
}
.playerbar-full {
  position: absolute;
  bottom: 0;
  left: 0;
  right: 0;
  height: 56px;
  padding: 0 14px;
  display: grid;
  grid-template-columns: minmax(0, 1fr) auto minmax(0, 1fr);
  align-items: center;
  gap: 12px;
  transform: translateY(0%);
  opacity: 1;
  pointer-events: auto;
  transition: transform 420ms cubic-bezier(0.22, 1, 0.36, 1), opacity 240ms ease 40ms;
  will-change: transform, opacity;
}
.playerbar-shell.minimized .playerbar-full {
  transform: translateY(100%);
  opacity: 0;
  pointer-events: none;
  transition: transform 420ms cubic-bezier(0.22, 1, 0.36, 1), opacity 220ms ease;
}
.playerbar-top-seek {
  position: absolute;
  top: 0;
  left: 0;
  right: 0;
  height: 3px;
  background: #181822;
  cursor: pointer;
  z-index: 25;
  transition: height 0.14s ease;
}
.app-shell.light-mode .playerbar-top-seek {
  background: #cbd5e1;
}
.playerbar-top-seek:hover {
  height: 6px;
}
.playerbar-top-seek-fill {
  height: 100%;
  background: var(--accent);
  box-shadow: 0 0 10px var(--accent);
  pointer-events: none;
  transition: width 0.1s linear;
}
.yt-stream-pill {
  display: inline-flex;
  align-items: center;
  gap: 5px;
  padding: 3px 8px;
  border-radius: 7px;
  font-size: 9.5px;
  font-weight: 700;
  font-variant-numeric: tabular-nums;
  background: #14141a;
  color: #ff4e6b;
  border: 1px solid rgba(255, 78, 107, 0.4);
  white-space: nowrap;
  flex-shrink: 0;
  transition: all 0.15s ease;
}
.yt-stream-pill:hover,
.yt-stream-pill.active {
  background: rgba(244, 63, 94, 0.22);
  color: #ffffff;
  border-color: #fb7185;
}
.yt-live-dot {
  width: 6px;
  height: 6px;
  border-radius: 50%;
  background: #fb7185;
  flex-shrink: 0;
  animation: spytify-eq-bar 1.2s ease-in-out infinite;
}
.player-left {
  display: flex;
  align-items: center;
  gap: 10px;
  min-width: 0;
}
.player-art {
  width: 38px;
  height: 38px;
  border-radius: 8px;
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
@keyframes spytify-spin {
  from { transform: rotate(0deg); }
  to { transform: rotate(360deg); }
}
.disc-spin {
  animation: spytify-spin 4s linear infinite;
}
.minimize-bar-btn {
  width: 28px;
  height: 28px;
  border-radius: 8px;
  border: 1px solid rgba(255, 255, 255, 0.1);
  color: #d4d4d8;
  display: inline-flex;
  align-items: center;
  justify-content: center;
  flex-shrink: 0;
  transition: background 0.15s ease, color 0.15s ease;
}
.minimize-bar-btn:hover {
  background: rgba(255, 255, 255, 0.1);
  color: #ffffff;
}
.player-center {
  justify-self: center;
  display: flex;
  align-items: center;
  justify-content: center;
}
.transport-row {
  display: flex;
  align-items: center;
  gap: 14px;
}
.player-inline-time {
  display: inline-flex;
  align-items: center;
  gap: 4px;
  font-variant-numeric: tabular-nums;
  font-size: 11px;
  color: #8e8e9f;
  margin-left: 8px;
  white-space: nowrap;
  font-variant-numeric: tabular-nums;
}
.player-inline-time .cur {
  color: var(--text-primary);
  font-weight: 700;
}
.transport-icon-btn {
  position: relative;
  width: 28px;
  height: 28px;
  display: inline-flex;
  align-items: center;
  justify-content: center;
  color: #777788;
  transition: color 0.15s ease, transform 0.12s ease;
  flex-shrink: 0;
}
.transport-icon-btn:hover {
  color: #ffffff;
}
.transport-icon-btn.active {
  color: var(--accent);
}
.repeat-one-badge {
  position: absolute;
  top: -1px;
  right: -2px;
  font-size: 8px;
  font-weight: 900;
  font-variant-numeric: tabular-nums;
  line-height: 1;
  padding: 1.5px 3.5px;
  border-radius: 999px;
  background: var(--accent);
  color: #09090b;
}
.circle-play-btn {
  width: 34px;
  height: 34px;
  border-radius: 999px;
  background: #ffffff;
  color: #09090b;
  display: inline-flex;
  align-items: center;
  justify-content: center;
  box-shadow: 0 4px 14px rgba(0, 0, 0, 0.45);
  transition: transform 0.12s ease, opacity 0.12s ease;
}
.circle-play-btn:hover {
  transform: scale(1.07);
  opacity: 0.94;
}

/* Custom Layered Accent Seekbar & Volume Bar */
.seek-row {
  width: 100%;
  display: flex;
  align-items: center;
  gap: 10px;
}
.time-label {
  font-size: 11px;
  font-variant-numeric: tabular-nums;
  color: var(--text-muted);
  min-width: 36px;
}
.time-label.current {
  color: var(--text-primary);
  font-weight: 700;
  font-size: 11.5px;
  text-align: right;
}
.range-layer {
  position: relative;
  flex: 1;
  height: 16px;
  display: flex;
  align-items: center;
  cursor: pointer;
}
.range-track {
  position: absolute;
  width: 100%;
  height: 4px;
  border-radius: 999px;
  background: #1f1f28;
  overflow: hidden;
  transition: height 0.12s ease;
}
.app-shell.light-mode .range-track {
  background: #cbd5e1;
}
.range-layer:hover .range-track {
  height: 6px;
}
.range-fill {
  height: 100%;
  border-radius: 999px;
  background: var(--accent);
}
.range-thumb {
  position: absolute;
  width: 11px;
  height: 11px;
  border-radius: 999px;
  background: var(--accent);
  border: 2px solid #fff;
  transform: translateX(-50%);
  opacity: 0;
  pointer-events: none;
  transition: opacity 0.12s ease;
  box-shadow: 0 0 8px var(--accent);
}
.range-layer:hover .range-thumb {
  opacity: 1;
}
.range-input-overlay {
  position: absolute;
  inset: 0;
  width: 100%;
  height: 100%;
  opacity: 0;
  cursor: pointer;
}

.player-right {
  display: flex;
  align-items: center;
  justify-content: flex-end;
  gap: 6px;
}

/* ─── Standalone Mini Player Mode ────────────────────────────────── */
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
  font-variant-numeric: tabular-nums;
  color: var(--text-secondary);
}
.mini-mid {
  display: flex;
  align-items: center;
  gap: 10px;
}

/* Hidden playback containers for YouTube IFrame & SoundCloud Widget */
/* ─── Unified Draggable YouTube MV PiP Card (App.tsx parity) ────── */
#spytify-media-dock {
  position: fixed;
  left: -9999px;
  top: -9999px;
  width: 2px;
  height: 2px;
  opacity: 0.001;
  pointer-events: none;
}
#spytify-media-dock.mv-visible {
  left: auto;
  top: auto;
  right: 20px;
  bottom: 92px;
  width: 360px;
  height: 202px;
  opacity: 1;
  pointer-events: auto;
  z-index: 85;
  border-radius: 16px;
  overflow: hidden;
  border: 1px solid rgba(255, 255, 255, 0.2);
  box-shadow: 0 20px 50px rgba(0, 0, 0, 0.95), 0 0 0 1px rgba(255, 255, 255, 0.08);
  background: #000000;
  transition: left 0.24s ease, top 0.24s ease, right 0.24s ease, bottom 0.24s ease;
}
#spytify-media-dock.mv-visible.mv-dragging {
  transition: none !important;
}
#spytify-yt-stage {
  position: absolute;
  inset: 0;
  width: 100%;
  height: 100%;
  background: #000000;
}
#spytify-media-dock.mv-visible #spytify-yt-host,
#spytify-media-dock.mv-visible #spytify-yt-stage iframe {
  width: 100% !important;
  height: 100% !important;
  border: 0;
}
#spytify-media-dock.mv-dragging iframe {
  pointer-events: none !important;
}
#spytify-mv-header {
  display: none;
}
#spytify-media-dock.mv-visible #spytify-mv-header {
  position: absolute;
  top: 0;
  left: 0;
  right: 0;
  z-index: 10;
  padding: 6px 10px;
  background: rgba(0, 0, 0, 0.85);
  backdrop-filter: blur(10px);
  border-bottom: 1px solid rgba(255, 255, 255, 0.1);
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 8px;
  cursor: grab;
  user-select: none;
}
#spytify-media-dock.mv-dragging #spytify-mv-header {
  cursor: grabbing;
}
.mv-header-left {
  display: flex;
  align-items: center;
  gap: 6px;
  min-width: 0;
  flex: 1;
}
.mv-live-dot {
  width: 7px;
  height: 7px;
  border-radius: 50%;
  background: #f43f5e;
  flex-shrink: 0;
}
.mv-header-title {
  font-size: 11px;
  font-weight: 600;
  color: #ffffff;
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
}
.mv-header-right {
  display: flex;
  align-items: center;
  gap: 6px;
  flex-shrink: 0;
}
.mv-corner-grid {
  display: grid;
  grid-template-columns: repeat(2, 8px);
  gap: 3px;
  padding: 4px;
  border-radius: 6px;
  background: rgba(255, 255, 255, 0.08);
  border: 1px solid rgba(255, 255, 255, 0.1);
}
.mv-corner-sq {
  width: 8px;
  height: 8px;
  padding: 0;
  border-radius: 2px;
  background: rgba(255, 255, 255, 0.22);
  border: none;
  cursor: pointer;
  transition: background 0.12s ease;
}
.mv-corner-sq:hover {
  background: rgba(255, 255, 255, 0.55);
}
.mv-corner-sq.active {
  background: #ffffff;
}
#spytify-mv-close {
  width: 22px;
  height: 22px;
  border-radius: 6px;
  display: inline-flex;
  align-items: center;
  justify-content: center;
  color: #a1a1aa;
  background: transparent;
  border: none;
  cursor: pointer;
  transition: background 0.12s ease, color 0.12s ease;
}
#spytify-mv-close:hover {
  background: rgba(255, 255, 255, 0.14);
  color: #ffffff;
}

/* ─── Animated Equalizer Bars (Active Row & PlayerBar Visualizer) ─ */
@keyframes spytify-eq-bar {
  0%, 100% { height: 28%; }
  50% { height: 95%; }
}
.eq-bars {
  width: 18px;
  height: 14px;
  display: inline-flex;
  align-items: flex-end;
  justify-content: center;
  gap: 2px;
}
.eq-bars span {
  width: 3px;
  border-radius: 2px;
  background: var(--accent);
  animation: spytify-eq-bar 0.72s ease-in-out infinite;
}
.eq-bars span:nth-child(2) { animation-delay: 0.18s; animation-duration: 0.56s; }
.eq-bars span:nth-child(3) { animation-delay: 0.34s; animation-duration: 0.68s; }

/* ─── Full Equalizer & Audio FX Modal ───────────────────────────── */
.eq-modal-backdrop {
  position: fixed;
  inset: 0;
  background: rgba(0, 0, 0, 0.72);
  backdrop-filter: blur(8px);
  z-index: 150;
  display: flex;
  align-items: center;
  justify-content: center;
  padding: 20px;
}
.eq-modal {
  width: 520px;
  max-width: 96vw;
  border-radius: 20px;
  background: #0d0d14;
  border: 1px solid rgba(255, 255, 255, 0.14);
  box-shadow: 0 28px 80px rgba(0, 0, 0, 0.88);
  padding: 20px 22px;
  display: flex;
  flex-direction: column;
  gap: 16px;
}
.eq-modal-studio {
  width: 960px;
  max-width: 96vw;
  max-height: 90vh;
  border-radius: 18px;
  background: #0b0b0f;
  border: 1px solid rgba(255, 255, 255, 0.08);
  box-shadow: 0 30px 90px rgba(0, 0, 0, 0.9);
  display: flex;
  flex-direction: column;
  overflow: hidden;
}
.app-shell.light-mode .eq-modal-studio {
  background: #ffffff;
  border-color: #cbd5e1;
}
.eq-studio-head {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 12px;
  padding: 12px 18px;
  border-bottom: 1px solid rgba(255, 255, 255, 0.07);
  background: #0e0e13;
  flex-shrink: 0;
}
.app-shell.light-mode .eq-studio-head {
  background: #f8fafc;
  border-color: #e2e8f0;
}
.eq-studio-body {
  padding: 16px 18px;
  display: grid;
  grid-template-columns: 5fr 7fr;
  gap: 16px;
  overflow-y: auto;
  flex: 1;
  min-height: 0;
}
@media (max-width: 820px) {
  .eq-studio-body {
    grid-template-columns: 1fr;
  }
}
.eq-studio-col {
  display: flex;
  flex-direction: column;
  gap: 12px;
  min-width: 0;
}
.eq-surface-card {
  padding: 12px;
  border-radius: 12px;
  border: 1px solid rgba(255, 255, 255, 0.07);
  background: rgba(255, 255, 255, 0.025);
  display: flex;
  flex-direction: column;
  gap: 9px;
}
.eq-presets-scroll {
  display: flex;
  align-items: center;
  gap: 6px;
  overflow-x: auto;
  padding: 2px 0;
}
.eq-seg-btn {
  padding: 5px 10px;
  border-radius: 8px;
  font-size: 11px;
  font-weight: 500;
  white-space: nowrap;
  flex-shrink: 0;
  background: rgba(255, 255, 255, 0.05);
  color: #a1a1aa;
  transition: all 0.14s ease;
}
.eq-seg-btn:hover {
  background: rgba(255, 255, 255, 0.1);
  color: #ffffff;
}
.eq-seg-btn.active {
  background: #ffffff;
  color: #09090b;
  font-weight: 700;
}
.eq-curve-box {
  position: relative;
  border-radius: 12px;
  border: 1px solid rgba(255, 255, 255, 0.07);
  background: #08080b;
  padding: 8px 10px;
}
.eq-10band-panel {
  flex: 1;
  border-radius: 12px;
  border: 1px solid rgba(255, 255, 255, 0.07);
  background: #0e0e14;
  padding: 14px 12px;
  display: grid;
  grid-template-columns: repeat(10, minmax(0, 1fr));
  gap: 6px;
  align-items: center;
}
.eq-fader-col {
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 8px;
  user-select: none;
}
.eq-fader-stage {
  position: relative;
  width: 24px;
  height: 172px;
  display: flex;
  align-items: center;
  justify-content: center;
}
.eq-fader-rail {
  position: absolute;
  width: 4px;
  height: 100%;
  border-radius: 999px;
  background: rgba(255, 255, 255, 0.09);
  pointer-events: none;
}
.eq-fader-fill {
  position: absolute;
  left: 0;
  right: 0;
  border-radius: 999px;
  background: var(--accent);
}
.eq-fader-zero-tick {
  position: absolute;
  left: 5px;
  right: 5px;
  top: 50%;
  height: 1px;
  background: rgba(255, 255, 255, 0.18);
  pointer-events: none;
}
.eq-fader-thumb {
  position: absolute;
  left: 50%;
  transform: translate(-50%, -50%);
  width: 14px;
  height: 14px;
  border-radius: 50%;
  background: #ffffff;
  border: 2px solid var(--accent);
  box-shadow: 0 2px 8px rgba(0, 0, 0, 0.6);
  pointer-events: none;
}
.eq-fader-input {
  writing-mode: vertical-lr;
  direction: rtl;
  width: 24px;
  height: 172px;
  opacity: 0;
  cursor: ns-resize;
  z-index: 2;
}
.app-shell.light-mode .eq-modal {
  background: #ffffff;
  border-color: #cbd5e1;
}
.eq-band-grid {
  display: grid;
  grid-template-columns: repeat(5, 1fr);
  gap: 10px;
  padding: 14px;
  border-radius: 14px;
  background: rgba(255, 255, 255, 0.03);
  border: 1px solid var(--border-subtle);
}
.eq-band-col {
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 8px;
}
.eq-slider-track {
  width: 100%;
  accent-color: var(--accent);
  cursor: pointer;
}
.eq-fx-row {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 10px;
  flex-wrap: wrap;
  padding-top: 6px;
  border-top: 1px solid var(--border-subtle);
}

/* ─── TrackTable Toolbar & Column Header ─────────────────────────── */
.track-toolbar {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 10px;
  margin-bottom: 12px;
  flex-wrap: wrap;
}
.track-table-head {
  width: 100%;
  display: grid;
  grid-template-columns: 40px minmax(0, 1.35fr) minmax(0, 1fr) 92px 128px;
  align-items: center;
  gap: 10px;
  padding: 8px 12px;
  border-bottom: 1px solid #141418;
  position: sticky;
  top: 0;
  background: rgba(6, 6, 8, 0.92);
  backdrop-filter: blur(8px);
  z-index: 10;
  font-size: 10px;
  font-weight: 700;
  font-variant-numeric: tabular-nums;
  letter-spacing: 0.08em;
  color: #666677;
  text-transform: uppercase;
}
.app-shell.light-mode .track-table-head {
  background: rgba(248, 250, 252, 0.94);
  border-bottom-color: #e2e8f0;
}

/* ─── 4-Column Discord-Style Spy Jam ────────────────────────────── */
.spyjam-server-strip {
  width: 64px;
  min-width: 64px;
  background: #050508;
  border-right: 1px solid rgba(255, 255, 255, 0.08);
  padding: 12px 0;
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 8px;
  overflow-y: auto;
}
.srv-pill-wrap {
  position: relative;
  width: 100%;
  display: flex;
  align-items: center;
  justify-content: center;
}
.srv-pill-indicator {
  position: absolute;
  left: 0;
  width: 4px;
  height: 18px;
  border-radius: 0 4px 4px 0;
  background: #ffffff;
  transition: height 0.15s ease, background 0.15s ease;
}
.srv-pill-wrap.active .srv-pill-indicator {
  height: 32px;
  background: var(--accent);
}
.srv-icon-btn {
  width: 42px;
  height: 42px;
  border-radius: 50%;
  background: #14141c;
  border: 1px solid rgba(255, 255, 255, 0.1);
  color: #e4e4e7;
  font-size: 12px;
  font-weight: 800;
  display: flex;
  align-items: center;
  justify-content: center;
  transition: border-radius 0.18s ease, background 0.18s ease, border-color 0.18s ease;
}
.srv-icon-btn:hover,
.srv-pill-wrap.active .srv-icon-btn {
  border-radius: 14px;
  border-color: var(--accent);
  background: color-mix(in srgb, var(--accent) 20%, #14141c);
  color: #ffffff;
}
.srv-add-btn {
  width: 42px;
  height: 42px;
  border-radius: 50%;
  background: rgba(52, 211, 153, 0.12);
  border: 1px dashed rgba(52, 211, 153, 0.45);
  color: var(--emerald);
  display: flex;
  align-items: center;
  justify-content: center;
  transition: all 0.18s ease;
}
.srv-add-btn:hover {
  border-radius: 14px;
  background: rgba(52, 211, 153, 0.24);
}
.spyjam-channel-col {
  width: 232px;
  min-width: 232px;
  background: #09090e;
  border-right: 1px solid rgba(255, 255, 255, 0.08);
  display: flex;
  flex-direction: column;
  min-height: 0;
}
.spyjam-srv-header {
  height: 46px;
  min-height: 46px;
  padding: 0 14px;
  border-bottom: 1px solid var(--border);
  display: flex;
  align-items: center;
  justify-content: space-between;
  font-size: 13px;
  font-weight: 700;
}
.spyjam-user-footer {
  padding: 9px 10px;
  border-top: 1px solid var(--border);
  background: #08080d;
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 8px;
}

/* ─── Profile Preset Avatars & Search Suggest Chips ─────────────── */
.avatar-preset-grid {
  display: grid;
  grid-template-columns: repeat(6, 46px);
  gap: 10px;
}
.avatar-preset-btn {
  width: 46px;
  height: 46px;
  border-radius: 14px;
  overflow: hidden;
  border: 2px solid rgba(255, 255, 255, 0.1);
  background: #12121a;
  padding: 2px;
  transition: transform 0.15s ease, border-color 0.15s ease;
}
.avatar-preset-btn:hover {
  transform: scale(1.06);
}
.avatar-preset-btn.active {
  border-color: var(--accent);
  box-shadow: 0 0 14px color-mix(in srgb, var(--accent) 45%, transparent);
}
.avatar-preset-btn img {
  width: 100%;
  height: 100%;
  border-radius: 10px;
  object-fit: cover;
}
.search-suggest-section {
  margin-top: 8px;
  padding: 16px;
  border-radius: 16px;
  background: var(--bg-card);
  border: 1px solid var(--border-subtle);
  display: flex;
  flex-direction: column;
  gap: 14px;
}
.search-chip {
  display: inline-flex;
  align-items: center;
  gap: 6px;
  padding: 6px 12px;
  border-radius: 999px;
  background: rgba(255, 255, 255, 0.06);
  border: 1px solid rgba(255, 255, 255, 0.1);
  font-size: 12px;
  font-weight: 500;
  color: var(--text-secondary);
  transition: all 0.15s ease;
}
.search-chip:hover {
  border-color: var(--accent);
  color: var(--text-primary);
  background: color-mix(in srgb, var(--accent) 14%, transparent);
}

/* ─── 4-Corner MV PiP Positioning ───────────────────────────────── */
#spytify-media-dock.mv-visible.mv-pos-br { right: 20px; bottom: 92px; left: auto; top: auto; }
#spytify-media-dock.mv-visible.mv-pos-bl { left: 20px; bottom: 92px; right: auto; top: auto; }
#spytify-media-dock.mv-visible.mv-pos-tr { right: 20px; top: 60px; left: auto; bottom: auto; }
#spytify-media-dock.mv-visible.mv-pos-tl { left: 20px; top: 60px; right: auto; bottom: auto; }

.google-oauth-btn {
  width: 100%;
  display: flex;
  align-items: center;
  justify-content: center;
  gap: 10px;
  padding: 9px 14px;
  border-radius: 11px;
  background: #ffffff;
  color: #18181b;
  font-size: 12.5px;
  font-weight: 700;
  border: 1px solid rgba(255, 255, 255, 0.15);
  cursor: pointer;
  transition: opacity 0.15s ease, transform 0.12s ease;
}
.google-oauth-btn:hover:not(:disabled) {
  opacity: 0.94;
}
.google-oauth-btn:disabled {
  opacity: 0.6;
  cursor: not-allowed;
}
.auth-divider-row {
  display: flex;
  align-items: center;
  gap: 10px;
  font-size: 11px;
  color: var(--text-muted);
}
.auth-divider-row::before,
.auth-divider-row::after {
  content: "";
  flex: 1;
  height: 1px;
  background: rgba(255, 255, 255, 0.09);
}

/* ─── Fullscreen Karaoke Studio Overlay ─────────────────────────── */
.karaoke-overlay {
  position: fixed;
  inset: 0;
  z-index: 140;
  background: #06060a;
  display: flex;
  flex-direction: column;
  overflow: hidden;
  color: #ffffff;
}
.karaoke-bg {
  position: absolute;
  inset: 0;
  width: 100%;
  height: 100%;
  object-fit: cover;
  filter: blur(42px) saturate(1.3);
  opacity: 0.28;
  transform: scale(1.12);
  pointer-events: none;
}
.karaoke-scrim {
  position: absolute;
  inset: 0;
  background: radial-gradient(circle at 50% 35%, rgba(12, 12, 20, 0.45), rgba(4, 4, 8, 0.94));
  pointer-events: none;
}
.karaoke-head {
  position: relative;
  z-index: 2;
  padding: 16px 26px;
  border-bottom: 1px solid rgba(255, 255, 255, 0.08);
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 14px;
}
.karaoke-body {
  position: relative;
  z-index: 2;
  flex: 1;
  overflow-y: auto;
  padding: 36px 28px 48px;
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 10px;
}
.karaoke-line {
  max-width: 820px;
  width: 100%;
  font-size: 20px;
  line-height: 1.45;
  font-weight: 600;
  text-align: center;
  color: rgba(255, 255, 255, 0.42);
  padding: 9px 18px;
  border-radius: 14px;
  transition: all 0.22s ease;
}
.karaoke-line:hover {
  color: rgba(255, 255, 255, 0.78);
  background: rgba(255, 255, 255, 0.05);
}
.karaoke-line.active {
  font-size: 28px;
  font-weight: 800;
  color: #ffffff;
  text-shadow: 0 0 28px color-mix(in srgb, var(--accent) 65%, transparent);
  background: color-mix(in srgb, var(--accent) 16%, transparent);
}
.karaoke-footer {
  position: relative;
  z-index: 2;
  padding: 14px 26px;
  border-top: 1px solid rgba(255, 255, 255, 0.08);
  background: rgba(8, 8, 12, 0.78);
  backdrop-filter: blur(12px);
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 16px;
}

/* ─── Album Cards Grid & Detail Banner ──────────────────────────── */
.album-grid {
  display: grid;
  grid-template-columns: repeat(auto-fill, minmax(185px, 1fr));
  gap: 14px;
}
.album-card {
  border-radius: 16px;
  background: var(--bg-card);
  border: 1px solid var(--border-subtle);
  padding: 12px;
  display: flex;
  flex-direction: column;
  gap: 10px;
  cursor: pointer;
  transition: transform 0.16s ease, border-color 0.16s ease, background 0.16s ease;
}
.album-card:hover {
  transform: translateY(-2px);
  border-color: rgba(255, 255, 255, 0.2);
  background: var(--bg-hover);
}
.album-card-art {
  position: relative;
  width: 100%;
  aspect-ratio: 1 / 1;
  border-radius: 12px;
  overflow: hidden;
  background: #14141d;
  border: 1px solid var(--border-subtle);
  display: flex;
  align-items: center;
  justify-content: center;
}
.album-card-art img {
  width: 100%;
  height: 100%;
  object-fit: cover;
}
.album-card:hover .card-play-fab {
  opacity: 1;
  transform: translateY(0);
}
.album-detail-banner {
  border-radius: 18px;
  background: linear-gradient(135deg, rgba(255, 255, 255, 0.06), rgba(255, 255, 255, 0.02));
  border: 1px solid var(--border-subtle);
  padding: 18px 20px;
  display: flex;
  align-items: center;
  gap: 18px;
  margin-bottom: 16px;
  flex-wrap: wrap;
}
.album-empty-card {
  text-align: center;
  padding: 56px 28px;
  border-radius: 18px;
  background: #08080a;
  border: 1px solid #161620;
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 10px;
}
.album-empty-icon {
  width: 56px;
  height: 56px;
  border-radius: 16px;
  background: #14141c;
  border: 1px solid #22222c;
  display: flex;
  align-items: center;
  justify-content: center;
  color: var(--accent);
  margin-bottom: 4px;
}
.album-card-del {
  position: absolute;
  top: 8px;
  right: 8px;
  width: 28px;
  height: 28px;
  border-radius: 999px;
  background: rgba(0, 0, 0, 0.78);
  border: 1px solid rgba(255, 255, 255, 0.14);
  color: #d4d4d8;
  display: flex;
  align-items: center;
  justify-content: center;
  opacity: 0;
  transition: all 0.15s ease;
  z-index: 4;
}
.album-card:hover .album-card-del {
  opacity: 1;
}
.album-card-del:hover {
  background: #ef4444;
  border-color: #f87171;
  color: #ffffff;
}

/* ─── Stream Discovery Banners (YouTube / SoundCloud / Audius) ──── */
.stream-banner-card {
  margin-bottom: 18px;
  padding: 20px 22px;
  border-radius: 16px;
  background: rgba(24, 24, 27, 0.45);
  border: 1px solid rgba(255, 255, 255, 0.1);
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 16px;
  flex-wrap: wrap;
}
.stream-banner-tag {
  display: inline-flex;
  align-items: center;
  gap: 6px;
  font-size: 10px;
  font-weight: 700;
  font-variant-numeric: tabular-nums;
  letter-spacing: 0.1em;
  text-transform: uppercase;
}
.stream-find-btn {
  display: inline-flex;
  align-items: center;
  gap: 6px;
  padding: 8px 16px;
  border-radius: 8px;
  background: #ffffff;
  color: #09090b;
  font-size: 12px;
  font-weight: 600;
  transition: background 0.15s ease;
}
.stream-find-btn:hover {
  background: #e4e4e7;
}
.stream-quick-chip {
  display: inline-flex;
  align-items: center;
  gap: 6px;
  padding: 5px 12px;
  border-radius: 6px;
  background: #0a0a0a;
  border: 1px solid #1c1c1c;
  font-size: 12px;
  color: #888899;
  transition: all 0.14s ease;
}
.stream-quick-chip:hover {
  background: #141418;
  color: #ffffff;
  border-color: #2c2c34;
}

/* ─── Shared Modals (AddToAlbum, ArtistMix, WhatsNew) ────────────── */
.modal-card-sm {
  width: 420px;
  max-width: 95vw;
  max-height: 82vh;
  overflow-y: auto;
}
.modal-card-lg {
  width: 600px;
  max-width: 95vw;
  max-height: 84vh;
  display: flex;
  flex-direction: column;
}
.modal-list-row {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 10px;
  padding: 9px 12px;
  border-radius: 12px;
  background: rgba(255, 255, 255, 0.04);
  border: 1px solid rgba(255, 255, 255, 0.08);
  transition: background 0.14s ease, border-color 0.14s ease;
}
.modal-list-row:hover {
  background: rgba(255, 255, 255, 0.08);
  border-color: var(--accent);
}
.whatsnew-item {
  padding: 12px 14px;
  border-radius: 14px;
  background: rgba(255, 255, 255, 0.04);
  border: 1px solid var(--border-subtle);
  display: flex;
  flex-direction: column;
  gap: 5px;
}

/* ─── Discord-Style 2-Pane Settings (ProfileView.tsx exact) ─────── */
.settings-shell {
  display: flex;
  width: 100%;
  height: 100%;
  overflow: hidden;
  background: #09090b;
}
.app-shell.light-mode .settings-shell {
  background: #f8fafc;
}
.settings-sidebar {
  width: 236px;
  min-width: 236px;
  height: 100%;
  background: #0b0b0f;
  border-right: 1px solid rgba(255, 255, 255, 0.06);
  display: flex;
  flex-direction: column;
}
.app-shell.light-mode .settings-sidebar {
  background: #f1f5f9;
  border-right-color: #e2e8f0;
}
.settings-sidebar-scroll {
  flex: 1;
  overflow-y: auto;
  padding: 14px 12px;
  display: flex;
  flex-direction: column;
  gap: 14px;
}
.settings-profile-mini {
  width: 100%;
  display: flex;
  align-items: center;
  gap: 10px;
  padding: 8px;
  border-radius: 10px;
  text-align: left;
  transition: background 0.14s ease;
}
.settings-profile-mini:hover {
  background: rgba(255, 255, 255, 0.05);
}
.settings-search-box {
  position: relative;
  display: flex;
  align-items: center;
}
.settings-search-input {
  width: 100%;
  height: 32px;
  padding: 0 28px 0 30px;
  border-radius: 8px;
  background: #111115;
  border: 1px solid rgba(255, 255, 255, 0.08);
  font-size: 12px;
  color: var(--text-primary);
}
.settings-search-input:focus {
  border-color: rgba(255, 255, 255, 0.25);
}
.app-shell.light-mode .settings-search-input {
  background: #ffffff;
  border-color: #cbd5e1;
}
.settings-nav-group-label {
  font-size: 10px;
  font-weight: 700;
  text-transform: uppercase;
  letter-spacing: 0.08em;
  color: #71717a;
  padding: 0 10px;
  margin-bottom: 5px;
}
.settings-nav-item {
  position: relative;
  width: 100%;
  padding: 7px 10px;
  border-radius: 8px;
  font-size: 12px;
  font-weight: 500;
  color: #a1a1aa;
  display: flex;
  align-items: center;
  gap: 9px;
  text-align: left;
  transition: background 0.12s ease, color 0.12s ease;
}
.settings-nav-item:hover {
  background: rgba(255, 255, 255, 0.04);
  color: #f4f4f5;
}
.settings-nav-item.active {
  background: rgba(255, 255, 255, 0.08);
  color: #ffffff;
  font-weight: 600;
}
.settings-nav-item.active::before {
  content: "";
  position: absolute;
  left: 0;
  top: 6px;
  bottom: 6px;
  width: 3px;
  border-radius: 999px;
  background: var(--accent);
}
.app-shell.light-mode .settings-nav-item {
  color: #475569;
}
.app-shell.light-mode .settings-nav-item:hover {
  background: rgba(15, 23, 42, 0.05);
  color: #0f172a;
}
.app-shell.light-mode .settings-nav-item.active {
  background: rgba(15, 23, 42, 0.09);
  color: #0f172a;
}
.settings-sidebar-footer {
  padding: 12px;
  border-top: 1px solid rgba(255, 255, 255, 0.06);
}
.app-shell.light-mode .settings-sidebar-footer {
  border-top-color: #e2e8f0;
}
.settings-content {
  flex: 1;
  min-width: 0;
  height: 100%;
  overflow-y: auto;
  scroll-behavior: smooth;
  padding: 28px 32px 64px;
}
.settings-container {
  width: 100%;
  max-width: 740px;
  margin: 0 auto;
  display: flex;
  flex-direction: column;
  gap: 32px;
}
.settings-section {
  display: flex;
  flex-direction: column;
  gap: 12px;
  scroll-margin-top: 20px;
}
.srv-preview-card {
  padding: 14px;
  border-radius: 12px;
  background: rgba(255, 255, 255, 0.03);
  border: 1px solid rgba(255, 255, 255, 0.08);
  display: flex;
  align-items: center;
  gap: 12px;
}
.settings-section-title {
  font-size: 18px;
  font-weight: 700;
  letter-spacing: -0.02em;
  color: var(--text-primary);
}
.settings-section-sub {
  font-size: 12px;
  color: #a1a1aa;
  margin-top: 3px;
}
.settings-panel {
  border-radius: 12px;
  background: #111115;
  border: 1px solid rgba(255, 255, 255, 0.08);
  overflow: hidden;
}
.app-shell.light-mode .settings-panel {
  background: #ffffff;
  border-color: #e2e8f0;
}
.settings-row {
  padding: 14px 16px;
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 16px;
}
.settings-row + .settings-row {
  border-top: 1px solid rgba(255, 255, 255, 0.06);
}
.app-shell.light-mode .settings-row + .settings-row {
  border-top-color: #e2e8f0;
}
.settings-btn-sec {
  padding: 6px 12px;
  border-radius: 8px;
  font-size: 12px;
  font-weight: 500;
  background: rgba(255, 255, 255, 0.05);
  border: 1px solid rgba(255, 255, 255, 0.08);
  color: #e4e4e7;
  display: inline-flex;
  align-items: center;
  gap: 6px;
  transition: background 0.14s ease, color 0.14s ease;
  flex-shrink: 0;
}
.settings-btn-sec:hover {
  background: rgba(255, 255, 255, 0.1);
  color: #ffffff;
}
.app-shell.light-mode .settings-btn-sec {
  background: #f1f5f9;
  border-color: #cbd5e1;
  color: #0f172a;
}
.settings-avatar-grid {
  display: grid;
  grid-template-columns: repeat(6, minmax(0, 1fr));
  gap: 10px;
}
.settings-avatar-card {
  padding: 8px 6px;
  border-radius: 12px;
  background: rgba(255, 255, 255, 0.02);
  border: 1px solid rgba(255, 255, 255, 0.06);
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 6px;
  transition: all 0.14s ease;
  min-width: 0;
}
.settings-avatar-card:hover {
  background: rgba(255, 255, 255, 0.05);
  border-color: rgba(255, 255, 255, 0.16);
}
.settings-avatar-card.active {
  background: rgba(255, 255, 255, 0.08);
  border-color: rgba(255, 255, 255, 0.42);
}
.settings-avatar-card img {
  width: 42px;
  height: 42px;
  border-radius: 9px;
  object-fit: cover;
  border: 1px solid rgba(255, 255, 255, 0.1);
}
.settings-avatar-card span {
  font-size: 10px;
  color: #a1a1aa;
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
  width: 100%;
  text-align: center;
}
.settings-mode-grid {
  display: grid;
  grid-template-columns: repeat(2, minmax(0, 1fr));
  gap: 12px;
}
.settings-mode-card {
  padding: 14px;
  border-radius: 12px;
  border: 1px solid rgba(255, 255, 255, 0.08);
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 12px;
  text-align: left;
}
.settings-theme-grid {
  display: grid;
  grid-template-columns: repeat(4, minmax(0, 1fr));
  gap: 10px;
}
.settings-theme-card {
  padding: 10px;
  border-radius: 12px;
  background: rgba(255, 255, 255, 0.02);
  border: 1px solid rgba(255, 255, 255, 0.06);
  display: flex;
  align-items: center;
  gap: 9px;
  text-align: left;
  min-width: 0;
}
.settings-theme-card.active {
  background: rgba(255, 255, 255, 0.08);
  border-color: rgba(255, 255, 255, 0.38);
}
.settings-stat-grid {
  display: grid;
  grid-template-columns: repeat(3, minmax(0, 1fr));
  gap: 12px;
}
.settings-lang-grid {
  display: grid;
  grid-template-columns: repeat(2, minmax(0, 1fr));
  gap: 10px;
}

/* ─── Spy Jam Friends/DMs + Server Parity ───────────────────────── */
.srv-divider {
  width: 32px;
  height: 1px;
  background: rgba(255, 255, 255, 0.1);
  margin: 2px 0;
}
.spyjam-friends-nav-btn {
  width: 100%;
  padding: 8px 10px;
  border-radius: 8px;
  font-size: 12px;
  font-weight: 500;
  color: #a1a1aa;
  display: flex;
  align-items: center;
  justify-content: space-between;
  transition: background 0.12s ease, color 0.12s ease;
}
.spyjam-friends-nav-btn:hover {
  background: rgba(255, 255, 255, 0.05);
  color: #f4f4f5;
}
.spyjam-friends-nav-btn.active {
  background: rgba(255, 255, 255, 0.09);
  color: #ffffff;
  font-weight: 600;
}
.spyjam-dm-item {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 8px;
  padding: 7px 8px;
  border-radius: 10px;
  border: 1px solid transparent;
  cursor: pointer;
  transition: background 0.12s ease, border-color 0.12s ease;
}
.spyjam-dm-item:hover {
  background: rgba(255, 255, 255, 0.05);
}
.spyjam-dm-item.active {
  background: #161624;
  border-color: rgba(255, 255, 255, 0.14);
  color: #ffffff;
}
.spyjam-avatar-wrap {
  position: relative;
  width: 32px;
  height: 32px;
  border-radius: 9px;
  background: #1c1c28;
  overflow: visible;
  flex-shrink: 0;
  display: flex;
  align-items: center;
  justify-content: center;
  font-size: 11px;
  font-weight: 700;
  color: #ffffff;
}
.spyjam-avatar-wrap img {
  width: 100%;
  height: 100%;
  border-radius: 9px;
  object-fit: cover;
}
.spyjam-status-dot {
  position: absolute;
  right: -2px;
  bottom: -2px;
  width: 10px;
  height: 10px;
  border-radius: 999px;
  border: 2px solid #09090e;
  background: #71717a;
}
.spyjam-status-dot.online {
  background: #34d399;
}
.spyjam-dm-header {
  height: 54px;
  padding: 0 16px;
  border-bottom: 1px solid rgba(255, 255, 255, 0.07);
  background: #0b0b12;
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 12px;
  flex-shrink: 0;
}
.spyjam-call-btn {
  padding: 6px 12px;
  border-radius: 8px;
  background: #ffffff;
  color: #09090b;
  font-size: 12px;
  font-weight: 600;
  display: inline-flex;
  align-items: center;
  gap: 6px;
  transition: background 0.14s ease;
}
.spyjam-call-btn:hover {
  background: #e4e4e7;
}
.spyjam-call-btn.danger {
  background: #dc2626;
  color: #ffffff;
}
.spyjam-listen-btn {
  padding: 6px 11px;
  border-radius: 8px;
  background: rgba(255, 255, 255, 0.08);
  color: #f4f4f5;
  font-size: 12px;
  font-weight: 500;
  transition: background 0.14s ease;
}
.spyjam-listen-btn:hover {
  background: rgba(255, 255, 255, 0.14);
}
.spyjam-msg-row {
  display: flex;
  align-items: flex-start;
  gap: 10px;
  padding: 4px 6px;
  border-radius: 8px;
}
.spyjam-msg-row:hover {
  background: rgba(255, 255, 255, 0.02);
}
.spyjam-input-pill {
  flex: 1;
  display: flex;
  align-items: center;
  gap: 8px;
  padding: 4px 8px 4px 14px;
  border-radius: 12px;
  background: #14141d;
  border: 1px solid rgba(255, 255, 255, 0.08);
}
.spyjam-input-pill input {
  flex: 1;
  height: 32px;
  background: transparent;
  border: none;
  color: #ffffff;
  font-size: 12.5px;
}
.spyjam-friend-card {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 12px;
  padding: 10px 14px;
  border-radius: 12px;
  background: rgba(255, 255, 255, 0.03);
  border: 1px solid rgba(255, 255, 255, 0.07);
  transition: background 0.14s ease, border-color 0.14s ease;
}
.spyjam-friend-card:hover {
  background: rgba(255, 255, 255, 0.06);
  border-color: rgba(255, 255, 255, 0.14);
}
.srv-header-actions {
  display: flex;
  align-items: center;
  gap: 4px;
}
.voice-peer-row {
  display: flex;
  align-items: center;
  gap: 7px;
  padding: 4px 10px 4px 26px;
  border-radius: 7px;
  font-size: 11.5px;
  color: var(--text-secondary);
}
.voice-peer-dot {
  width: 7px;
  height: 7px;
  border-radius: 50%;
  background: var(--text-muted);
  flex-shrink: 0;
  transition: box-shadow 0.16s ease, background 0.16s ease;
}
.voice-peer-row.voice-speaking .voice-peer-dot {
  background: #10b981;
  box-shadow: 0 0 0 3px rgba(16, 185, 129, 0.32);
}
.voice-peer-row.voice-speaking {
  color: #ffffff;
  font-weight: 600;
}
.dm-unread-dot {
  width: 7px;
  height: 7px;
  border-radius: 50%;
  background: var(--accent);
  flex-shrink: 0;
}
.spyjam-invite-card {
  margin-top: 6px;
  padding: 12px 14px;
  border-radius: 12px;
  background: linear-gradient(135deg, rgba(16, 185, 129, 0.10), rgba(18, 18, 26, 0.92));
  border: 1px solid rgba(16, 185, 129, 0.30);
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 12px;
  max-width: 390px;
}
.spyjam-join-btn {
  padding: 6px 14px;
  border-radius: 8px;
  background: #10b981;
  color: #050507;
  font-size: 12px;
  font-weight: 700;
  flex-shrink: 0;
  transition: opacity 0.14s ease;
}
.spyjam-join-btn:hover {
  opacity: 0.9;
}
.incoming-call-toast {
  position: fixed;
  right: 22px;
  bottom: 94px;
  z-index: 95;
  width: 320px;
  padding: 14px 16px;
  border-radius: 16px;
  background: rgba(14, 14, 20, 0.96);
  border: 1px solid rgba(16, 185, 129, 0.42);
  box-shadow: 0 18px 44px rgba(0, 0, 0, 0.68);
  backdrop-filter: blur(18px);
  display: flex;
  flex-direction: column;
  gap: 12px;
}
.watch-party-bar {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 10px;
  padding: 8px 16px;
  background: linear-gradient(90deg, rgba(255, 42, 85, 0.12), rgba(16, 185, 129, 0.08));
  border-bottom: 1px solid rgba(255, 255, 255, 0.08);
  font-size: 12px;
}
.listen-along-bar {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 10px;
  padding: 6px 14px;
  background: rgba(16, 185, 129, 0.10);
  border-bottom: 1px solid rgba(16, 185, 129, 0.22);
  font-size: 11.5px;
  color: #d1fae5;
}
.add-friend-box {
  padding: 16px;
  border-radius: 14px;
  background: rgba(255, 255, 255, 0.03);
  border: 1px solid rgba(255, 255, 255, 0.08);
  display: flex;
  flex-direction: column;
  gap: 10px;
}
.ch-del-btn {
  opacity: 0;
  width: 22px;
  height: 22px;
  border-radius: 6px;
  display: flex;
  align-items: center;
  justify-content: center;
  color: var(--text-muted);
  transition: opacity 0.12s ease, color 0.12s ease;
}
.nav-item:hover .ch-del-btn {
  opacity: 1;
}
.ch-del-btn:hover {
  color: #fb7185;
}
.auth-tabs {
  display: grid;
  grid-template-columns: 1fr 1fr;
  gap: 6px;
  padding: 4px;
  border-radius: 10px;
  background: rgba(255, 255, 255, 0.04);
  border: 1px solid rgba(255, 255, 255, 0.07);
}
.auth-tab {
  padding: 8px 10px;
  border-radius: 8px;
  font-size: 12.5px;
  font-weight: 600;
  color: var(--text-muted);
  text-align: center;
  transition: background 0.14s ease, color 0.14s ease;
}
.auth-tab.active {
  background: rgba(255, 255, 255, 0.12);
  color: #ffffff;
}
.auth-saved-list {
  display: flex;
  flex-wrap: wrap;
  gap: 6px;
}
.auth-saved-chip {
  display: inline-flex;
  align-items: center;
  gap: 6px;
  padding: 5px 10px;
  border-radius: 999px;
  font-size: 11.5px;
  font-weight: 600;
  background: rgba(255, 255, 255, 0.05);
  border: 1px solid rgba(255, 255, 255, 0.10);
  color: #e4e4e7;
  transition: border-color 0.14s ease, background 0.14s ease;
}
.auth-saved-chip:hover {
  background: rgba(255, 255, 255, 0.10);
  border-color: var(--accent);
}
.remote-status-box {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 12px;
  padding: 12px 14px;
  border-radius: 12px;
  background: rgba(255, 255, 255, 0.03);
  border: 1px solid rgba(255, 255, 255, 0.08);
}
.toggle-switch {
  width: 40px;
  height: 22px;
  border-radius: 999px;
  background: rgba(255, 255, 255, 0.14);
  padding: 2px;
  display: inline-flex;
  align-items: center;
  transition: background 0.16s ease;
  flex-shrink: 0;
}
.toggle-switch.on {
  background: #10b981;
}
.toggle-switch-knob {
  width: 18px;
  height: 18px;
  border-radius: 50%;
  background: #ffffff;
  transition: transform 0.16s ease;
}
.toggle-switch.on .toggle-switch-knob {
  transform: translateX(18px);
}
.titlebar-login-btn {
  display: inline-flex;
  align-items: center;
  gap: 6px;
  height: 28px;
  padding: 0 11px;
  border-radius: 999px;
  background: rgba(255, 255, 255, 0.09);
  border: 1px solid rgba(255, 255, 255, 0.14);
  color: #ffffff;
  font-size: 11.5px;
  font-weight: 600;
  transition: background 0.14s ease;
}
.titlebar-login-btn:hover {
  background: rgba(255, 255, 255, 0.16);
}
.remote-dot-badge {
  position: absolute;
  top: 4px;
  right: 4px;
  width: 7px;
  height: 7px;
  border-radius: 50%;
  background: #10b981;
  border: 1.5px solid #09090b;
}
.queue-smartdj-bar {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 8px;
  padding: 10px 16px;
  border-bottom: 1px solid rgba(255, 255, 255, 0.06);
  background: rgba(255, 255, 255, 0.02);
}
.queue-mode-pill {
  display: inline-flex;
  align-items: center;
  gap: 5px;
  padding: 4px 10px;
  border-radius: 999px;
  font-size: 10.5px;
  font-weight: 800;
  letter-spacing: 0.04em;
  border: 1px solid rgba(255, 255, 255, 0.12);
  background: rgba(255, 255, 255, 0.05);
  color: var(--text-secondary);
  transition: all 0.14s ease;
}
.queue-mode-pill.fresh {
  color: #34d399;
  background: rgba(16, 185, 129, 0.14);
  border-color: rgba(16, 185, 129, 0.35);
}
.queue-mode-pill.mix {
  color: #c084fc;
  background: rgba(168, 85, 247, 0.15);
  border-color: rgba(168, 85, 247, 0.38);
}
.queue-rec-section {
  margin-top: 12px;
  padding-top: 12px;
  border-top: 1px solid rgba(255, 255, 255, 0.08);
  display: flex;
  flex-direction: column;
  gap: 6px;
}
.queue-rec-heading {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 8px;
  font-size: 11px;
  font-weight: 700;
  letter-spacing: 0.04em;
  text-transform: uppercase;
  color: var(--text-muted);
  margin-bottom: 2px;
}
.smartdj-match-pill {
  font-size: 10.5px;
  font-weight: 700;
  padding: 2px 7px;
  border-radius: 999px;
  background: rgba(16, 185, 129, 0.14);
  color: #34d399;
  flex-shrink: 0;
}
.shortcut-grid {
  display: grid;
  grid-template-columns: repeat(auto-fit, minmax(190px, 1fr));
  gap: 8px;
  width: 100%;
}
.shortcut-item {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 8px;
  padding: 8px 10px;
  border-radius: 10px;
  background: rgba(255, 255, 255, 0.03);
  border: 1px solid rgba(255, 255, 255, 0.06);
  font-size: 11.5px;
  color: var(--text-secondary);
}
.shortcut-kbd {
  font-family: ui-monospace, Consolas, monospace;
  font-size: 10.5px;
  font-weight: 700;
  padding: 2px 7px;
  border-radius: 6px;
  background: rgba(255, 255, 255, 0.09);
  border: 1px solid rgba(255, 255, 255, 0.14);
  color: var(--text-primary);
  white-space: nowrap;
}
.update-notes-box {
  max-height: 220px;
  overflow-y: auto;
  padding: 12px 14px;
  border-radius: 12px;
  background: rgba(255, 255, 255, 0.03);
  border: 1px solid rgba(255, 255, 255, 0.08);
  font-size: 12px;
  line-height: 1.55;
  color: var(--text-secondary);
  white-space: pre-wrap;
}
.dl-active-btn {
  color: #34d399 !important;
}

/* ─── Brand Logo Mask & Spy Jam Mask ─────────────────────────────── */
.brand-logo-box {
  width: 36px;
  height: 36px;
  border-radius: 11px;
  background: #14141e;
  border: 1px solid rgba(255, 42, 85, 0.34);
  display: flex;
  align-items: center;
  justify-content: center;
  flex-shrink: 0;
  box-shadow: 0 0 14px rgba(255, 42, 85, 0.22);
  transition: transform 0.15s ease, border-color 0.15s ease, box-shadow 0.15s ease;
}
.app-shell.light-mode .brand-logo-box {
  background: #ece9e2;
  border-color: #d8d3c8;
  box-shadow: none;
}
.brand-logo-mask {
  width: 26px;
  height: 26px;
  display: inline-block;
  background-color: var(--accent-ink, var(--accent));
  -webkit-mask-size: contain;
  mask-size: contain;
  -webkit-mask-repeat: no-repeat;
  mask-repeat: no-repeat;
  -webkit-mask-position: center;
  mask-position: center;
}
.spyjam-nav-mask {
  width: 15px;
  height: 15px;
  display: inline-block;
  flex-shrink: 0;
  background-color: currentColor;
  -webkit-mask-size: contain;
  mask-size: contain;
  -webkit-mask-repeat: no-repeat;
  mask-repeat: no-repeat;
  -webkit-mask-position: center;
  mask-position: center;
}

/* ─── 3-Layer Vinyl Album Sleeves & Spinning Disc ────────────────── */
@keyframes spytify-vinyl-spin {
  from { transform: rotate(0deg); }
  to { transform: rotate(360deg); }
}
.vinyl-stage {
  position: relative;
  width: 100%;
  aspect-ratio: 1 / 1;
  padding-top: 8px;
}
.vinyl-stage-lg {
  width: 196px;
  height: 196px;
  padding-top: 0;
  flex-shrink: 0;
  cursor: pointer;
}
.vinyl-layer-3,
.vinyl-layer-2 {
  position: absolute;
  inset: 0;
  border-radius: 12px;
  overflow: hidden;
  opacity: 0;
  transform: translate(0, 0);
  transition: all 0.28s ease-out;
  pointer-events: none;
}
.vinyl-layer-3 {
  z-index: 1;
  background: #1e1e28;
  border: 1px solid rgba(255, 255, 255, 0.1);
}
.vinyl-layer-2 {
  z-index: 2;
  background: #161620;
  border: 1px solid rgba(255, 255, 255, 0.14);
}
.vinyl-layer-3 img,
.vinyl-layer-2 img {
  width: 100%;
  height: 100%;
  object-fit: cover;
  opacity: 0.6;
  filter: brightness(0.8);
}
.album-card:hover .vinyl-layer-3,
.vinyl-stage-lg:hover .vinyl-layer-3 {
  opacity: 1;
  transform: translate(8px, -10px) rotate(3.5deg);
}
.album-card:hover .vinyl-layer-2,
.vinyl-stage-lg:hover .vinyl-layer-2 {
  opacity: 1;
  transform: translate(4px, -5px) rotate(1.5deg);
}
.vinyl-disc-wrap {
  position: absolute;
  top: 4px;
  left: 50%;
  width: 82%;
  aspect-ratio: 1 / 1;
  border-radius: 999px;
  z-index: 5;
  opacity: 0;
  transform: translate(-50%, 10px) scale(0.88);
  transition: all 0.45s ease-out;
  pointer-events: none;
  box-shadow: 0 10px 26px rgba(0, 0, 0, 0.85);
}
.album-card:hover .vinyl-disc-wrap,
.vinyl-stage-lg:hover .vinyl-disc-wrap {
  opacity: 1;
  transform: translate(-50%, -28%) scale(1);
}
.spytify-vinyl-disc {
  position: relative;
  width: 100%;
  height: 100%;
  border-radius: 999px;
  overflow: hidden;
  background: #0b0b10;
  display: flex;
  align-items: center;
  justify-content: center;
  animation: spytify-vinyl-spin 5.5s linear infinite;
  animation-play-state: paused;
}
.album-card:hover .spytify-vinyl-disc,
.vinyl-stage-lg:hover .spytify-vinyl-disc {
  animation-play-state: running;
}
.vinyl-grooves {
  position: absolute;
  inset: 0;
  border-radius: 999px;
  background: repeating-radial-gradient(
    circle at center,
    rgba(8, 8, 12, 0.84) 0px,
    rgba(8, 8, 12, 0.84) 1.5px,
    rgba(38, 38, 52, 0.65) 2.5px,
    rgba(12, 12, 18, 0.88) 4px
  );
  pointer-events: none;
}
.vinyl-label {
  position: relative;
  width: 52%;
  height: 52%;
  border-radius: 999px;
  overflow: hidden;
  display: flex;
  align-items: center;
  justify-content: center;
  box-shadow: 0 0 0 2px rgba(0, 0, 0, 0.85), 0 0 0 3px rgba(255, 255, 255, 0.22);
  background: radial-gradient(circle at 35% 30%, var(--accent), #14141c 88%);
}
.vinyl-label img {
  position: absolute;
  inset: 0;
  width: 100%;
  height: 100%;
  object-fit: cover;
}
.vinyl-spindle {
  position: relative;
  z-index: 2;
  width: 18%;
  height: 18%;
  border-radius: 999px;
  background: #09090c;
  box-shadow: 0 0 0 1.5px rgba(255, 255, 255, 0.35);
}
.vinyl-sheen {
  position: absolute;
  inset: 0;
  border-radius: 999px;
  pointer-events: none;
  border: 1px solid rgba(255, 255, 255, 0.2);
  background: conic-gradient(
    from 35deg,
    transparent 0deg,
    rgba(255, 255, 255, 0.22) 28deg,
    transparent 62deg,
    transparent 195deg,
    rgba(255, 255, 255, 0.14) 225deg,
    transparent 262deg
  );
}
.vinyl-front {
  position: relative;
  z-index: 10;
  width: 100%;
  height: 100%;
  border-radius: 12px;
  overflow: hidden;
  background: #12121a;
  border: 1px solid rgba(255, 255, 255, 0.12);
  display: flex;
  align-items: center;
  justify-content: center;
  box-shadow: 0 14px 36px rgba(0, 0, 0, 0.62);
  transition: transform 0.26s ease-out;
}
.album-card:hover .vinyl-front,
.vinyl-stage-lg:hover .vinyl-front {
  transform: translate(-3px, 4px);
}
.vinyl-front img {
  width: 100%;
  height: 100%;
  object-fit: cover;
}
.album-count-badge {
  position: absolute;
  bottom: 8px;
  right: 8px;
  z-index: 14;
  padding: 2px 8px;
  border-radius: 999px;
  background: rgba(0, 0, 0, 0.78);
  border: 1px solid rgba(255, 255, 255, 0.16);
  color: #f4f4f5;
  font-size: 10.5px;
  font-weight: 700;
  font-variant-numeric: tabular-nums;
  backdrop-filter: blur(8px);
}

/* ─── Spotify-Style Album Detail Hero & Lossless Badge ──────────── */
.album-hero-shell {
  position: relative;
  border-radius: 20px;
  overflow: hidden;
  background: #101014;
  border: 1px solid rgba(255, 255, 255, 0.07);
  padding: 22px 24px 24px;
  margin-bottom: 18px;
  box-shadow: 0 20px 60px rgba(0, 0, 0, 0.45);
}
.album-hero-backdrop {
  position: absolute;
  inset: 0;
  width: 100%;
  height: 100%;
  object-fit: cover;
  transform: scale(1.25);
  filter: blur(42px) saturate(1.45);
  opacity: 0.45;
  pointer-events: none;
}
.album-hero-grad {
  position: absolute;
  inset: 0;
  background: linear-gradient(180deg, rgba(0, 0, 0, 0.2) 0%, rgba(16, 16, 20, 0.72) 60%, #101014 100%);
  pointer-events: none;
}
.album-hero-inner {
  position: relative;
  z-index: 2;
  display: flex;
  align-items: flex-end;
  gap: 24px;
  flex-wrap: wrap;
}
.lossless-badge {
  display: inline-flex;
  align-items: center;
  gap: 4px;
  padding: 2px 7px;
  border-radius: 6px;
  font-size: 9.5px;
  font-weight: 800;
  letter-spacing: 0.04em;
  color: #34d399;
  background: rgba(16, 185, 129, 0.14);
  border: 1px solid rgba(52, 211, 153, 0.3);
}

/* ─── Import Playlist Modal ──────────────────────────────────────── */
.provider-badge {
  display: inline-flex;
  align-items: center;
  gap: 5px;
  padding: 2px 9px;
  border-radius: 999px;
  font-size: 10.5px;
  font-weight: 700;
  background: rgba(255, 255, 255, 0.08);
  border: 1px solid rgba(255, 255, 255, 0.14);
}
.import-progress-box {
  padding: 12px 14px;
  border-radius: 12px;
  background: rgba(255, 255, 255, 0.04);
  border: 1px solid rgba(255, 255, 255, 0.08);
  display: flex;
  flex-direction: column;
  gap: 8px;
}
.import-progress-track {
  width: 100%;
  height: 6px;
  border-radius: 999px;
  background: rgba(255, 255, 255, 0.1);
  overflow: hidden;
}
.import-progress-fill {
  height: 100%;
  border-radius: 999px;
  background: var(--accent);
  transition: width 0.2s ease;
}

/* ─── Interactive Onboarding Tour ──────────────────────────────── */
.tour-overlay {
  position: fixed;
  inset: 0;
  z-index: 9500;
  background: rgba(3, 4, 8, 0.68);
  backdrop-filter: blur(2px);
}
.tour-spotlight {
  position: fixed;
  border-radius: 14px;
  border: 2px solid var(--accent);
  box-shadow: 0 0 0 9999px rgba(3, 4, 8, 0.72), 0 0 28px rgba(255, 42, 85, 0.35);
  pointer-events: none;
  transition: all 0.24s cubic-bezier(0.22, 1, 0.36, 1);
  z-index: 9510;
}
.tour-card {
  position: fixed;
  width: 372px;
  max-width: calc(100vw - 32px);
  background: #0e0e14;
  border: 1px solid rgba(255, 255, 255, 0.14);
  border-radius: 18px;
  padding: 16px 18px;
  box-shadow: 0 24px 64px rgba(0, 0, 0, 0.85);
  color: #ffffff;
  z-index: 9520;
  transition: left 0.24s cubic-bezier(0.22, 1, 0.36, 1), top 0.24s cubic-bezier(0.22, 1, 0.36, 1);
}
.tour-badge {
  font-size: 10px;
  font-weight: 800;
  letter-spacing: 0.06em;
  text-transform: uppercase;
  color: var(--accent);
}
.tour-tip {
  margin-top: 10px;
  font-size: 11px;
  line-height: 1.45;
  color: #a1a1aa;
  background: rgba(255, 255, 255, 0.04);
  border: 1px solid rgba(255, 255, 255, 0.07);
  border-radius: 10px;
  padding: 8px 10px;
}
.tour-dots {
  display: flex;
  align-items: center;
  gap: 5px;
  flex-wrap: wrap;
}
.tour-dot {
  height: 6px;
  width: 6px;
  border-radius: 999px;
  background: rgba(255, 255, 255, 0.22);
  transition: all 0.18s ease;
}
.tour-dot.active {
  width: 16px;
  background: var(--accent);
}
.active-now-card {
  padding: 10px 11px;
  border-radius: 12px;
  background: rgba(255, 255, 255, 0.03);
  border: 1px solid rgba(255, 255, 255, 0.07);
  display: flex;
  flex-direction: column;
  gap: 5px;
}
.active-now-empty {
  padding: 16px 14px;
  border-radius: 14px;
  background: rgba(255, 255, 255, 0.02);
  border: 1px dashed rgba(255, 255, 255, 0.1);
  display: flex;
  flex-direction: column;
  gap: 6px;
  text-align: left;
}

/* Home Themed Collections & More Discoveries (Chặng 9) */
.themed-grid {
  display: grid;
  grid-template-columns: repeat(auto-fill, minmax(220px, 1fr));
  gap: 14px;
}
.themed-card {
  position: relative;
  height: 168px;
  border-radius: 16px;
  overflow: hidden;
  border: 1px solid rgba(255, 255, 255, 0.08);
  cursor: pointer;
  text-align: left;
  background: #0d0d12;
  transition: transform 0.2s ease, border-color 0.2s ease, box-shadow 0.2s ease;
}
.themed-card:hover {
  border-color: rgba(255, 255, 255, 0.3);
  box-shadow: 0 14px 36px rgba(0, 0, 0, 0.55);
}
.themed-card-bg {
  position: absolute;
  inset: 0;
  width: 100%;
  height: 100%;
  object-fit: cover;
  transition: transform 0.45s ease;
}
.themed-card:hover .themed-card-bg {
  transform: scale(1.08);
}
.themed-card-scrim {
  position: absolute;
  inset: 0;
  background: linear-gradient(to top, rgba(0, 0, 0, 0.94), rgba(0, 0, 0, 0.52) 55%, rgba(0, 0, 0, 0.25));
}
.themed-card-body {
  position: relative;
  z-index: 2;
  height: 100%;
  padding: 14px;
  display: flex;
  flex-direction: column;
  justify-content: space-between;
}
.themed-badge {
  display: inline-flex;
  align-items: center;
  padding: 3px 9px;
  border-radius: 999px;
  font-size: 9.5px;
  font-weight: 800;
  letter-spacing: 0.04em;
  color: var(--accent);
  background: rgba(0, 0, 0, 0.65);
  border: 1px solid color-mix(in srgb, var(--accent) 45%, transparent);
}
.themed-play-btn {
  width: 34px;
  height: 34px;
  border-radius: 999px;
  display: inline-flex;
  align-items: center;
  justify-content: center;
  background: var(--accent);
  color: #fff;
  opacity: 0;
  transform: translateY(4px);
  transition: opacity 0.18s ease, transform 0.18s ease;
  box-shadow: 0 4px 16px rgba(0, 0, 0, 0.5);
}
.themed-card:hover .themed-play-btn {
  opacity: 1;
  transform: translateY(0);
}
.discover-grid {
  display: grid;
  grid-template-columns: repeat(auto-fill, minmax(168px, 1fr));
  gap: 12px;
}
.discover-card {
  padding: 10px;
  border-radius: 14px;
  background: rgba(255, 255, 255, 0.025);
  border: 1px solid rgba(255, 255, 255, 0.07);
  display: flex;
  flex-direction: column;
  gap: 8px;
  cursor: pointer;
  text-align: left;
  transition: background 0.15s ease, border-color 0.15s ease, transform 0.15s ease;
}
.discover-card:hover {
  background: rgba(255, 255, 255, 0.06);
  border-color: color-mix(in srgb, var(--accent) 45%, transparent);
  transform: translateY(-2px);
}
.discover-art {
  position: relative;
  width: 100%;
  aspect-ratio: 1 / 1;
  border-radius: 10px;
  overflow: hidden;
  background: #14141c;
}
.discover-art img {
  width: 100%;
  height: 100%;
  object-fit: cover;
}
.discover-play-btn {
  position: absolute;
  right: 8px;
  bottom: 8px;
  width: 32px;
  height: 32px;
  border-radius: 999px;
  background: var(--accent);
  color: #fff;
  display: inline-flex;
  align-items: center;
  justify-content: center;
  opacity: 0;
  transform: translateY(6px);
  transition: all 0.16s ease;
  box-shadow: 0 6px 18px rgba(0, 0, 0, 0.55);
}
.discover-card:hover .discover-play-btn {
  opacity: 1;
  transform: translateY(0);
}

/* Drag-to-Reorder, 2FA Setup, & 24/7 DJ Radio Bots (Chặng 9) */
.drag-handle {
  display: inline-flex;
  align-items: center;
  justify-content: center;
  width: 18px;
  height: 22px;
  color: var(--text-muted);
  cursor: grab;
  opacity: 0.45;
  flex-shrink: 0;
  transition: opacity 0.12s ease, color 0.12s ease;
}
.drag-handle:hover, .track-grid-row:hover .drag-handle, .track-row:hover .drag-handle {
  opacity: 1;
  color: var(--text-primary);
}
.dragging-row {
  opacity: 0.45;
}
.drag-over-row {
  box-shadow: inset 0 2px 0 var(--accent);
  background: color-mix(in srgb, var(--accent) 10%, rgba(255, 255, 255, 0.03)) !important;
}
.totp-setup-box {
  margin-top: 10px;
  padding: 14px;
  border-radius: 12px;
  background: rgba(255, 255, 255, 0.03);
  border: 1px solid rgba(255, 255, 255, 0.09);
  display: flex;
  gap: 14px;
  flex-wrap: wrap;
  align-items: center;
}
.totp-qr-frame {
  width: 132px;
  height: 132px;
  border-radius: 10px;
  background: #fff;
  padding: 6px;
  flex-shrink: 0;
}
.totp-qr-frame img {
  width: 100%;
  height: 100%;
  display: block;
}
.dj-bot-card {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 8px;
  padding: 8px 10px;
  border-radius: 11px;
  background: rgba(255, 255, 255, 0.03);
  border: 1px solid rgba(255, 255, 255, 0.07);
  text-align: left;
  width: 100%;
  transition: all 0.14s ease;
}
.dj-bot-card:hover, .dj-bot-card.active {
  background: color-mix(in srgb, var(--accent) 12%, rgba(255, 255, 255, 0.03));
  border-color: color-mix(in srgb, var(--accent) 45%, transparent);
}

/* ─── Discord-Style Voice Room Stage & Sidebar Connected Bar ── */
.voice-hdr-btn {
  width: 32px;
  height: 32px;
  border-radius: 8px;
  border: 1px solid rgba(255, 255, 255, 0.08);
  background: rgba(255, 255, 255, 0.04);
  color: #a1a1aa;
  display: inline-flex;
  align-items: center;
  justify-content: center;
  cursor: pointer;
  transition: all 0.15s ease;
}
.voice-hdr-btn:hover {
  background: rgba(255, 255, 255, 0.09);
  color: #ffffff;
}
.voice-hdr-btn.active {
  background: rgba(255, 255, 255, 0.12);
  border-color: rgba(255, 255, 255, 0.2);
  color: #ffffff;
}
.spyjam-notice-bar {
  padding: 7px 14px;
  font-size: 11.5px;
  color: #e4e4e7;
  background: rgba(245, 158, 11, 0.08);
  border-bottom: 1px solid rgba(245, 158, 11, 0.22);
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 10px;
}
.voice-room-stage {
  flex: 1;
  min-height: 0;
  display: flex;
  flex-direction: column;
  align-items: center;
  justify-content: space-between;
  padding: 24px 20px 16px;
  overflow-y: auto;
  background: linear-gradient(180deg, #09090b 0%, #060609 100%);
  position: relative;
}
.voice-stage-grid {
  width: 100%;
  max-width: 980px;
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  justify-content: center;
  gap: 16px;
  padding: 12px 0 24px;
  margin: auto 0;
}
.voice-tile {
  width: 260px;
  max-width: 100%;
  aspect-ratio: 4 / 3;
  border-radius: 16px;
  background: #1e1f22;
  border: 2px solid #2b2d31;
  box-shadow: 0 18px 38px rgba(0, 0, 0, 0.48);
  position: relative;
  display: flex;
  flex-direction: column;
  align-items: center;
  justify-content: center;
  overflow: hidden;
  transition: border-color 0.22s ease, box-shadow 0.22s ease, transform 0.22s ease;
  flex-shrink: 0;
}
.voice-tile.speaking {
  border-color: var(--accent);
  box-shadow: 0 0 24px color-mix(in srgb, var(--accent) 42%, transparent);
}
.voice-tile.dj-bot.speaking {
  border-color: #10b981;
  box-shadow: 0 0 24px rgba(16, 185, 129, 0.45);
}
.voice-tile-avatar-wrap {
  position: relative;
  z-index: 2;
}
.voice-tile-avatar {
  width: 80px;
  height: 80px;
  border-radius: 50%;
  overflow: hidden;
  border: 2px solid rgba(255, 255, 255, 0.2);
  background: #2b2d31;
  color: #ffffff;
  display: flex;
  align-items: center;
  justify-content: center;
  font-size: 24px;
  font-weight: 800;
  transition: border-color 0.2s ease, box-shadow 0.2s ease;
}
.voice-tile-avatar img {
  width: 100%;
  height: 100%;
  object-fit: cover;
}
.voice-tile.speaking .voice-tile-avatar {
  border-color: var(--accent);
  box-shadow: 0 0 20px color-mix(in srgb, var(--accent) 55%, transparent);
}
.voice-tile.dj-bot.speaking .voice-tile-avatar {
  border-color: #10b981;
  box-shadow: 0 0 20px rgba(16, 185, 129, 0.55);
}
.voice-tile-muted-badge {
  position: absolute;
  bottom: 0;
  right: 0;
  width: 26px;
  height: 26px;
  border-radius: 50%;
  background: #dc2626;
  border: 2px solid #09090b;
  color: #ffffff;
  display: flex;
  align-items: center;
  justify-content: center;
  box-shadow: 0 4px 10px rgba(0, 0, 0, 0.45);
}
.voice-tile-tag {
  position: absolute;
  bottom: 10px;
  left: 10px;
  z-index: 4;
  max-width: calc(100% - 20px);
  display: flex;
  align-items: center;
  gap: 6px;
  padding: 4px 10px;
  border-radius: 6px;
  background: rgba(0, 0, 0, 0.85);
  border: 1px solid rgba(255, 255, 255, 0.1);
  font-size: 12px;
  font-weight: 700;
  color: #ffffff;
}
.voice-tile-name {
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
}
.voice-tile-you {
  font-size: 10px;
  color: #a1a1aa;
  font-weight: 500;
  flex-shrink: 0;
}
.voice-badge-share {
  display: inline-flex;
  align-items: center;
  gap: 3px;
  padding: 1px 5px;
  border-radius: 4px;
  background: #dc2626;
  color: #ffffff;
  font-size: 8.5px;
  font-weight: 800;
  letter-spacing: 0.04em;
  flex-shrink: 0;
}
.voice-badge-dj {
  display: inline-flex;
  align-items: center;
  gap: 3px;
  padding: 1px 6px;
  border-radius: 4px;
  background: rgba(16, 185, 129, 0.2);
  border: 1px solid rgba(16, 185, 129, 0.45);
  color: #34d399;
  font-size: 8.5px;
  font-weight: 800;
  flex-shrink: 0;
}
.voice-speaking-dot {
  width: 7px;
  height: 7px;
  border-radius: 50%;
  background: var(--accent);
  animation: pulse-live 1.2s ease-in-out infinite;
  flex-shrink: 0;
}
.voice-dj-top {
  position: absolute;
  top: 10px;
  left: 10px;
  right: 10px;
  z-index: 4;
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 6px;
}
.voice-dj-live-pill {
  display: inline-flex;
  align-items: center;
  gap: 6px;
  padding: 3px 8px;
  border-radius: 8px;
  background: rgba(0, 0, 0, 0.85);
  border: 1px solid rgba(16, 185, 129, 0.5);
  color: #34d399;
  font-size: 10px;
  font-weight: 700;
  min-width: 0;
  max-width: 195px;
}
.voice-dj-live-tag {
  padding: 1px 4px;
  border-radius: 4px;
  background: rgba(239, 68, 68, 0.2);
  border: 1px solid rgba(239, 68, 68, 0.35);
  color: #f87171;
  font-size: 8px;
  font-weight: 800;
  flex-shrink: 0;
}
.voice-stage-empty {
  display: flex;
  flex-direction: column;
  align-items: center;
  justify-content: center;
  gap: 10px;
  text-align: center;
  padding: 36px 24px;
  color: #a1a1aa;
  max-width: 380px;
}
.voice-stage-empty-ico {
  width: 64px;
  height: 64px;
  border-radius: 50%;
  background: rgba(255, 255, 255, 0.05);
  border: 1px solid rgba(255, 255, 255, 0.1);
  display: flex;
  align-items: center;
  justify-content: center;
  color: #e4e4e7;
}
.voice-controls-dock-wrap {
  position: sticky;
  bottom: 8px;
  z-index: 40;
  width: 100%;
  display: flex;
  justify-content: center;
  padding-top: 8px;
  flex-shrink: 0;
}
.voice-reconnect-box {
  padding: 14px 24px;
  border-radius: 16px;
  background: rgba(18, 18, 22, 0.95);
  border: 1px solid rgba(255, 255, 255, 0.08);
  box-shadow: 0 20px 50px rgba(0, 0, 0, 0.65);
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 8px;
}
.voice-join-primary-btn {
  padding: 10px 24px;
  border-radius: 12px;
  background: #ffffff;
  color: #09090b;
  border: none;
  font-size: 12.5px;
  font-weight: 700;
  display: inline-flex;
  align-items: center;
  gap: 8px;
  cursor: pointer;
  transition: background 0.15s ease, transform 0.15s ease;
}
.voice-join-primary-btn:hover {
  background: #e4e4e7;
}
.voice-controls-dock {
  padding: 8px 12px;
  border-radius: 999px;
  background: rgba(18, 18, 22, 0.95);
  border: 1px solid rgba(255, 255, 255, 0.08);
  box-shadow: 0 16px 48px rgba(0, 0, 0, 0.75);
  backdrop-filter: blur(20px);
  display: flex;
  align-items: center;
  justify-content: center;
  gap: 8px;
  max-width: 100%;
  flex-wrap: nowrap;
}
.voice-ctrl-btn {
  width: 40px;
  height: 40px;
  border-radius: 50%;
  border: 1px solid rgba(255, 255, 255, 0.06);
  background: #1d1e24;
  color: #e4e4e7;
  display: inline-flex;
  align-items: center;
  justify-content: center;
  cursor: pointer;
  transition: background 0.15s ease, color 0.15s ease, transform 0.12s ease;
  flex-shrink: 0;
}
.voice-ctrl-btn:hover {
  background: #292a32;
  color: #ffffff;
}
.voice-ctrl-btn.danger {
  background: #dc2626;
  border-color: transparent;
  color: #ffffff;
}
.voice-ctrl-btn.danger:hover {
  background: #ef4444;
}
.voice-ctrl-btn.active-white {
  background: #ffffff;
  border-color: transparent;
  color: #09090b;
}
.voice-ctrl-btn.active-white:hover {
  background: #e4e4e7;
}
.voice-fps-pill {
  height: 30px;
  padding: 0 9px;
  border-radius: 999px;
  border: 1px solid rgba(255, 255, 255, 0.14);
  background: rgba(255, 255, 255, 0.08);
  color: #ffffff;
  font-size: 10.5px;
  font-weight: 700;
  cursor: pointer;
  flex-shrink: 0;
}
.voice-leave-pill {
  height: 40px;
  padding: 0 16px;
  border-radius: 999px;
  border: none;
  background: #dc2626;
  color: #ffffff;
  font-size: 12px;
  font-weight: 700;
  display: inline-flex;
  align-items: center;
  gap: 7px;
  cursor: pointer;
  transition: background 0.15s ease;
  flex-shrink: 0;
}
.voice-leave-pill:hover {
  background: #ef4444;
}
.voice-collapse-btn {
  width: 34px;
  height: 34px;
  border-radius: 50%;
  border: none;
  background: rgba(255, 255, 255, 0.05);
  color: #a1a1aa;
  display: inline-flex;
  align-items: center;
  justify-content: center;
  cursor: pointer;
  transition: background 0.15s ease, color 0.15s ease;
  flex-shrink: 0;
}
.voice-collapse-btn:hover {
  background: rgba(255, 255, 255, 0.12);
  color: #ffffff;
}
.voice-collapsed-pill {
  padding: 8px 16px;
  border-radius: 999px;
  background: rgba(18, 18, 22, 0.95);
  border: 1px solid rgba(255, 255, 255, 0.08);
  box-shadow: 0 12px 40px rgba(0, 0, 0, 0.7);
  backdrop-filter: blur(18px);
  display: inline-flex;
  align-items: center;
  gap: 8px;
  font-size: 12px;
  font-weight: 600;
  color: #e4e4e7;
  cursor: pointer;
}
.voice-connected-bar {
  padding: 10px;
  border-top: 1px solid rgba(255, 255, 255, 0.08);
  background: #0c0c14;
  display: flex;
  flex-direction: column;
  gap: 8px;
  flex-shrink: 0;
}
.voice-connected-top {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 8px;
}
.voice-connected-info {
  display: flex;
  align-items: center;
  gap: 7px;
  min-width: 0;
  flex: 1;
  cursor: pointer;
  background: transparent;
  border: none;
  padding: 0;
  text-align: left;
  color: inherit;
}
.voice-connected-disconnect {
  width: 28px;
  height: 28px;
  border-radius: 8px;
  background: rgba(239, 68, 68, 0.15);
  border: 1px solid rgba(239, 68, 68, 0.28);
  color: #f87171;
  display: inline-flex;
  align-items: center;
  justify-content: center;
  cursor: pointer;
  flex-shrink: 0;
  transition: background 0.15s ease, color 0.15s ease;
}
.voice-connected-disconnect:hover {
  background: rgba(239, 68, 68, 0.28);
  color: #fca5a5;
}
.voice-connected-actions {
  display: grid;
  grid-template-columns: repeat(3, 1fr);
  gap: 6px;
}
.voice-mini-act {
  height: 30px;
  border-radius: 8px;
  border: 1px solid rgba(255, 255, 255, 0.08);
  background: rgba(255, 255, 255, 0.04);
  color: #d4d4d8;
  display: inline-flex;
  align-items: center;
  justify-content: center;
  cursor: pointer;
  transition: background 0.15s ease, color 0.15s ease;
}
.voice-mini-act:hover {
  background: rgba(255, 255, 255, 0.1);
  color: #ffffff;
}
.voice-mini-act.danger {
  background: rgba(220, 38, 38, 0.22);
  border-color: rgba(239, 68, 68, 0.45);
  color: #f87171;
}
.voice-mini-act.active-white {
  background: #ffffff;
  color: #09090b;
  border-color: transparent;
}
.app-shell.light-mode .voice-room-stage {
  background: linear-gradient(180deg, #ece9e2 0%, #e5e1d8 100%);
}
.app-shell.light-mode .voice-tile {
  background: #f4f2ec;
  border-color: #d8d3c8;
  box-shadow: 0 14px 32px rgba(31, 36, 45, 0.08);
}
.app-shell.light-mode .voice-tile-avatar {
  background: #e5e1d8;
  border-color: #d8d3c8;
  color: #1f242d;
}
.app-shell.light-mode .voice-tile-tag {
  background: rgba(244, 242, 236, 0.96);
  border-color: #d8d3c8;
  color: #1f242d;
}
.app-shell.light-mode .voice-tile-you {
  color: #69707d;
}
.app-shell.light-mode .voice-connected-bar {
  background: #e5e1d8;
  border-top-color: #d8d3c8;
}
.app-shell.light-mode .voice-mini-act {
  background: #f4f2ec;
  border-color: #d8d3c8;
  color: #434a56;
}

/* ─── Chặng 13: Official Community, DM Call Stage & Slash Commands ── */
.srv-icon-btn.official {
  background: linear-gradient(135deg, rgba(255, 42, 85, 0.22), rgba(24, 24, 32, 0.95));
  border: 1px solid rgba(255, 42, 85, 0.48);
  color: #ff2a55;
}
.srv-icon-btn.official:hover {
  background: linear-gradient(135deg, rgba(255, 42, 85, 0.34), rgba(32, 24, 38, 0.98));
  color: #ffffff;
}
.dm-call-stage {
  padding: 18px 16px 14px;
  border-bottom: 1px solid var(--border);
  background: radial-gradient(ellipse at top, rgba(255, 255, 255, 0.045), rgba(9, 9, 11, 0.96) 72%);
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 14px;
  flex-shrink: 0;
}
.dm-call-avatars {
  display: flex;
  align-items: center;
  justify-content: center;
  gap: 20px;
  flex-wrap: wrap;
}
.dm-call-card {
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 6px;
  min-width: 112px;
  max-width: 168px;
}
.dm-call-avatar {
  width: 64px;
  height: 64px;
  border-radius: 18px;
  overflow: hidden;
  background: #161622;
  border: 2px solid rgba(255, 255, 255, 0.18);
  box-shadow: 0 10px 24px rgba(0, 0, 0, 0.45);
  display: flex;
  align-items: center;
  justify-content: center;
  font-size: 20px;
  font-weight: 800;
  color: #ffffff;
  position: relative;
  transition: border-color 0.2s ease, box-shadow 0.2s ease;
}
.dm-call-avatar img {
  width: 100%;
  height: 100%;
  object-fit: cover;
}
.dm-call-avatar.speaking {
  border-color: var(--accent);
  box-shadow: 0 0 20px color-mix(in srgb, var(--accent) 55%, transparent);
}
.dm-call-controls {
  padding: 7px 10px;
  border-radius: 18px;
  background: rgba(18, 18, 22, 0.95);
  border: 1px solid rgba(255, 255, 255, 0.08);
  box-shadow: 0 12px 32px rgba(0, 0, 0, 0.55);
  backdrop-filter: blur(16px);
  display: flex;
  align-items: center;
  justify-content: center;
  gap: 8px;
}
.slash-cmd-popover {
  position: absolute;
  left: 16px;
  right: 16px;
  bottom: calc(100% + 6px);
  max-height: 250px;
  overflow-y: auto;
  border-radius: 14px;
  background: #121218;
  border: 1px solid rgba(255, 255, 255, 0.12);
  box-shadow: 0 20px 50px rgba(0, 0, 0, 0.8);
  padding: 6px;
  z-index: 65;
  display: flex;
  flex-direction: column;
  gap: 2px;
}
.slash-cmd-head {
  padding: 4px 8px 6px;
  font-size: 10px;
  font-weight: 700;
  letter-spacing: 0.06em;
  text-transform: uppercase;
  color: var(--text-muted);
  border-bottom: 1px solid rgba(255, 255, 255, 0.06);
  margin-bottom: 4px;
}
.slash-cmd-item {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 10px;
  padding: 7px 10px;
  border-radius: 9px;
  background: transparent;
  border: none;
  text-align: left;
  cursor: pointer;
  width: 100%;
  transition: background 0.12s ease;
}
.slash-cmd-item:hover {
  background: rgba(255, 255, 255, 0.07);
}
.slash-cmd-name {
  font-size: 12.5px;
  font-weight: 700;
  color: var(--accent);
}
.slash-cmd-syntax {
  font-size: 11px;
  color: #a1a1aa;
  margin-left: 6px;
}
.slash-cmd-desc {
  font-size: 11px;
  color: #a1a1aa;
  margin-top: 2px;
}
.slash-cmd-cat {
  font-size: 9.5px;
  font-weight: 700;
  padding: 2px 7px;
  border-radius: 999px;
  background: rgba(255, 255, 255, 0.06);
  color: #d4d4d8;
  flex-shrink: 0;
}
.app-shell.light-mode .dm-call-stage {
  background: radial-gradient(ellipse at top, rgba(31, 36, 45, 0.04), #ece9e2 75%);
}
.app-shell.light-mode .dm-call-controls,
.app-shell.light-mode .slash-cmd-popover {
  background: rgba(244, 242, 236, 0.96);
  border-color: #d8d3c8;
}
.app-shell.light-mode .slash-cmd-item:hover {
  background: rgba(31, 36, 45, 0.06);
}

/* ─── Chặng 14: Curate Album Multi-Select & What's New v1.3.2 ─── */
.curate-track-list {
  display: flex;
  flex-direction: column;
  gap: 4px;
  max-height: 290px;
  overflow-y: auto;
  padding-right: 2px;
}
.curate-track-row {
  display: flex;
  align-items: center;
  gap: 10px;
  padding: 7px 10px;
  border-radius: 10px;
  border: 1px solid transparent;
  background: rgba(255, 255, 255, 0.02);
  cursor: pointer;
  text-align: left;
  width: 100%;
  transition: background 0.12s ease, border-color 0.12s ease;
}
.curate-track-row:hover {
  background: rgba(255, 255, 255, 0.06);
}
.curate-track-row.selected {
  background: color-mix(in srgb, var(--accent) 12%, rgba(255, 255, 255, 0.03));
  border-color: color-mix(in srgb, var(--accent) 45%, transparent);
}
.curate-check-box {
  width: 18px;
  height: 18px;
  border-radius: 6px;
  border: 1.5px solid rgba(255, 255, 255, 0.24);
  display: flex;
  align-items: center;
  justify-content: center;
  flex-shrink: 0;
  color: transparent;
  transition: all 0.12s ease;
}
.curate-track-row.selected .curate-check-box {
  background: var(--accent);
  border-color: var(--accent);
  color: #09090b;
}
.whatsnew-banner {
  padding: 18px 20px 14px;
  border-bottom: 1px solid rgba(255, 255, 255, 0.08);
  background: radial-gradient(ellipse at top left, color-mix(in srgb, var(--accent) 20%, transparent), transparent 72%);
  display: flex;
  align-items: flex-start;
  justify-content: space-between;
  gap: 12px;
  margin: -18px -18px 2px -18px;
}
.whatsnew-card {
  display: flex;
  align-items: flex-start;
  gap: 12px;
  padding: 12px 14px;
  border-radius: 12px;
  background: rgba(255, 255, 255, 0.03);
  border: 1px solid rgba(255, 255, 255, 0.07);
}
.whatsnew-ico {
  width: 36px;
  height: 36px;
  border-radius: 10px;
  display: flex;
  align-items: center;
  justify-content: center;
  flex-shrink: 0;
}
.whatsnew-tag {
  font-size: 10px;
  font-weight: 700;
  letter-spacing: 0.03em;
  color: var(--text-muted);
  margin-bottom: 2px;
}
.app-shell.light-mode .curate-track-row {
  background: rgba(31, 36, 45, 0.03);
}
.app-shell.light-mode .curate-track-row:hover {
  background: rgba(31, 36, 45, 0.07);
}
.app-shell.light-mode .curate-check-box {
  border-color: #69707d;
}
.app-shell.light-mode .whatsnew-card {
  background: #e5e1d8;
  border-color: #d8d3c8;
}

/* ─── Chặng 15: Chat Images, Lightbox & Embedded Watch Party Stage ─ */
.chat-pending-img-bar {
  position: absolute;
  left: 16px;
  right: 16px;
  bottom: calc(100% + 6px);
  padding: 8px 10px;
  border-radius: 12px;
  background: #14141c;
  border: 1px solid rgba(255, 255, 255, 0.12);
  box-shadow: 0 14px 36px rgba(0, 0, 0, 0.65);
  display: flex;
  align-items: center;
  gap: 10px;
  z-index: 64;
}
.chat-pending-img-bar img {
  height: 64px;
  max-width: 120px;
  border-radius: 8px;
  object-fit: cover;
  border: 1px solid rgba(255, 255, 255, 0.12);
}
.chat-msg-img {
  margin-top: 6px;
  max-width: 300px;
  max-height: 240px;
  border-radius: 12px;
  border: 1px solid rgba(255, 255, 255, 0.1);
  object-fit: cover;
  cursor: zoom-in;
  display: block;
  transition: transform 0.14s ease;
}
.chat-msg-img:hover {
  transform: scale(1.01);
}
.chat-lightbox-backdrop {
  position: fixed;
  inset: 0;
  z-index: 160;
  background: rgba(0, 0, 0, 0.88);
  backdrop-filter: blur(8px);
  display: flex;
  align-items: center;
  justify-content: center;
  padding: 24px;
}
.chat-lightbox-img {
  max-width: 90vw;
  max-height: 86vh;
  border-radius: 14px;
  box-shadow: 0 24px 80px rgba(0, 0, 0, 0.9);
  object-fit: contain;
}
.wp-stage-shell {
  width: 100%;
  max-width: 1060px;
  flex: 1;
  min-height: 290px;
  display: flex;
  flex-direction: column;
  border-radius: 16px;
  background: #101016;
  border: 1px solid rgba(255, 255, 255, 0.1);
  overflow: hidden;
  box-shadow: 0 20px 54px rgba(0, 0, 0, 0.65);
  margin-bottom: 10px;
}
.wp-stage-top {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 10px;
  padding: 8px 12px;
  background: rgba(255, 255, 255, 0.03);
  border-bottom: 1px solid rgba(255, 255, 255, 0.08);
  flex-shrink: 0;
}
.wp-stage-body {
  flex: 1;
  min-height: 0;
  display: flex;
  overflow: hidden;
}
.wp-video-pane {
  flex: 1;
  min-width: 0;
  background: #040407;
  display: flex;
  align-items: center;
  justify-content: center;
  position: relative;
}
.wp-video-pane iframe {
  width: 100%;
  height: 100%;
  border: none;
  display: block;
}
.wp-side-panel {
  width: 268px;
  flex-shrink: 0;
  border-left: 1px solid rgba(255, 255, 255, 0.08);
  background: #0c0c12;
  display: flex;
  flex-direction: column;
  padding: 10px;
  gap: 8px;
  overflow-y: auto;
}
.wp-q-row {
  display: flex;
  align-items: center;
  gap: 8px;
  padding: 6px 8px;
  border-radius: 9px;
  background: rgba(255, 255, 255, 0.03);
  border: 1px solid rgba(255, 255, 255, 0.06);
}
.voice-compact-strip {
  width: 100%;
  display: flex;
  align-items: center;
  justify-content: center;
  gap: 8px;
  flex-wrap: wrap;
  padding: 4px 0 6px;
  flex-shrink: 0;
}
.voice-compact-chip {
  display: inline-flex;
  align-items: center;
  gap: 6px;
  padding: 4px 10px;
  border-radius: 999px;
  background: rgba(255, 255, 255, 0.06);
  border: 1px solid rgba(255, 255, 255, 0.1);
  font-size: 11.5px;
  font-weight: 600;
  color: #e4e4e7;
}
.voice-compact-chip.speaking {
  border-color: var(--accent);
  box-shadow: 0 0 12px color-mix(in srgb, var(--accent) 45%, transparent);
}
.app-shell.light-mode .chat-pending-img-bar,
.app-shell.light-mode .wp-stage-shell,
.app-shell.light-mode .wp-side-panel {
  background: #f4f2ec;
  border-color: #d8d3c8;
  color: #1f242d;
}
.app-shell.light-mode .voice-compact-chip {
  background: #e5e1d8;
  border-color: #d8d3c8;
  color: #1f242d;
}
.crop-modal-card {
  width: 440px;
  max-width: 94vw;
  background: #111118;
  border: 1px solid rgba(255, 255, 255, 0.12);
  border-radius: 16px;
  padding: 18px;
  display: flex;
  flex-direction: column;
  gap: 14px;
  box-shadow: 0 24px 64px rgba(0, 0, 0, 0.65);
}
.crop-stage {
  position: relative;
  margin: 0 auto;
  overflow: hidden;
  border-radius: 12px;
  background: #07070b;
  border: 1px solid rgba(255, 255, 255, 0.1);
  user-select: none;
  cursor: grab;
  display: flex;
  align-items: center;
  justify-content: center;
}
.crop-stage.dragging {
  cursor: grabbing;
}
.crop-viewport-frame {
  position: relative;
  overflow: hidden;
  box-shadow: 0 0 0 9999px rgba(0, 0, 0, 0.58);
  border: 2px solid rgba(255, 255, 255, 0.88);
  pointer-events: none;
  z-index: 2;
}
.crop-viewport-frame.circle {
  border-radius: 50%;
}
.crop-viewport-frame.rect {
  border-radius: 12px;
}
.crop-zoom-bar {
  display: flex;
  align-items: center;
  gap: 8px;
}
.crop-zoom-slider {
  flex: 1;
  accent-color: var(--accent);
  cursor: pointer;
}
.profile-banner-card {
  position: relative;
  width: 100%;
  aspect-ratio: 3 / 1;
  min-height: 112px;
  max-height: 180px;
  border-radius: 14px;
  overflow: hidden;
  border: 1px solid rgba(255, 255, 255, 0.08);
  background: linear-gradient(135deg, rgba(244, 63, 94, 0.28), rgba(16, 185, 129, 0.22), #12121a);
  margin-bottom: 12px;
}
.profile-banner-card img {
  width: 100%;
  height: 100%;
  object-fit: cover;
  display: block;
}
.profile-banner-actions {
  position: absolute;
  top: 10px;
  right: 10px;
  display: flex;
  gap: 6px;
  z-index: 3;
}
.chat-msg-text {
  color: #d4d4d8;
  font-size: 12.5px;
  margin-top: 2px;
  line-height: 1.45;
  word-break: break-word;
}
.chat-sender-other {
  font-weight: 700;
  color: #fff;
}
.app-shell.light-mode .chat-msg-text {
  color: #1f242d;
}
.app-shell.light-mode .chat-sender-other {
  color: #1f242d;
}
.app-shell.light-mode .crop-modal-card {
  background: #f4f2ec;
  border-color: #d8d3c8;
  color: #1f242d;
}
.app-shell.light-mode .crop-stage {
  background: #e5e1d8;
  border-color: #d8d3c8;
}
.app-shell.light-mode .profile-banner-card {
  border-color: #d8d3c8;
}
.app-shell.light-mode .spyjam-invite-card {
  background: #f4f2ec;
  border-color: #d8d3c8;
  color: #1f242d;
}
.audio-viz-strip {
  height: 44px;
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 12px;
  padding: 0 16px;
  border-radius: 14px;
  margin-bottom: 18px;
  background: #0c0c12;
  border: 1px solid rgba(255, 255, 255, 0.08);
  flex-shrink: 0;
  position: relative;
  z-index: 25;
}
.viz-bars {
  display: flex;
  align-items: flex-end;
  gap: 3px;
  height: 22px;
  flex: 1;
  max-width: 340px;
  justify-content: center;
}
.viz-bar {
  width: 4px;
  border-radius: 999px;
  background: linear-gradient(180deg, var(--accent), color-mix(in srgb, var(--accent) 35%, #ffffff));
  transition: height 160ms ease;
  min-height: 3px;
}
@keyframes vizBounce {
  0%, 100% { transform: scaleY(0.55); opacity: 0.72; }
  50% { transform: scaleY(1.0); opacity: 1; }
}
.viz-bars.playing .viz-bar {
  transform-origin: bottom center;
  animation: vizBounce 0.78s ease-in-out infinite;
}
.viz-quick-eq-btn {
  padding: 3px 8px;
  border-radius: 7px;
  font-size: 10.5px;
  font-weight: 700;
  background: rgba(255, 255, 255, 0.05);
  border: 1px solid rgba(255, 255, 255, 0.09);
  color: #d4d4d8;
  display: inline-flex;
  align-items: center;
  gap: 4px;
  cursor: pointer;
}
.viz-quick-eq-btn.active {
  border-color: var(--accent);
  color: #fff;
  background: color-mix(in srgb, var(--accent) 18%, transparent);
}
.viz-eq-popover {
  position: absolute;
  top: calc(100% + 6px);
  right: 12px;
  width: 220px;
  padding: 12px;
  border-radius: 12px;
  background: #12121a;
  border: 1px solid rgba(255, 255, 255, 0.12);
  box-shadow: 0 16px 40px rgba(0, 0, 0, 0.65);
  display: flex;
  flex-direction: column;
  gap: 8px;
  z-index: 60;
}
.pwd-meter-wrap {
  display: flex;
  flex-direction: column;
  gap: 6px;
  margin-top: 2px;
}
.pwd-meter-bars {
  display: grid;
  grid-template-columns: repeat(4, 1fr);
  gap: 5px;
}
.pwd-meter-seg {
  height: 4px;
  border-radius: 999px;
  background: rgba(255, 255, 255, 0.08);
  transition: background 200ms ease;
}
.pwd-check-row {
  display: flex;
  flex-wrap: wrap;
  gap: 6px 12px;
  font-size: 11px;
}
.unread-pill-badge {
  min-width: 16px;
  height: 16px;
  padding: 0 5px;
  border-radius: 999px;
  background: var(--accent);
  color: #fff;
  font-size: 10px;
  font-weight: 700;
  display: inline-flex;
  align-items: center;
  justify-content: center;
  font-variant-numeric: tabular-nums;
}
.studio-switch {
  width: 36px;
  height: 20px;
  border-radius: 999px;
  background: rgba(255, 255, 255, 0.14);
  position: relative;
  transition: background 180ms ease;
  cursor: pointer;
  flex-shrink: 0;
}
.studio-switch.on {
  background: var(--accent);
}
.studio-switch-thumb {
  width: 14px;
  height: 14px;
  border-radius: 50%;
  background: #fff;
  position: absolute;
  top: 3px;
  left: 3px;
  transition: transform 180ms ease;
}
.studio-switch.on .studio-switch-thumb {
  transform: translateX(16px);
}
.app-shell.light-mode .audio-viz-strip {
  background: #f9f8f4;
  border-color: #d8d3c8;
  color: #1f242d;
  box-shadow: 0 1px 4px rgba(31, 36, 45, 0.04);
}
.app-shell.light-mode .viz-quick-eq-btn {
  background: transparent;
  border-color: transparent;
  color: #52525b;
}
.app-shell.light-mode .viz-quick-eq-btn:hover,
.app-shell.light-mode .viz-quick-eq-btn.active {
  background: #e5e1d8;
  border-color: #d8d3c8;
  color: #18181b;
}
.app-shell.light-mode .viz-eq-popover {
  background: #f4f2ec;
  border-color: #d8d3c8;
  color: #1f242d;
}
.app-shell.light-mode .pwd-meter-seg {
  background: #d8d3c8;
}
.transport-preview-wrap {
  position: relative;
  display: inline-flex;
  align-items: center;
}
.transport-preview-card {
  position: absolute;
  bottom: calc(100% + 12px);
  left: 50%;
  transform: translateX(-50%) translateY(4px) scale(0.96);
  width: 256px;
  padding: 11px 12px;
  border-radius: 13px;
  background: rgba(12, 12, 18, 0.96);
  backdrop-filter: blur(16px);
  border: 1px solid color-mix(in srgb, var(--accent) 36%, rgba(255, 255, 255, 0.12));
  box-shadow: 0 12px 34px rgba(0, 0, 0, 0.82);
  opacity: 0;
  pointer-events: none;
  transition: opacity 180ms ease, transform 180ms ease;
  z-index: 120;
  display: flex;
  flex-direction: column;
  gap: 8px;
}
.transport-preview-wrap:hover .transport-preview-card {
  opacity: 1;
  pointer-events: auto;
  transform: translateX(-50%) translateY(0) scale(1);
}
.brand-logo-box {
  position: relative;
}
.brand-expand-icon {
  position: absolute;
  inset: 0;
  display: flex;
  align-items: center;
  justify-content: center;
  color: var(--accent);
  opacity: 0;
  transition: opacity 160ms ease;
}
.sidebar.collapsed .brand-left:hover .brand-logo-mask {
  opacity: 0.22;
}
.sidebar.collapsed .brand-left:hover .brand-expand-icon {
  opacity: 1;
}
.sidebar.collapsed .nav-item {
  position: relative;
}
.nav-collapsed-badge {
  position: absolute;
  top: 3px;
  right: 6px;
  min-width: 15px;
  height: 15px;
  padding: 0 4px;
  border-radius: 999px;
  background: #f43f5e;
  color: #fff;
  font-size: 9px;
  font-weight: 800;
  display: inline-flex;
  align-items: center;
  justify-content: center;
  box-shadow: 0 2px 6px rgba(244, 63, 94, 0.45);
}
.karaoke-offset-pill {
  display: inline-flex;
  align-items: center;
  gap: 2px;
  background: #12121a;
  border: 1px solid rgba(255, 255, 255, 0.14);
  border-radius: 999px;
  padding: 3px 6px;
}
.karaoke-vocal-btn {
  display: inline-flex;
  align-items: center;
  gap: 6px;
  padding: 6px 12px;
  border-radius: 999px;
  font-size: 11px;
  font-weight: 700;
  background: rgba(255, 255, 255, 0.06);
  border: 1px solid rgba(255, 255, 255, 0.15);
  color: #d4d4d8;
  cursor: pointer;
  transition: all 160ms ease;
}
.karaoke-vocal-btn.active {
  background: color-mix(in srgb, var(--accent) 22%, transparent);
  border-color: color-mix(in srgb, var(--accent) 65%, transparent);
  color: var(--accent);
  box-shadow: 0 0 16px color-mix(in srgb, var(--accent) 32%, transparent);
}
.karaoke-live-pill {
  display: inline-flex;
  align-items: center;
  gap: 5px;
  padding: 5px 11px;
  border-radius: 999px;
  font-size: 11px;
  font-weight: 700;
  letter-spacing: 0.06em;
  background: color-mix(in srgb, var(--accent) 16%, transparent);
  border: 1px solid color-mix(in srgb, var(--accent) 42%, transparent);
  color: var(--accent);
}
.genre-group-label {
  padding: 7px 10px 3px;
  font-size: 9.5px;
  font-weight: 700;
  letter-spacing: 0.08em;
  text-transform: uppercase;
  color: var(--text-muted);
}
.hero-art-overlay {
  position: absolute;
  inset: 0;
  background: linear-gradient(to top, rgba(0, 0, 0, 0.78), transparent 55%);
  display: flex;
  align-items: flex-end;
  justify-content: center;
  padding-bottom: 12px;
  opacity: 0;
  transition: opacity 200ms ease;
}
.hero-art-box:hover .hero-art-overlay {
  opacity: 1;
}
.app-shell.light-mode .transport-preview-card {
  background: rgba(244, 242, 236, 0.97);
  color: #1f242d;
  border-color: #d8d3c8;
}
.app-shell.light-mode .hero-billboard {
  background: linear-gradient(135deg, #f4f2ec 0%, #ece9e2 55%, #e5e1d8 100%);
  border-color: #d8d3c8;
  box-shadow: 0 4px 20px rgba(31, 36, 45, 0.06);
  color: #1f242d;
}
.app-shell.light-mode .hero-backdrop-img {
  opacity: 0.07;
}
.app-shell.light-mode .hero-backdrop-grad {
  background: linear-gradient(to right, rgba(244, 242, 236, 0.92) 0%, rgba(236, 233, 226, 0.74) 58%, rgba(229, 225, 216, 0.3) 100%);
}
.app-shell.light-mode .hero-title {
  color: #18181b;
}
.app-shell.light-mode .hero-meta {
  color: #52525b;
}
.app-shell.light-mode .hero-artist-badge {
  background: rgba(31, 36, 45, 0.06);
  border-color: rgba(31, 36, 45, 0.12);
  color: var(--accent-ink, #1f242d);
}
.app-shell.light-mode .hero-rank-badge {
  background: rgba(31, 36, 45, 0.08);
  border-color: rgba(31, 36, 45, 0.12);
  color: #1f242d;
}
.app-shell.light-mode .hero-art-box {
  border-color: rgba(31, 36, 45, 0.14);
  box-shadow: 0 12px 26px rgba(31, 36, 45, 0.16);
  background: #e5e1d8;
}
.app-shell.light-mode .btn-primary-cta {
  border: 1px solid rgba(31, 36, 45, 0.14);
  box-shadow: 0 4px 12px rgba(31, 36, 45, 0.1);
}
.app-shell.light-mode .btn-secondary-pill {
  background: #f4f2ec;
  border-color: #d8d3c8;
  color: #1f242d;
}
.app-shell.light-mode .btn-secondary-pill:hover {
  background: #e5e1d8;
  color: #18181b;
}
.app-shell.light-mode .artist-h-card {
  background: #f4f2ec;
  border-color: #d8d3c8;
}
.app-shell.light-mode .artist-h-card:hover {
  background: #ebe7de;
}
.app-shell.light-mode .artist-h-card.active {
  border-color: var(--accent-ink, #1f242d);
  box-shadow: 0 0 0 1px var(--accent-ink, #1f242d), 0 6px 16px rgba(31, 36, 45, 0.08);
}
.app-shell.light-mode .artist-card-img-wrap {
  background: #e5e1d8;
  border-color: rgba(31, 36, 45, 0.1);
}
.app-shell.light-mode .playerbar-shell,
.app-shell.light-mode .playerbar-full {
  background: #f4f2ec;
  border-top-color: #d8d3c8;
}
.app-shell.light-mode .player-art {
  background: #e5e1d8;
  border-color: #d8d3c8;
  color: #71717a;
}
.app-shell.light-mode .circle-play-btn {
  background: #18181b;
  color: #ffffff;
  box-shadow: 0 2px 8px rgba(0, 0, 0, 0.16);
}
.app-shell.light-mode .transport-icon-btn,
.app-shell.light-mode .ghost-icon-btn {
  color: #52525b;
}
.app-shell.light-mode .transport-icon-btn:hover,
.app-shell.light-mode .ghost-icon-btn:hover {
  color: #18181b;
}
.app-shell.light-mode .player-inline-time .cur {
  color: #18181b;
}
.app-shell.light-mode .trending-icon-tile {
  background: rgba(31, 36, 45, 0.06);
  border: 1px solid #d8d3c8;
}
.app-shell.light-mode .badge-pill {
  background: rgba(31, 36, 45, 0.06);
  border-color: #d8d3c8;
  color: #434a56;
}
.app-shell.light-mode .viz-bar {
  background: linear-gradient(180deg, var(--accent-ink, #1f242d), rgba(31, 36, 45, 0.28));
}
"#;
