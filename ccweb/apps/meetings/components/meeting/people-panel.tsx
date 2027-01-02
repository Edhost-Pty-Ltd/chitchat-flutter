"use client";
import { useState } from "react";
import { Check, Crown, Hand, Hourglass, Mic, MicOff, Pin, PinOff, Star, StarOff, UserMinus, X } from "lucide-react";
import { errorMessage } from "@chitchat/firebase";
import { initials, meetingsApi, type Meeting, type Participant } from "@chitchat/meetings";
import { cn } from "@chitchat/ui";
import { Tip } from "../tip";

export function PeoplePanel({ meetingId, me, people, online, micOn, isHost, meeting, hands, pinnedId, onPin, spotlightId, onSpotlight, onLowerHand }: {
  meetingId: string;
  me: Participant | null;
  people: Participant[];
  online: Set<string>;
  /** Identities whose microphone is live right now. */
  micOn: Set<string>;
  isHost: boolean;
    /** Invitees and hosts can read it; guests cannot. */
  meeting: Meeting | null;
  /** Identities with a raised hand. */
  hands: Set<string>;
  pinnedId: string | null;
  onPin: (identity: string) => void;
  spotlightId: string | null;
  /** Hosts only: spotlight someone for everyone (null clears). */
  onSpotlight?: (identity: string | null) => void;
  /** Hosts only. */
  onLowerHand?: (identity: string) => void;
}) {
  const [error, setError] = useState<string | null>(null);
  const [confirmRemove, setConfirmRemove] = useState<Participant | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const run = async (fn: () => Promise<unknown>) => {
    setError(null);
    try { await fn(); } catch (err) { setError(errorMessage(err)); }
  };
  const waiting = people.filter((p) => p.state === "waiting");
  const inside = people.filter((p) => p.state === "admitted").sort((a, b) => Number(online.has(b.uid)) - Number(online.has(a.uid)));
  const organizerId = meeting?.organizerId;

  return (
    <div className="scroll-thin flex-1 space-y-6 overflow-y-auto p-4">
      {error && <p className="text-xs text-danger" role="alert">{error}</p>}
      {notice && <p className="text-xs text-success" role="status">{notice}</p>}
      {confirmRemove && (
        <div role="alertdialog" aria-modal="true" aria-labelledby="rm-title"
          className="animate-toast-in fixed inset-0 z-50 flex items-center justify-center bg-black/60 p-4 backdrop-blur-sm"
          onClick={() => setConfirmRemove(null)}>
          <div className="w-full max-w-sm rounded-panel bg-ink-900 p-6 ring-1 ring-fg/10" onClick={(e) => e.stopPropagation()}>
            <h2 id="rm-title" className="text-base font-semibold text-fg">Remove {confirmRemove.displayName}?</h2>
            <p className="mt-2 text-sm text-muted">
              They will be taken out of the meeting. They can ask to rejoin, and you decide whether to let them back in.
            </p>
            <div className="mt-6 flex justify-end gap-2">
              <button type="button" autoFocus onClick={() => setConfirmRemove(null)}
                className="rounded-full bg-fg/8 px-4 py-2 text-sm text-fg ring-1 ring-fg/12 hover:bg-fg/14">Cancel</button>
              <button type="button"
                onClick={() => { const p = confirmRemove; setConfirmRemove(null); void run(() => meetingsApi.remove(meetingId, p.id)); }}
                className="rounded-full bg-danger px-4 py-2 text-sm font-medium text-white hover:brightness-110">Remove</button>
            </div>
          </div>
        </div>
      )}
      {isHost && waiting.length > 0 && (
        <section>
          <h3 className="mb-2 flex items-center gap-1.5 text-xs font-semibold uppercase tracking-wider text-warning"><Hourglass className="size-3.5" aria-hidden />Waiting ({waiting.length})</h3>
          <ul className="space-y-2">
            {waiting.map((p) => (
              <Row key={p.id} p={p}>
                <IconBtn label={`Admit ${p.displayName}`} className="bg-success/20 text-success" onClick={() => run(() => meetingsApi.respond(meetingId, p.id, true))}><Check className="size-4" /></IconBtn>
                <IconBtn label={`Deny ${p.displayName}`} className="bg-danger/20 text-danger" onClick={() => run(() => meetingsApi.respond(meetingId, p.id, false))}><X className="size-4" /></IconBtn>
              </Row>
            ))}
          </ul>
        </section>
      )}
            {hands.size > 0 && (
        <section>
          <h3 className="mb-2 flex items-center gap-1.5 text-xs font-semibold uppercase tracking-wider text-warning">
            <Hand className="size-3.5" aria-hidden /> Raised hands ({hands.size})
          </h3>
          <ul className="space-y-2">
            {people.filter((p) => hands.has(p.uid)).map((p) => (
              <Row key={`hand-${p.id}`} p={p} online={online.has(p.uid)} me={p.uid === me?.uid}>
                <span className="flex size-8 items-center justify-center text-lg" aria-hidden>✋</span>
                {onLowerHand && p.uid !== me?.uid && (
                  <IconBtn label={`Lower ${p.displayName}'s hand`} onClick={() => onLowerHand(p.uid)}><X className="size-4" /></IconBtn>
                )}
              </Row>
            ))}
          </ul>
        </section>
      )}
      <section>
        <div className="mb-2 flex items-center justify-between gap-2">
          <h3 className="text-xs font-semibold uppercase tracking-wider text-muted">In this meeting ({inside.filter((p) => online.has(p.uid)).length} online)</h3>
          {isHost && (
            <Tip label="Mute everyone except you" side="left">
            <button type="button"
              onClick={() => void run(async () => {
                const r = await meetingsApi.muteAll(meetingId);
                setNotice(r.muted > 0 ? `Muted ${r.muted} ${r.muted === 1 ? "person" : "people"}` : "Everyone is already muted");
                setTimeout(() => setNotice(null), 2500);
              })}
              className="inline-flex items-center gap-1.5 rounded-full bg-fg/8 px-3 py-1.5 text-xs text-fg ring-1 ring-fg/12 hover:bg-fg/14">
              <MicOff className="size-3.5" aria-hidden /> Mute all
            </button>
            </Tip>
          )}
        </div>
        <ul className="space-y-2">
          {inside.map((p) => (
                        <Row key={p.id} p={p} online={online.has(p.uid)} me={p.uid === me?.uid}>
              {hands.has(p.uid) && <span className="flex size-8 items-center justify-center" aria-label="Hand raised">✋</span>}
              {online.has(p.uid) && (
                <IconBtn label={pinnedId === p.uid ? "Unpin" : "Pin to the top (just for you)"} className={pinnedId === p.uid ? "bg-accent/25 text-accent-300" : ""}
                  onClick={() => onPin(p.uid)}>
                  {pinnedId === p.uid ? <PinOff className="size-4" /> : <Pin className="size-4" />}
                </IconBtn>
              )}
              {onSpotlight && online.has(p.uid) && (
                <IconBtn label={spotlightId === p.uid ? "Remove spotlight" : "Spotlight for everyone"} className={spotlightId === p.uid ? "bg-warning/25 text-warning" : ""}
                  onClick={() => onSpotlight(spotlightId === p.uid ? null : p.uid)}>
                  {spotlightId === p.uid ? <StarOff className="size-4" /> : <Star className="size-4" />}
                </IconBtn>
              )}
              {me?.uid === organizerId && p.uid !== organizerId && p.invited && (
                <IconBtn
                  label={p.role === "host" ? `Remove host role from ${p.displayName}` : `Make ${p.displayName} a host`}
                  className={p.role === "host" ? "bg-accent/25 text-accent-300" : ""}
                  onClick={() => run(() => meetingsApi.setHost(meetingId, p.id, p.role !== "host"))}
                ><Crown className="size-4" /></IconBtn>
              )}
              {isHost && p.uid !== me?.uid && online.has(p.uid) && (
                micOn.has(p.uid) ? (
                  <IconBtn label={`Mute ${p.displayName}`} onClick={() => run(() => meetingsApi.mute(meetingId, p.id))}><Mic className="size-4" /></IconBtn>
                ) : (
                  <Tip label="Muted" side="left"><span aria-label={`${p.displayName} is muted`} className="flex size-8 items-center justify-center text-danger"><MicOff className="size-4" /></span></Tip>
                )
              )}
              {isHost && p.uid !== me?.uid && p.uid !== organizerId && p.role !== "host" && (
                <IconBtn label={`Remove ${p.displayName}`} className="hover:bg-danger/20 hover:text-danger" onClick={() => setConfirmRemove(p)}><UserMinus className="size-4" /></IconBtn>
              )}
            </Row>
          ))}
        </ul>
      </section>
    </div>
  );
}

