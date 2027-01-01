"use client";
import { useCallback, useEffect, useRef, useState } from "react";
import { Hand, ImagePlus, Mic, MicOff, RotateCcw, Send, ShieldCheck, Smartphone, UserRound, Video, VideoOff } from "lucide-react";
import { requestOtp, verifyOtp, signOut, type OtpChallenge, type Session } from "@chitchat/auth";
import { errorMessage } from "@chitchat/firebase";
import { GUEST_AVATARS, initials, uploadGuestAvatar, useProfile, type MeetingPreview, type Profile } from "@chitchat/meetings";
import { Badge, Button, Card, Logo, cn } from "@chitchat/ui";

export interface DeviceChoices { audio: boolean; video: boolean; }

const field = "w-full rounded-2xl bg-ink-800 px-4 py-3 text-sm text-fg ring-1 ring-fg/10 placeholder:text-muted focus:outline-none focus:ring-accent";

// ── Lobby ─────────────────────────────────────────────────────────────────────

export function Lobby({ meetingId, preview, session, choices, onChoices, error, notice, onJoinInvited, onRejoin, onRequest, onGuest }: {
  meetingId: string;
  preview: MeetingPreview;
  session: Session;
  choices: DeviceChoices;
  onChoices: (c: DeviceChoices) => void;
  error: string | null;
  notice?: string | null;
  onJoinInvited: () => void;
  onRejoin: () => void;
  onRequest: (accessCode: string, displayName?: string) => Promise<void>;
  onGuest: (displayName: string, avatar?: string) => Promise<void>;
}) {
  const [guestMode, setGuestMode] = useState(false);
  const isUser = session.status === "user";
  const profile = useProfile(isUser ? session.uid : null);
  const variant = preview.organizerApp === "business" ? "business" : "messenger";
  const when = new Date(preview.startsAt);

  // Once signed in via OTP, automatically call onRequest so flow.tsx
  // re-fetches the preview and routes us in as host/invitee.
  const didAutoJoin = useRef(false);
  useEffect(() => {
    if (isUser && !didAutoJoin.current && !preview.invited && !preview.isHost) {
      // Just signed in — trigger requestJoin which will re-fetch preview
      didAutoJoin.current = true;
      void onRequest("", undefined);
    }
  }, [isUser, preview.invited, preview.isHost, onRequest]);

  let action: React.ReactNode;

  if (preview.myState === "denied") {
    action = (
      <div className="space-y-3">
        <StatusNote>A host declined your request to join. You can ask again.</StatusNote>
        <Button className="w-full" onClick={() => void onRequest("", undefined)}><RotateCcw className="size-4" aria-hidden /> Ask again</Button>
      </div>
    );
  } else if (preview.myState === "removed") {
    action = (
      <div className="space-y-3">
        <StatusNote>A host removed you from this meeting. You can ask to join again.</StatusNote>
        <Button className="w-full" onClick={() => void onRequest("", undefined)}><RotateCcw className="size-4" aria-hidden /> Ask to rejoin</Button>
      </div>
    );
  } else if (preview.myState === "admitted" || preview.invited) {
    action = (
      <Button className="w-full" onClick={preview.myState === "admitted" ? onRejoin : onJoinInvited}>
        <Video className="size-4" aria-hidden /> {preview.isHost ? "Start meeting" : "Join now"}
      </Button>
    );
  } else if (preview.locked) {
    action = <StatusNote>The host locked this meeting. Nobody new can join right now.</StatusNote>;
  } else if (isUser) {
    // Signed-in user who is not an invitee — knock them in.
    action = (
      <Button className="w-full" onClick={() => void onRequest("", undefined)}>
        <Hand className="size-4" aria-hidden /> Ask to join
      </Button>
    );
  } else if (guestMode) {
    action = (
      <GuestForm
        meetingId={meetingId}
        uid={session.status === "guest" ? session.uid : null}
        onBack={() => setGuestMode(false)}
        onSubmit={onGuest}
      />
    );
  } else {
    // Not signed in — show phone OTP form so we can identify them.
    action = (
      <div className="space-y-4">
        <OtpSignInForm
          onSignedIn={() => {
            // onRequest will be called by the useEffect above once isUser becomes true.
          }}
        />
        <div className="flex items-center gap-3 text-xs text-muted">
          <span className="h-px flex-1 bg-fg/10" /> or <span className="h-px flex-1 bg-fg/10" />
        </div>
        <button
          type="button"
          onClick={() => setGuestMode(true)}
          className="flex w-full items-center justify-center gap-2 rounded-2xl bg-fg/8 py-3 text-sm font-semibold text-fg ring-1 ring-fg/12 transition hover:bg-fg/14"
        >
          <UserRound className="size-4" aria-hidden /> Continue as a guest
        </button>
      </div>
    );
  }

  return (
    <div className="flex min-h-dvh items-center justify-center p-3 sm:p-8">
      <div className="grid w-full max-w-5xl gap-6 lg:grid-cols-[1.4fr_1fr]">
        <DevicePreview
          choices={choices}
          onChoices={onChoices}
          name={isUser ? (profile?.displayName ?? "You") : "Guest"}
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
            <a href={`chitchat://meet/${encodeURIComponent(meetingId)}`}
              className="mt-4 flex items-center justify-center gap-2 text-xs text-muted hover:text-fg">
              <Smartphone className="size-3.5" aria-hidden /> Open in the ChitChat app instead
            </a>
          )}
          {error && <p className="mt-3 text-sm text-danger" role="alert">{error}</p>}
        </Card>
      </div>
    </div>
  );
}

