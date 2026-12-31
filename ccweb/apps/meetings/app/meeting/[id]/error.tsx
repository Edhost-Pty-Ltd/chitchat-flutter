"use client";
import { useEffect } from "react";
import Link from "next/link";
import { Logo } from "@chitchat/ui";

export default function MeetingError({ error, reset }: { error: Error & { digest?: string }; reset: () => void }) {
  useEffect(() => {
    console.error("[MeetingError]", error);
  }, [error]);

  return (
    <div className="flex min-h-dvh items-center justify-center p-6">
      <div className="w-full max-w-md rounded-panel bg-ink-900/90 p-8 text-center ring-1 ring-fg/8">
        <Logo size={44} withName={false} className="mb-5" />
        <h1 className="text-xl font-semibold text-fg">Something went wrong</h1>
        <p className="mt-2 text-sm text-muted">
          {error.message || "The meeting could not be loaded. Please try again."}
        </p>
        <div className="mt-6 flex flex-wrap justify-center gap-3">
          <button
            type="button"
            onClick={reset}
            className="rounded-full bg-accent px-6 py-2.5 text-sm font-medium text-white hover:bg-accent-400"
          >
            Try again
          </button>
          <Link href="/" className="rounded-full bg-fg/8 px-6 py-2.5 text-sm text-fg ring-1 ring-fg/12 hover:bg-fg/14">
            Back to meetings
          </Link>
        </div>
      </div>
    </div>
  );
}
