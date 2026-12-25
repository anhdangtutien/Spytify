import React from 'react';
import { invoke } from '@tauri-apps/api/core';

interface ErrorBoundaryProps {
  children: React.ReactNode;
  title?: string;
  description?: string;
  resetLabel?: string;
  onReset?: () => void;
  fullScreen?: boolean;
}

interface ErrorBoundaryState {
  hasError: boolean;
  error: Error | null;
  componentStack: string;
  copied: boolean;
}

const CHUNK_LOAD_ERROR_PATTERN =
  /dynamically imported module|Importing a module script|Loading chunk|load failed|Failed to fetch/i;

function isNativeRuntime(): boolean {
  if (typeof window === 'undefined') return false;
  const w = window as unknown as { __TAURI_INTERNALS__?: unknown; __TAURI_WEB_SHIM__?: unknown };
  return Boolean(w.__TAURI_INTERNALS__) && !w.__TAURI_WEB_SHIM__;
}

function formatErrorReport(error: Error | null, componentStack: string): string {
  if (!error) return componentStack;
  return [
    `${error.name || 'Error'}: ${error.message || '(no message)'}`,
    error.stack || '',
    componentStack ? `Component stack:${componentStack}` : '',
  ]
    .filter(Boolean)
    .join('\n');
}

export class ErrorBoundary extends React.Component<ErrorBoundaryProps, ErrorBoundaryState> {
  private copiedTimer: number | null = null;

  constructor(props: ErrorBoundaryProps) {
    super(props);
    this.state = { hasError: false, error: null, componentStack: '', copied: false };
  }

  static getDerivedStateFromError(error: Error): ErrorBoundaryState {
    return { hasError: true, error, componentStack: '', copied: false };
  }

  componentDidCatch(error: Error, errorInfo: React.ErrorInfo): void {
    const componentStack = errorInfo?.componentStack || '';
    console.error('[ErrorBoundary] Caught rendering error:', error, errorInfo);
    this.setState({ componentStack });
    // Persist the crash to %APPDATA%\snutify\frontend-errors.log so it can be
    // reported without opening DevTools. Silent no-op in the browser build.
    if (isNativeRuntime()) {
      void invoke('log_frontend_error', {
        message: `${error?.name || 'Error'}: ${error?.message || ''}`.slice(0, 4000),
        detail: formatErrorReport(error, componentStack).slice(0, 16000),
      }).catch(() => {});
    }
  }

  componentWillUnmount(): void {
    if (this.copiedTimer !== null) window.clearTimeout(this.copiedTimer);
  }

  handleReset = (): void => {
    // A failed dynamic import cannot recover by re-rendering the same chunk.
    if (CHUNK_LOAD_ERROR_PATTERN.test(this.state.error?.message || '')) {
      window.location.reload();
      return;
    }
    this.setState({ hasError: false, error: null, componentStack: '', copied: false });
    this.props.onReset?.();
  };

  handleCopy = async (): Promise<void> => {
    const text = formatErrorReport(this.state.error, this.state.componentStack);
    try {
      await navigator.clipboard.writeText(text);
      this.setState({ copied: true });
      if (this.copiedTimer !== null) window.clearTimeout(this.copiedTimer);
      this.copiedTimer = window.setTimeout(() => this.setState({ copied: false }), 2000);
    } catch {
      // Clipboard unavailable; the details are still visible below.
    }
  };

  render(): React.ReactNode {
    if (!this.state.hasError) {
      return this.props.children;
    }

    const {
      title = 'Đã xảy ra sự cố hiển thị',
      description = 'Thành phần này gặp lỗi ngoài ý muốn. Bạn có thể thử tải lại mà không cần tắt toàn bộ ứng dụng.',
      resetLabel = 'Thử tải lại',
      fullScreen = false,
    } = this.props;

    const report = formatErrorReport(this.state.error, this.state.componentStack);

    return (
      <div
        className={`flex items-center justify-center p-6 ${
          fullScreen ? 'min-h-screen w-full bg-[#09090d]' : 'h-full w-full min-h-[280px] bg-transparent'
        }`}
      >
        <div className="w-full max-w-md rounded-2xl border border-white/[0.08] bg-[#0d0d12] p-6 text-zinc-100 shadow-[0_20px_60px_rgba(0,0,0,0.65)]">
          <h2 className="text-base font-semibold tracking-tight text-white">{title}</h2>
          <p className="mt-1.5 text-xs leading-relaxed text-zinc-400">{description}</p>

          {report && (
            <details className="mt-4 rounded-xl border border-white/[0.06] bg-white/[0.02] px-3 py-2 text-xs text-zinc-400">
              <summary className="cursor-pointer select-none font-medium text-zinc-300 hover:text-white">
                Chi tiết kỹ thuật
              </summary>
              <pre className="mt-2 max-h-40 overflow-auto whitespace-pre-wrap break-words font-mono text-[11px] text-zinc-400">
                {report}
              </pre>
              <div className="mt-2 flex items-center justify-between gap-2">
                <span className="text-[10px] leading-tight text-zinc-500">
                  Lỗi được lưu vào %APPDATA%\snutify\frontend-errors.log
                </span>
                <button
                  type="button"
                  onClick={this.handleCopy}
                  className="shrink-0 rounded-lg border border-white/[0.1] bg-white/[0.04] px-2 py-1 text-[11px] font-medium text-zinc-300 transition-colors hover:bg-white/[0.08] hover:text-white cursor-pointer"
                >
                  {this.state.copied ? 'Đã sao chép' : 'Sao chép chi tiết'}
                </button>
              </div>
            </details>
          )}

          <div className="mt-5 flex items-center gap-2.5">
            <button
              type="button"
              onClick={this.handleReset}
              className="rounded-xl bg-white px-3.5 py-2 text-xs font-semibold text-zinc-950 transition-colors hover:bg-zinc-200 cursor-pointer"
            >
              {resetLabel}
            </button>
            <button
              type="button"
              onClick={() => window.location.reload()}
              className="rounded-xl border border-white/[0.1] bg-white/[0.04] px-3.5 py-2 text-xs font-medium text-zinc-300 transition-colors hover:bg-white/[0.08] hover:text-white cursor-pointer"
            >
              Tải lại trang
            </button>
          </div>
        </div>
      </div>
    );
  }
}