// ── Phone OTP sign-in form ────────────────────────────────────────────────────
// Full verification: phone → code sent to ChitChat Alerts → enter code → signed in.
// Once signed in, the parent detects session.status === "user" and routes correctly.

type OtpStep = "phone" | "code";

export function OtpSignInForm({ onSignedIn, submitLabel = "Verify and join" }: { onSignedIn: () => void | Promise<void>; submitLabel?: string }) {
  const [step, setStep] = useState<OtpStep>("phone");
  const [phone, setPhone] = useState("");
  const [code, setCode] = useState("");
  const [challenge, setChallenge] = useState<OtpChallenge | null>(null);
  const [busy, setBusy] = useState(false);
  const [otpError, setOtpError] = useState<string | null>(null);
  const [secondsLeft, setSecondsLeft] = useState(0);

  const startTimer = useCallback((s: number) => {
    setSecondsLeft(s);
    const id = setInterval(() => setSecondsLeft((prev) => {
      if (prev <= 1) { clearInterval(id); return 0; }
      return prev - 1;
    }), 1000);
  }, []);

  const sendCode = async (e: React.FormEvent) => {
    e.preventDefault();
    if (busy) return;
    setBusy(true);
    setOtpError(null);
    try {
      const ch = await requestOtp(phone.trim());
      setChallenge(ch);
      setStep("code");
      startTimer(ch.resendAfterSeconds);
    } catch (err) {
      setOtpError(errorMessage(err, "Could not send the code. Check the number and try again."));
    } finally {
      setBusy(false);
    }
  };

  const verifyCode = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!challenge || busy) return;
    setBusy(true);
    setOtpError(null);
    try {
      await verifyOtp(challenge, code.trim());
      // Firebase Auth state updates → session.status becomes "user" →
      // parent Lobby re-renders → useEffect triggers onRequest → into room.
      await onSignedIn();
    } catch (err) {
      setOtpError(errorMessage(err, "Incorrect code. Please try again."));
      setCode("");
    } finally {
      setBusy(false);
    }
  };

  const resend = async () => {
    if (!challenge || busy || secondsLeft > 0) return;
    setBusy(true);
    try {
      const ch = await requestOtp(challenge.phone);
      setChallenge(ch);
      startTimer(ch.resendAfterSeconds);
      setOtpError(null);
    } catch (err) {
      setOtpError(errorMessage(err));
    } finally {
      setBusy(false);
    }
  };

  if (step === "phone") {
    return (
      <form onSubmit={sendCode} className="space-y-3">
        <div>
          <label htmlFor="meet-phone" className="mb-1.5 block text-xs text-muted">
            Your ChitChat phone number
          </label>
          <input
            id="meet-phone"
            type="tel"
            className={field}
            placeholder="+27 XX XXX XXXX"
            value={phone}
            onChange={(e) => setPhone(e.target.value)}
            autoComplete="tel"
            required
            autoFocus
          />
        </div>
        {otpError && <p className="text-sm text-danger">{otpError}</p>}
        <button
          type="submit"
          disabled={busy || !phone.trim()}
          className="flex w-full items-center justify-center gap-2 rounded-2xl bg-accent py-3 text-sm font-semibold text-white transition hover:bg-accent-400 disabled:opacity-50"
        >
          <Send className="size-4" aria-hidden /> {busy ? "Sending…" : "Send verification code"}
        </button>
        <p className="text-center text-xs text-muted">
          A 6-digit code will appear in your ChitChat Alerts.
        </p>
      </form>
    );
  }

  return (
    <form onSubmit={verifyCode} className="space-y-3">
      <div>
        <label htmlFor="meet-code" className="mb-1.5 block text-xs text-muted">
          6-digit code from ChitChat Alerts
        </label>
        <input
          id="meet-code"
          type="text"
          inputMode="numeric"
          pattern="\d{6}"
          maxLength={6}
          className={`${field} font-mono text-center text-2xl tracking-[0.5em]`}
          placeholder="• • • • • •"
          value={code}
          onChange={(e) => setCode(e.target.value.replace(/\D/g, "").slice(0, 6))}
          autoComplete="one-time-code"
          required
          autoFocus
        />
      </div>
      {otpError && <p className="text-sm text-danger">{otpError}</p>}
      <button
        type="submit"
        disabled={busy || code.length !== 6}
        className="flex w-full items-center justify-center gap-2 rounded-2xl bg-accent py-3 text-sm font-semibold text-white transition hover:bg-accent-400 disabled:opacity-50"
      >
        <ShieldCheck className="size-4" aria-hidden /> {busy ? "Verifying…" : submitLabel}
      </button>
      <div className="flex items-center justify-between text-xs text-muted">
        <button type="button" onClick={() => { setStep("phone"); setCode(""); setOtpError(null); }} className="hover:text-fg">
          ← Wrong number?
        </button>
        {secondsLeft > 0 ? (
          <span>Resend in {secondsLeft}s</span>
        ) : (
          <button type="button" onClick={() => void resend()} disabled={busy} className="hover:text-fg">
            Resend code
          </button>
        )}
      </div>
    </form>
  );
}

