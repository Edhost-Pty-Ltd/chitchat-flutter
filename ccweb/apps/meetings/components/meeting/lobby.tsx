"use client";
// Pre-join: camera and microphone check, then join.
// Anyone with the link types their name and asks to join — the organizer
// admits them from the waiting room. Only the organizer needs a ChitChat
// session (they arrive via #signin= from the app).
import { useEffect, useRef, useState } from "react";
import { Mic, MicOff, Video, VideoOff, Smartphone } from "lucide-react";
import { signOut, type Session } from "@chitchat/auth";
import { initials, useProfile, type MeetingPreview, type Profile } from "@chitchat/meetings";
import { Badge, Button, Card, Logo, cn } from "@chitchat/ui";

export interface DeviceChoices {
  audio: boolean;
  video: boolean;
}

const field = "w-full rounded-2xl bg-ink-800 px-4 py-3 text-sm text-fg ring-1 ring-fg/10 placeholder:text-muted focus:outline-none focus:ring-accent";

export function Lobby({ meetingId, preview, session, choices, onChoices, error, notice, onJoinInvited, onRejoin, onRequest }: {
  meetingId: string;
  preview: MeetingPreview;
  session: Session;
  choices: DeviceChoices;
  onChoices: (c: DeviceChoices) => void;
  error: string | null;
  notice?: string | null;
  onJoinInvited: () => void;
  onRejoin: () => void;
  /** Code + optional name → joins immediately if code is correct. */
  onRequest: (accessCode: string, displayName?: string) => Promise<void>;
}) {
  const isUser = session.status === "user";
  const profile = useProfile(isUser ? session.uid : null);
  const [name, setName] = useState("");
  const [code, setCode] = useState("");
  const [busy, setBusy] = useState(false);
  const when = new Date(preview.startsAt);
  const variant = preview.organizerApp === "business" ? "business" : "messenger";

  const submit = async (e: React.FormEvent) => {
    e.preventDefault();
    setBusy(true);
    await onRequest(code.replace(/[\s-]/g, "").toUpperCase(), isUser ? undefined : name.trim());
    setBusy(false);
  };

  // Decide what action to show.
  let action: React.ReactNode;

  if (preview.myState === "denied") {
    action = <StatusNote>A host declined your request to join.</StatusNote>;
  } else if (preview.myState === "removed") {
    action = <StatusNote>A host removed you from this meeting.</StatusNote>;
  } else if (preview.myState === "admitted" || preview.invited) {
    // Invited ChitChat user or already admitted — go straight in.
    action = (
      <Button className="w-full" onClick={preview.myState === "admitted" ? onRejoin : onJoinInvited}>
        {preview.isHost ? "Start meeting" : "Join now"}
      </Button>
    );
  } else if (preview.locked) {
    action = <StatusNote>The host locked this meeting. Nobody new can join right now.</StatusNote>;
  } else {
    // Anyone with the access code joins immediately.
    action = (
      <form onSubmit={submit} className="space-y-3">
        {!isUser && (
          <div>
            <label htmlFor="name" className="mb-1.5 block text-xs text-muted">Your name</label>
            <input
              id="name"
              className={field}
              maxLength={60}
              required
              value={name}
              onChange={(e) => setName(e.target.value)}
              autoComplete="name"
              placeholder="Enter your name"
            />
          </div>
        )}
        <div>
          <label htmlFor="code" className="mb-1.5 block text-xs text-muted">Meeting code</label>
          <input
            id="code"
            className={cn(field, "font-mono uppercase tracking-[0.3em]")}
            required
            maxLength={12}
            value={code}
            onChange={(e) => setCode(e.target.value)}
            placeholder="XXXX-XXXX"
            autoComplete="off"
            spellCheck={false}
          />
        </div>
        <Button type="submit" className="w-full" disabled={busy}>
          {busy ? "Joining…" : "Join now"}
        </Button>
      </form>
    );
  }

  return (
    <div className="flex min-h-dvh items-center justify-center p-3 sm:p-8">
      <div className="grid w-full max-w-5xl gap-6 lg:grid-cols-[1.4fr_1fr]">
        <DevicePreview
          choices={choices}
          onChoices={onChoices}
          name={isUser ? (profile?.displayName ?? "You") : name || "Guest"}
          photoUrl={profile?.photoUrl ?? null}
        />
        <Card className="flex flex-col justify-center p-6 sm:p-8">
          <Logo variant={variant} size={36} />
          <Badge className="mt-6 w-fit">{preview.status === "active" ? "Live now" : "Scheduled"}</Badge>
          <h1 className="mt-3 text-2xl font-semibold text-fg">{preview.title}</h1>
          <p className="mt-1 text-sm text-muted">
            Hosted by {preview.organizerName} ·{" "}
            {when.toLocaleDateString(undefined, { weekday: "short", day: "numeric", month: "short" })},{" "}
            {when.toLocaleTimeString(undefined, { hour: "2-digit", minute: "2-digit" })}
          </p>
          {notice && (
            <p className="mt-5 rounded-2xl bg-warning/10 p-3 text-xs text-warning ring-1 ring-warning/30" role="status">
              {notice}
            </p>
          )}
          {isUser && profile && <JoiningAs profile={profile} />}
          <div className="mt-6">{action}</div>
          {!isUser && (
            <a
              href={`chitchat://meet/${encodeURIComponent(meetingId)}`}
              className="mt-4 flex items-center justify-center gap-2 text-xs text-muted hover:text-fg"
            >
              <Smartphone className="size-3.5" aria-hidden /> Open in the ChitChat app instead
            </a>
          )}
          {error && <p className="mt-3 text-sm text-danger" role="alert">{error}</p>}
        </Card>
      </div>
    </div>
  );
}

