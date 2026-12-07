import React from 'react';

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
}

export class ErrorBoundary extends React.Component<ErrorBoundaryProps, ErrorBoundaryState> {
  constructor(props: ErrorBoundaryProps) {
    super(props);
    this.state = { hasError: false, error: null };
  }

  static getDerivedStateFromError(error: Error): ErrorBoundaryState {
    return { hasError: true, error };
  }

  componentDidCatch(error: Error, errorInfo: React.ErrorInfo): void {
    console.error('[ErrorBoundary] Caught rendering error:', error, errorInfo);
  }

  handleReset = (): void => {
    this.setState({ hasError: false, error: null });
    this.props.onReset?.();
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

    return (
      <div
        className={`flex items-center justify-center p-6 ${
          fullScreen ? 'min-h-screen w-full bg-[#09090d]' : 'h-full w-full min-h-[280px] bg-transparent'
        }`}
      >
        <div className="w-full max-w-md rounded-2xl border border-white/[0.08] bg-[#0d0d12] p-6 text-zinc-100 shadow-[0_20px_60px_rgba(0,0,0,0.65)]">
          <h2 className="text-base font-semibold tracking-tight text-white">{title}</h2>
          <p className="mt-1.5 text-xs leading-relaxed text-zinc-400">{description}</p>

          {this.state.error?.message && (
            <details className="mt-4 rounded-xl border border-white/[0.06] bg-white/[0.02] px-3 py-2 text-xs text-zinc-400">
              <summary className="cursor-pointer select-none font-medium text-zinc-300 hover:text-white">
                Chi tiết kỹ thuật
              </summary>
              <pre className="mt-2 max-h-36 overflow-auto whitespace-pre-wrap break-words font-mono text-[11px] text-zinc-400">
                {this.state.error.message}
              </pre>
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