// ── Guest form ────────────────────────────────────────────────────────────────
function GuestForm({ meetingId, uid, onBack, onSubmit }: {
  meetingId: string; uid: string | null; onBack: () => void;
  onSubmit: (displayName: string, avatar?: string) => Promise<void>;
}) {
  const [first, setFirst] = useState("");
  const [last, setLast] = useState("");
  const [presetId, setPresetId] = useState<string>(GUEST_AVATARS[0]!.id);
  const [file, setFile] = useState<File | null>(null);
  const [preview, setPreview] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const pick = (f: File | undefined) => {
    if (!f) return;
    if (!f.type.startsWith("image/") || f.size > 2 * 1024 * 1024) {
      setErr("Choose an image smaller than 2 MB.");
      return;
    }
    setErr(null);
    if (preview) URL.revokeObjectURL(preview);
    setFile(f);
    setPreview(URL.createObjectURL(f));
  };
  const submit = async (e: React.FormEvent) => {
    e.preventDefault();
    if (busy) return;
    setBusy(true);
    setErr(null);
    try {
      let avatar = `preset:${presetId}`;
      if (file && uid) avatar = await uploadGuestAvatar(meetingId, uid, file);
      await onSubmit(`${first.trim()} ${last.trim()}`.trim(), avatar);
    } catch (e2) {
      setErr(errorMessage(e2, "Could not join. Please try again."));
    } finally {
      setBusy(false);
    }
  };
  return (
    <form onSubmit={submit} className="space-y-4">
      <div className="grid grid-cols-2 gap-3">
        <input className={field} placeholder="First name" value={first} onChange={(e) => setFirst(e.target.value)}
          maxLength={30} autoComplete="given-name" required autoFocus aria-label="First name" />
        <input className={field} placeholder="Surname" value={last} onChange={(e) => setLast(e.target.value)}
          maxLength={29} autoComplete="family-name" required aria-label="Surname" />
      </div>
      <div>
        <p className="mb-2 text-xs text-muted">Pick an avatar or upload your own</p>
        <div className="flex flex-wrap items-center gap-2">
          {GUEST_AVATARS.map((a) => (
            <button
              key={a.id}
              type="button"
              onClick={() => { setPresetId(a.id); setFile(null); }}
              aria-label={`Avatar ${a.id}`}
              aria-pressed={!file && presetId === a.id}
              style={{ backgroundImage: `linear-gradient(135deg, ${a.from}, ${a.to})` }}
              className={cn("flex size-11 items-center justify-center rounded-full text-xl transition",
                !file && presetId === a.id ? "ring-2 ring-accent ring-offset-2 ring-offset-ink-900" : "opacity-80 hover:opacity-100")}
            >
              {a.emoji}
            </button>
          ))}
          {uid && (
            <label
              className={cn("flex size-11 cursor-pointer items-center justify-center overflow-hidden rounded-full bg-fg/8 text-muted ring-1 ring-fg/15 hover:text-fg",
                file && "ring-2 ring-accent")}
              title="Upload your own"
            >
              {preview ? (
                // eslint-disable-next-line @next/next/no-img-element
                <img src={preview} alt="Your avatar" className="size-full object-cover" />
              ) : (
                <ImagePlus className="size-5" aria-hidden />
              )}
              <input type="file" accept="image/*" className="sr-only" onChange={(e) => pick(e.target.files?.[0])} />
            </label>
          )}
        </div>
      </div>
      {err && <p className="text-sm text-danger" role="alert">{err}</p>}
      <button
        type="submit"
        disabled={busy || !first.trim() || !last.trim()}
        className="flex w-full items-center justify-center gap-2 rounded-2xl bg-accent py-3 text-sm font-semibold text-white transition hover:bg-accent-400 disabled:opacity-50"
      >
        <Hand className="size-4" aria-hidden /> {busy ? "Asking to join…" : "Ask to join"}
      </button>
      <button type="button" onClick={onBack} className="w-full text-xs text-muted hover:text-fg">
        ← Sign in with my phone number instead
      </button>
    </form>
  );
}

// ── Small components ──────────────────────────────────────────────────────────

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
    // eslint-disable-next-line @next/next/no-img-element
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
