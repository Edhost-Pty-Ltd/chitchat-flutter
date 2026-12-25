"use client";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { useMemo, useState } from "react";
import { ArrowRight, CalendarClock, Copy, LogIn, Video, Zap } from "lucide-react";
import { useSession } from "@chitchat/auth";
import { meetingUrl } from "@chitchat/config";
import { errorMessage } from "@chitchat/firebase";
import { formatAccessCode, isOpen, meetingsApi, statusLabel, useMyMeetings, type Meeting } from "@chitchat/meetings";
import { Badge, Button, Card, cn } from "@chitchat/ui";
import { parseMeetingInput } from "@/lib/meeting-link";
import { Shell } from "./shell";

export function Home() {
  const session = useSession();
  const router = useRouter();
  const [joinInput, setJoinInput] = useState("");
  const [joinError, setJoinError] = useState<string | null>(null);
  const [starting, setStarting] = useState(false);
  const [startError, setStartError] = useState<string | null>(null);
  const uid = session.status === "user" ? session.uid : null;
  const meetings = useMyMeetings(uid);

  const join = (e: React.FormEvent) => {
    e.preventDefault();
    const id = parseMeetingInput(joinInput);
    if (!id) return setJoinError("Paste a ChitChat meeting link or meeting ID.");
    router.push(`/meeting/${id}`);
  };

  const startInstant = async () => {
    setStarting(true);
    setStartError(null);
    try {
      const { meetingId } = await meetingsApi.create({ title: "Instant meeting", instant: true, durationMinutes: 60, guestAccess: true });
      router.push(`/meeting/${meetingId}`);
    } catch (err) {
      setStartError(errorMessage(err, "Could not start the meeting."));
      setStarting(false);
    }
  };

  return (
    <Shell session={session}>
      <div className="mx-auto max-w-5xl">
        <header className="mb-10">
          <Badge className="mb-4">ChitChat Meetings</Badge>
          <h1 className="text-3xl font-semibold tracking-tight text-white sm:text-4xl">
            {session.status === "user" ? "Your meetings" : "Join or host a meeting"}
          </h1>
          <p className="mt-2 text-muted">
            {session.status === "user"
              ? "Start a meeting now, schedule one, or join with a link."
              : "Have a link? Join as a guest. ChitChat users can sign in with their phone to host."}
          </p>
        </header>

        <div className="grid gap-5 md:grid-cols-2">
          <Card>
            <h2 className="flex items-center gap-2 font-semibold text-white"><Video className="size-5 text-accent-300" aria-hidden /> Join a meeting</h2>
            <form onSubmit={join} className="mt-4 flex gap-2">
              <label htmlFor="join" className="sr-only">Meeting link or ID</label>
              <input
                id="join"
                value={joinInput}
                onChange={(e) => { setJoinInput(e.target.value); setJoinError(null); }}
                placeholder="Paste a meeting link or ID"
                className="min-w-0 flex-1 rounded-full bg-ink-800 px-4 py-2.5 text-sm text-white ring-1 ring-white/10 placeholder:text-muted focus:outline-none focus:ring-accent"
              />
              <Button type="submit" aria-label="Join"><ArrowRight className="size-4" aria-hidden /></Button>
            </form>
            {joinError && <p className="mt-2 text-sm text-danger" role="alert">{joinError}</p>}
          </Card>

          {session.status === "user" ? (
            <Card>
              <h2 className="font-semibold text-white">Host</h2>
              <div className="mt-4 flex flex-wrap gap-2">
                <Button onClick={() => void startInstant()} disabled={starting}>
                  <Zap className="size-4" aria-hidden /> {starting ? "Starting…" : "Start now"}
                </Button>
                <Link href="/new" className="inline-flex items-center gap-2 rounded-full bg-white/8 px-5 py-2.5 text-sm font-medium text-white ring-1 ring-white/12 hover:bg-white/14">
                  <CalendarClock className="size-4" aria-hidden /> Schedule
                </Link>
              </div>
              {startError && <p className="mt-2 text-sm text-danger" role="alert">{startError}</p>}
              <p className="mt-3 text-xs text-muted">Instant meetings allow guests with the access code. You admit them from the waiting room.</p>
            </Card>
          ) : (
            <Card>
              <h2 className="font-semibold text-white">ChitChat user?</h2>
              <p className="mt-2 text-sm text-muted">Sign in with your phone to host meetings and see the ones you were invited to.</p>
              <Link href="/signin" className="mt-4 inline-flex items-center gap-2 rounded-full bg-accent px-5 py-2.5 text-sm font-medium text-white shadow-glow hover:bg-accent-400">
                <LogIn className="size-4" aria-hidden /> Sign in with QR code
              </Link>
            </Card>
          )}
        </div>

        {session.status === "user" && <MeetingList meetings={meetings.data} loading={meetings.loading} error={meetings.error} />}
      </div>
    </Shell>
  );
}