function StatusNote({ children }: { children: React.ReactNode }) {
  return (
    <p className="rounded-2xl bg-ink-800/70 p-4 text-sm text-muted ring-1 ring-fg/10">{children}</p>
  );
}

function JoiningAs({ profile }: { profile: Profile }) {
  return (
    <div className="mt-6 flex items-center gap-3 rounded-2xl bg-gradient-to-r from-accent/20 to-ink-800 p-3 ring-1 ring-accent/25">
      <Avatar name={profile.displayName} url={profile.photoUrl} size="size-11" />
      <div className="min-w-0 flex-1">
        <p className="text-[11px] uppercase tracking-wider text-accent-300">Joining as</p>
        <p className="truncate font-medium text-fg">{profile.displayName}</p>
      </div>
      <button
        type="button"
        onClick={() => void signOut().then(() => window.location.reload())}
        className="rounded-full px-3 py-1.5 text-xs text-muted hover:bg-fg/8 hover:text-fg"
      >
        Not you?
      </button>
    </div>
  );
}

export function Avatar({ name, url, size = "size-10", className }: {
  name: string; url: string | null; size?: string; className?: string;
}) {
  return url ? (
    // eslint-disable-next-line @next/next/no-img-element -- Firebase Storage URL with a token
    <img src={url} alt="" className={cn(size, "shrink-0 rounded-full object-cover ring-2 ring-fg/10", className)} />
  ) : (
    <span className={cn(size, "flex shrink-0 items-center justify-center rounded-full bg-accent/25 font-semibold text-accent-300", className)}>
      {initials(name)}
    </span>
  );
}

function DevicePreview({ choices, onChoices, name, photoUrl }: {
  choices: DeviceChoices; onChoices: (c: DeviceChoices) => void; name: string; photoUrl: string | null;
}) {
  const video = useRef<HTMLVideoElement>(null);
  const [blocked, setBlocked] = useState(false);

  useEffect(() => {
    if (!choices.video) return;
    let stream: MediaStream | null = null;
    let cancelled = false;
    navigator.mediaDevices?.getUserMedia({ video: true })
      .then((s) => {
        if (cancelled) return s.getTracks().forEach((t) => t.stop());
        stream = s;
        setBlocked(false);
        if (video.current) video.current.srcObject = s;
      })
      .catch(() => setBlocked(true));
    return () => {
      cancelled = true;
      stream?.getTracks().forEach((t) => t.stop());
    };
  }, [choices.video]);

  return (
    <div className="relative aspect-video overflow-hidden rounded-panel bg-ink-850 ring-1 ring-fg/8">
      {choices.video && !blocked ? (
        <video ref={video} autoPlay playsInline muted className="size-full -scale-x-100 object-cover" />
      ) : (
        <div className="flex size-full items-center justify-center">
          <Avatar name={name} url={photoUrl} size="size-24" className="text-3xl" />
        </div>
      )}
      {blocked && choices.video && (
        <p className="absolute inset-x-0 top-4 mx-auto w-fit rounded-full bg-night/80 px-4 py-2 text-xs text-warning">
          Camera blocked. Allow it in your browser settings.
        </p>
      )}
      <div className="absolute inset-x-0 bottom-4 flex justify-center gap-3">
        <RoundToggle on={choices.audio} onClick={() => onChoices({ ...choices, audio: !choices.audio })} onIcon={Mic} offIcon={MicOff} label="microphone" />
        <RoundToggle on={choices.video} onClick={() => onChoices({ ...choices, video: !choices.video })} onIcon={Video} offIcon={VideoOff} label="camera" />
      </div>
    </div>
  );
}

export function RoundToggle({ on, onClick, onIcon: On, offIcon: Off, label }: {
  on: boolean; onClick: () => void; onIcon: React.ElementType; offIcon: React.ElementType; label: string;
}) {
  return (
    <button
      type="button"
      onClick={onClick}
      aria-pressed={on}
      aria-label={`${on ? "Turn off" : "Turn on"} ${label}`}
      className={cn(
        "flex size-12 items-center justify-center rounded-full transition",
        on ? "bg-night/55 text-white ring-1 ring-white/15 backdrop-blur hover:bg-night/75" : "bg-danger text-white hover:brightness-110",
      )}
    >
      {on ? <On className="size-5" aria-hidden /> : <Off className="size-5" aria-hidden />}
    </button>
  );
}
