"use client";
import { useState } from "react";
import { Copy, Download, Film, KeyRound, Loader2, Lock, LockOpen, PhoneOff, RefreshCw, UserRoundCheck } from "lucide-react";
import { meetingUrl } from "@chitchat/config";
import { errorMessage } from "@chitchat/firebase";
import { formatAccessCode, meetingsApi, type Meeting, type MeetingPreview, type MeetingRecording } from "@chitchat/meetings";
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
            <span className="flex-1 font-mono tracking-[0.25em] text-fg">{formatAccessCode(meeting.accessCode)}</span>
            <Button tone="secondary" className="px-3 py-1.5" onClick={() => void copy("code", meeting.accessCode)}>{copied === "code" ? "Copied" : "Copy"}</Button>
          </div>
          <Button tone="ghost" className="w-full" onClick={() => void copy("invite", invitation)}>{copied === "invite" ? "Invitation copied" : "Copy full invitation"}</Button>
        </section>
      )}
      {isHost && <RecordingsSection meetingId={meetingId} />}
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
        <span className="block font-medium text-fg">{title}</span>
        <span className="block text-xs text-muted">{body}</span>
      </span>
      <span className={cn("mt-1 flex h-5 w-9 items-center rounded-full p-0.5 transition", on ? "bg-accent" : "bg-fg/15")}>
        <span className={cn("size-4 rounded-full bg-white transition", on && "translate-x-4")} />
      </span>
    </button>
  );
}


/** Hosts: this meeting's recordings, downloadable once LiveKit has finished the file. */
export function RecordingsSection({ meetingId }: { meetingId: string }) {
  const [list, setList] = useState<MeetingRecording[] | null>(null);
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const load = async () => {
    setBusy(true);
    setErr(null);
    try {
      setList((await meetingsApi.recordings(meetingId)).recordings);
    } catch (e) {
      setErr(errorMessage(e, "Could not load recordings."));
    } finally {
      setBusy(false);
    }
  };
  const time = (t: number | null) => (t ? new Date(t).toLocaleTimeString(undefined, { hour: "2-digit", minute: "2-digit" }) : "");
  return (
    <section className="space-y-2">
      <div className="flex items-center justify-between">
        <h3 className="flex items-center gap-1.5 text-xs font-semibold uppercase tracking-wider text-muted"><Film className="size-3.5" aria-hidden /> Recordings</h3>
        <button type="button" onClick={() => void load()} className="inline-flex items-center gap-1 rounded-full bg-fg/8 px-2.5 py-1 text-xs text-fg ring-1 ring-fg/10 hover:bg-fg/14">
          {busy ? <Loader2 className="size-3.5 animate-spin" aria-hidden /> : <RefreshCw className="size-3.5" aria-hidden />} {list ? "Refresh" : "Show"}
        </button>
      </div>
      {err && <p className="text-xs text-danger">{err}</p>}
      {list && list.length === 0 && <p className="text-xs text-muted">No recordings yet. Start one from More ⋯ in the controls.</p>}
      {list?.map((r) => (
        <div key={r.id} className="flex items-center gap-3 rounded-2xl bg-ink-800 p-3">
          <Film className="size-4 shrink-0 text-accent-300" aria-hidden />
          <div className="min-w-0 flex-1 text-xs">
            <p className="font-medium text-fg">Recording {time(r.startedAt)}{r.stoppedAt ? ` – ${time(r.stoppedAt)}` : ""}</p>
            <p className="text-muted">{r.status === "ready" ? "Ready to download" : r.status === "recording" ? "Recording now" : "Processing, refresh in a minute"}</p>
          </div>
          {r.url && (
            <a href={r.url} target="_blank" rel="noopener noreferrer" download
              className="inline-flex items-center gap-1 rounded-full bg-accent px-3 py-1.5 text-xs font-semibold text-white hover:bg-accent-400">
              <Download className="size-3.5" aria-hidden /> MP4
            </a>
          )}
        </div>
      ))}
    </section>
  );
}
