"use client";
import { Component, type ErrorInfo, type ReactNode } from "react";
import { Logo } from "@chitchat/ui";

interface Props { children: ReactNode; compact?: boolean; }
interface State { error: Error | null; }

/**
 * Top-level error boundary: catches any unhandled render or async throw
 * and shows a recoverable screen instead of a blank page.
 */
export class ErrorBoundary extends Component<Props, State> {
  constructor(props: Props) {
    super(props);
    this.state = { error: null };
  }

  static getDerivedStateFromError(error: Error): State {
    return { error };
  }

  override componentDidCatch(error: Error, info: ErrorInfo) {
    // Log to the console so it's visible in Netlify's function logs.
    console.error("[ErrorBoundary]", error, info.componentStack);
  }

  override render() {
    if (this.state.error && this.props.compact) {
      return (
        <div className="flex flex-1 flex-col items-center justify-center gap-3 p-6 text-center">
          <p className="text-sm text-muted">This panel could not be shown.</p>
          <button type="button" onClick={() => this.setState({ error: null })}
            className="rounded-full bg-fg/8 px-4 py-2 text-xs text-fg ring-1 ring-fg/12 hover:bg-fg/14">Try again</button>
        </div>
      );
    }
    if (this.state.error) {
      return (
        <div className="flex min-h-dvh items-center justify-center p-6">
          <div className="w-full max-w-md rounded-panel bg-ink-900/90 p-8 text-center ring-1 ring-fg/8">
            <Logo size={44} withName={false} className="mb-5" />
            <h1 className="text-xl font-semibold text-fg">Something went wrong</h1>
            <p className="mt-2 text-sm text-muted">
              {this.state.error.message || "An unexpected error occurred."}
            </p>
            <button
              type="button"
              onClick={() => {
                this.setState({ error: null });
                window.location.reload();
              }}
              className="mt-6 rounded-full bg-accent px-6 py-2.5 text-sm font-medium text-white hover:bg-accent-400"
            >
              Reload
            </button>
          </div>
        </div>
      );
    }
    return this.props.children;
  }
}
