"use client";
import { useState } from "react";
import { Copy, KeyRound, Lock, LockOpen, PhoneOff, UserRoundCheck } from "lucide-react";
import { meetingUrl } from "@chitchat/config";
import { errorMessage } from "@chitchat/firebase";
import { formatAccessCode, meetingsApi, type Meeting, type MeetingPreview } from "@chitchat/meetings";
import { Button, cn } from "@chitchat/ui";

export function InfoPanel({ meetingId, preview, meeting, isHost, isOrganizer, onEnded }: {
  meetingId: string; preview: MeetingPreview; meeting: Meeting | null; isHost: boolean; isOrganizer: boolean; onEnded: () => void;
}) {
  const [copied, setCopied] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const link = meetingUrl(meetingId, typeof window !== "undefined" ? window.location.origin : undefined);
  const locked = meeting?.locked ?? preview.locked;
  const guests = meeting?.guestAccess ?? preview.guestAccess;

  const copy = async (what: string, text: string) => {
    await navigator.clipboard.writeText(text);
    setCopied(what);
    setTimeout(() => setCopied(null), 1500);
  };
  const run = async (fn: () => Promise<unknown>) => {
    setError(null);
    try { await fn(); } catch (err) { setError(errorMessage(err)); }
  };
  const invitation = `${preview.title}\n${link}${meeting?.guestAccess ? `\nAccess code: ${formatAccessCode(meeting.accessCode)}` : ""}`;

  return (
    <div className="scroll-thin flex-1 space-y-5 overflow-y-auto p-4 text-sm">
      <section className="space-y-2">
        <h3 className="text-xs font-semibold uppercase tracking-wider text-muted">Meeting link</h3>
        <div className="flex items-center gap-2 rounded-2xl bg-ink-800 p-2 pl-3">
          <span className="min-w-0 flex-1 truncate text-mist">{link}</span>
          <Button tone="secondary" className="px-3 py-1.5" onClick={() => void copy("link", link)}><Copy className="size-3.5" aria-hidden />{copied === "link" ? "Copied" : "Copy"}</Button>
        </div>
      </section>
      {meeting && meeting.guestAccess && (
        <section className="space-y-2">
          <h3 className="text-xs font-semibold uppercase tracking-wider text-muted">Access code for guests</h3>
          <div className="flex items-center gap-2 rounded-2xl bg-ink-800 p-2 pl-3">
            <KeyRound className="size-4 text-accent-300" aria-hidden />
            <span className="flex-1 font-mono tracking-[0.25em] text-white">{formatAccessCode(meeting.accessCode)}</span>
            <Button tone="secondary" className="px-3 py-1.5" onClick={() => void copy("code", meeting.accessCode)}>{copied === "code" ? "Copied" : "Copy"}</Button>
          </div>
          <Button tone="ghost" className="w-full" onClick={() => void copy("invite", invitation)}>{copied === "invite" ? "Invitation copied" : "Copy full invitation"}</Button>
        </section>
      )}
      {isHost && (
        <section className="space-y-2">
          <h3 className="text-xs font-semibold uppercase tracking-wider text-muted">Host controls</h3>
          <Toggle on={locked} icon={locked ? Lock : LockOpen} title="Lock meeting" body="Nobody new can ask to join. Invited ChitChat users can still come in." onClick={() => run(() => meetingsApi.settings(meetingId, { locked: !locked }))} />
          <Toggle on={guests} icon={UserRoundCheck} title="Allow guests" body="People without an invite can ask to join with the access code." onClick={() => run(() => meetingsApi.settings(meetingId, { guestAccess: !guests }))} />
          {meeting?.guestAccess && (
            <Button tone="ghost" className="w-full" onClick={() => run(() => meetingsApi.settings(meetingId, { rotateAccessCode: true }))}>New access code</Button>
          )}
        </section>
      )}
      {isOrganizer && (
        <Button tone="danger" className="w-full" onClick={() => {
          if (window.confirm("End the meeting for everyone? Nobody can join after this.")) void run(async () => { await meetingsApi.end(meetingId); onEnded(); });
        }}>
          <PhoneOff className="size-4" aria-hidden /> End meeting for everyone
        </Button>
      )}
      {error && <p className="text-xs text-danger" role="alert">{error}</p>}
    </div>
  );
}

function Toggle({ on, icon: Icon, title, body, onClick }: { on: boolean; icon: React.ElementType; title: string; body: string; onClick: () => void }) {
  return (
    <button type="button" role="switch" aria-checked={on} onClick={onClick} className="flex w-full items-start gap-3 rounded-2xl bg-ink-800/70 p-3 text-left transition hover:bg-ink-800">
      <Icon className="mt-0.5 size-4 text-accent-300" aria-hidden />
      <span className="flex-1">
        <span className="block font-medium text-white">{title}</span>
        <span className="block text-xs text-muted">{body}</span>
      </span>
      <span className={cn("mt-1 flex h-5 w-9 items-center rounded-full p-0.5 transition", on ? "bg-accent" : "bg-white/15")}>
        <span className={cn("size-4 rounded-full bg-white transition", on && "translate-x-4")} />
      </span>
    </button>
  );
}
