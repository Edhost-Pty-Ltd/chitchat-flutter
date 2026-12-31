"use client";
// Next.js error boundary for server component errors.
import { useEffect } from "react";
import { Logo } from "@chitchat/ui";

export default function GlobalError({ error, reset }: { error: Error & { digest?: string }; reset: () => void }) {
  useEffect(() => {
    console.error("[AppError]", error);
  }, [error]);

  return (
    <div className="flex min-h-dvh items-center justify-center p-6">
      <div className="w-full max-w-md rounded-panel bg-ink-900/90 p-8 text-center ring-1 ring-fg/8">
        <Logo size={44} withName={false} className="mb-5" />
        <h1 className="text-xl font-semibold text-fg">Something went wrong</h1>
        <p className="mt-2 text-sm text-muted">
          {error.message || "An unexpected error occurred. Please try again."}
        </p>
        <button
          type="button"
          onClick={reset}
          className="mt-6 rounded-full bg-accent px-6 py-2.5 text-sm font-medium text-white hover:bg-accent-400"
        >
          Try again
        </button>
      </div>
    </div>
  );
}