function MeetingList({ meetings, loading, error }: { meetings: Meeting[]; loading: boolean; error: Error | null }) {
  const [now] = useState(() => Date.now());
  const { upcoming, past } = useMemo(() => {
    const open = meetings.filter((m) => isOpen(m.status) && m.endsAt > now);
    const closed = meetings.filter((m) => !open.includes(m)).reverse().slice(0, 10);
    return { upcoming: open, past: closed };
  }, [meetings, now]);

  if (loading) return <p className="mt-10 text-sm text-muted">Loading your meetings…</p>;
  if (error) return <p className="mt-10 text-sm text-danger">Could not load your meetings.</p>;
  return (
    <div className="mt-10 space-y-8">
      <MeetingSection title="Upcoming and live" meetings={upcoming} empty="Nothing scheduled. Start or schedule a meeting above." />
      {past.length > 0 && <MeetingSection title="Recent" meetings={past} />}
    </div>
  );
}

function MeetingSection({ title, meetings, empty }: { title: string; meetings: Meeting[]; empty?: string }) {
  return (
    <section>
      <h2 className="mb-3 text-sm font-semibold uppercase tracking-wider text-muted">{title}</h2>
      {meetings.length === 0 && empty ? <p className="text-sm text-muted">{empty}</p> : (
        <ul className="space-y-3">{meetings.map((m) => <MeetingRow key={m.id} m={m} />)}</ul>
      )}
    </section>
  );
}

function MeetingRow({ m }: { m: Meeting }) {
  const [copied, setCopied] = useState(false);
  const when = new Date(m.startsAt);
  const copy = async () => {
    const text = `${m.title}\n${meetingUrl(m.id)}${m.guestAccess ? `\nAccess code: ${formatAccessCode(m.accessCode)}` : ""}`;
    await navigator.clipboard.writeText(text);
    setCopied(true);
    setTimeout(() => setCopied(false), 1500);
  };
  return (
    <li className="flex flex-wrap items-center gap-4 rounded-card bg-ink-850/80 p-4 ring-1 ring-white/6">
      <div className="flex size-12 flex-col items-center justify-center rounded-2xl bg-ink-700 text-center">
        <span className="text-[10px] uppercase text-muted">{when.toLocaleDateString(undefined, { month: "short" })}</span>
        <span className="text-lg font-semibold leading-none text-white">{when.getDate()}</span>
      </div>
      <div className="min-w-0 flex-1">
        <p className="truncate font-medium text-white">{m.title}</p>
        <p className="text-xs text-muted">
          {when.toLocaleTimeString(undefined, { hour: "2-digit", minute: "2-digit" })} – {new Date(m.endsAt).toLocaleTimeString(undefined, { hour: "2-digit", minute: "2-digit" })} · {m.organizerName}
        </p>
      </div>
      <span className={cn("rounded-full px-2.5 py-1 text-xs", m.status === "active" ? "bg-success/15 text-success" : "bg-white/6 text-muted")}>{statusLabel(m.status)}</span>
      {isOpen(m.status) && (
        <>
          <button type="button" onClick={() => void copy()} className="rounded-full p-2 text-muted hover:bg-white/8 hover:text-white" aria-label="Copy invitation">
            <Copy className="size-4" aria-hidden />
          </button>
          {copied && <span className="text-xs text-success" role="status">Copied</span>}
          <Link href={`/meeting/${m.id}`} className="rounded-full bg-accent px-4 py-2 text-sm font-medium text-white hover:bg-accent-400">Join</Link>
        </>
      )}
    </li>
  );
}