function Row({ p, online, me, children }: { p: Participant; online?: boolean; me?: boolean; children?: React.ReactNode }) {
  return (
    <li className="flex items-center gap-3 rounded-2xl bg-ink-800/70 p-2.5">
      <span className="relative flex size-9 shrink-0 items-center justify-center rounded-full bg-accent/20 text-xs font-semibold text-accent-300">
        {initials(p.displayName)}
        {online !== undefined && <span className={cn("absolute -bottom-0.5 -right-0.5 size-3 rounded-full ring-2 ring-ink-800", online ? "bg-success" : "bg-muted")} />}
      </span>
      <span className="min-w-0 flex-1">
        <span className="block truncate text-sm text-fg">{p.displayName}{me && " (you)"}</span>
        <span className="block text-[11px] text-muted">{p.role === "host" ? "Host" : p.kind === "guest" ? "Guest" : "ChitChat user"}</span>
      </span>
      <span className="flex gap-1">{children}</span>
    </li>
  );
}

function IconBtn({ label, className, onClick, children }: { label: string; className?: string; onClick: () => void; children: React.ReactNode }) {
  return (
    <Tip label={label} side="left">
      <button type="button" aria-label={label} onClick={onClick} className={cn("flex size-8 items-center justify-center rounded-full text-muted transition hover:bg-fg/10 hover:text-fg", className)}>
        {children}
      </button>
    </Tip>
  );
}
