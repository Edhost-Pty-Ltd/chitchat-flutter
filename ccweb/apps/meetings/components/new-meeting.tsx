"use client";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { useState } from "react";
import { useSession } from "@chitchat/auth";
import { errorMessage } from "@chitchat/firebase";
import { meetingsApi } from "@chitchat/meetings";
import { Button, Card, cn } from "@chitchat/ui";
import { FullScreenMessage, Shell } from "./shell";

const field = "w-full rounded-2xl bg-ink-800 px-4 py-3 text-sm text-white ring-1 ring-white/10 placeholder:text-muted focus:outline-none focus:ring-accent";
const durations = [15, 30, 45, 60, 90, 120];

function localInputValue(d: Date): string {
  const pad = (n: number) => String(n).padStart(2, "0");
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}T${pad(d.getHours())}:${pad(d.getMinutes())}`;
}

export function NewMeeting() {
  const session = useSession();
  const router = useRouter();
  const [title, setTitle] = useState("");
  const [description, setDescription] = useState("");
  const [instant, setInstant] = useState(false);
  const [startsAt, setStartsAt] = useState(() => {
    const d = new Date(Date.now() + 60 * 60000);
    d.setMinutes(0, 0, 0);
    return localInputValue(d);
  });
  const [duration, setDuration] = useState(30);
  const [guestAccess, setGuestAccess] = useState(true);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  if (session.status === "loading") return null;
  if (session.status !== "user") {
    return (
      <FullScreenMessage title="Sign in to host" body="Only ChitChat users can create meetings. Sign in by scanning a QR code with your phone.">
        <Link href="/signin?next=/new" className="rounded-full bg-accent px-5 py-2.5 text-sm font-medium text-white">Sign in</Link>
      </FullScreenMessage>
    );
  }

  const submit = async (e: React.FormEvent) => {
    e.preventDefault();
    setError(null);
    const start = new Date(startsAt).getTime();
    if (!instant && (!Number.isFinite(start) || start < Date.now() - 60000)) return setError("Choose a start time in the future.");
    setBusy(true);
    try {
      const { meetingId } = await meetingsApi.create({
        title: title.trim() || (instant ? "Instant meeting" : "Meeting"),
        description: description.trim() || undefined,
        guestAccess,
        ...(instant ? { instant: true, durationMinutes: duration } : { startsAt: start, endsAt: start + duration * 60000 }),
      });
      router.push(`/meeting/${meetingId}`);
    } catch (err) {
      setError(errorMessage(err, "Could not create the meeting."));
      setBusy(false);
    }
  };

  return (
    <Shell session={session}>
      <div className="mx-auto max-w-2xl">
        <h1 className="text-3xl font-semibold tracking-tight text-white">New meeting</h1>
        <p className="mt-2 text-muted">Share the link and access code after you create it. To invite ChitChat contacts directly, schedule it from the ChitChat app.</p>
        <Card className="mt-8">
          <form onSubmit={submit} className="space-y-5">
            <div>
              <label htmlFor="title" className="mb-1.5 block text-sm font-medium text-white">Title</label>
              <input id="title" className={field} maxLength={200} value={title} onChange={(e) => setTitle(e.target.value)} placeholder="Client presentation prep" />
            </div>
            <div>
              <label htmlFor="desc" className="mb-1.5 block text-sm font-medium text-white">Description <span className="text-muted">(optional)</span></label>
              <textarea id="desc" className={cn(field, "min-h-24")} maxLength={4000} value={description} onChange={(e) => setDescription(e.target.value)} />
            </div>
            <fieldset>
              <legend className="mb-2 text-sm font-medium text-white">When</legend>
              <div className="flex gap-2">
                {[["Schedule", false], ["Start now", true]].map(([label, v]) => (
                  <button
                    key={String(label)}
                    type="button"
                    aria-pressed={instant === v}
                    onClick={() => setInstant(v as boolean)}
                    className={cn("rounded-full px-4 py-2 text-sm ring-1", instant === v ? "bg-accent text-white ring-accent" : "text-mist ring-white/12 hover:bg-white/8")}
                  >
                    {label}
                  </button>
                ))}
              </div>
              <div className="mt-3 grid gap-3 sm:grid-cols-2">
                {!instant && (
                  <div>
                    <label htmlFor="start" className="mb-1.5 block text-xs text-muted">Starts</label>
                    <input id="start" type="datetime-local" className={field} value={startsAt} onChange={(e) => setStartsAt(e.target.value)} required />
                  </div>
                )}
                <div>
                  <label htmlFor="duration" className="mb-1.5 block text-xs text-muted">Duration</label>
                  <select id="duration" className={field} value={duration} onChange={(e) => setDuration(Number(e.target.value))}>
                    {durations.map((d) => <option key={d} value={d}>{d < 60 ? `${d} minutes` : `${d / 60} hour${d > 60 ? "s" : ""}`}</option>)}
                  </select>
                </div>
              </div>
            </fieldset>
            <label className="flex cursor-pointer items-start gap-3 rounded-2xl bg-ink-800/60 p-4 ring-1 ring-white/8">
              <input type="checkbox" className="mt-1 size-4 accent-[#3e92cc]" checked={guestAccess} onChange={(e) => setGuestAccess(e.target.checked)} />
              <span>
                <span className="block text-sm font-medium text-white">Allow guests</span>
                <span className="block text-xs text-muted">People without an invite can ask to join with the access code. A host admits them from the waiting room.</span>
              </span>
            </label>
            {!guestAccess && <p className="text-xs text-warning">Without guests, only you can join a meeting made here. Invite ChitChat contacts from the app instead.</p>}
            {error && <p className="text-sm text-danger" role="alert">{error}</p>}
            <Button type="submit" disabled={busy}>{busy ? "Creating…" : instant ? "Start meeting" : "Create meeting"}</Button>
          </form>
        </Card>
      </div>
    </Shell>
  );
}
