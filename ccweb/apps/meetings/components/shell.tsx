"use client";
// App frame from the reference design: icon rail on the left, content in a
// rounded navy panel.
import Link from "next/link";
import { usePathname } from "next/navigation";
import { CalendarPlus, Home, LogOut } from "lucide-react";
import { signOut, type Session } from "@chitchat/auth";
import { urls } from "@chitchat/config";
import { cn, Logo } from "@chitchat/ui";

export function Shell({ session, children }: { session: Session; children: React.ReactNode }) {
  const path = usePathname();
  const items = [
    { href: "/", icon: Home, label: "Meetings" },
    ...(session.status === "user" ? [{ href: "/new", icon: CalendarPlus, label: "New meeting" }] : []),
  ];
  return (
    <div className="flex min-h-dvh flex-col gap-2 p-2 sm:flex-row sm:gap-3 sm:p-3">
      <nav aria-label="Main" className="flex shrink-0 items-center gap-2 rounded-panel bg-ink-900/90 px-3 py-2 ring-1 ring-white/6 sm:w-16 sm:flex-col sm:px-0 sm:py-4">
        <a href={urls.website} aria-label="ChitChat website" className="mr-2 sm:mb-4 sm:mr-0">
          <Logo variant={session.status === "user" ? session.app : "messenger"} size={36} withName={false} />
        </a>
        {items.map((it) => (
          <Link
            key={it.href}
            href={it.href}
            aria-label={it.label}
            title={it.label}
            className={cn(
              "flex size-11 items-center justify-center rounded-2xl transition",
              path === it.href ? "bg-accent text-white shadow-glow" : "text-muted hover:bg-white/8 hover:text-white",
            )}
          >
            <it.icon className="size-5" aria-hidden />
          </Link>
        ))}
        {session.status === "user" && (
          <button
            type="button"
            onClick={() => void signOut()}
            aria-label="Sign out"
            title="Sign out"
            className="ml-auto flex size-11 sm:ml-0 sm:mt-auto items-center justify-center rounded-2xl text-muted transition hover:bg-white/8 hover:text-white"
          >
            <LogOut className="size-5" aria-hidden />
          </button>
        )}
      </nav>
      <main className="scroll-thin flex-1 overflow-y-auto rounded-panel bg-ink-900/70 p-5 ring-1 ring-white/6 sm:p-10">{children}</main>
    </div>
  );
}

export function FullScreenMessage({ title, body, children }: { title: string; body?: string; children?: React.ReactNode }) {
  return (
    <div className="flex min-h-dvh items-center justify-center p-6">
      <div className="w-full max-w-md rounded-panel bg-ink-900/90 p-8 text-center ring-1 ring-white/8">
        <Logo size={44} withName={false} className="mb-5" />
        <h1 className="text-xl font-semibold text-white">{title}</h1>
        {body && <p className="mt-2 text-sm text-muted">{body}</p>}
        {children && <div className="mt-6 flex flex-wrap justify-center gap-3">{children}</div>}
      </div>
    </div>
  );
}
