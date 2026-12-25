"use client";
import { useState } from "react";
import { Check, Crown, UserMinus, X } from "lucide-react";
import { errorMessage } from "@chitchat/firebase";
import { initials, meetingsApi, type Meeting, type Participant } from "@chitchat/meetings";
import { cn } from "@chitchat/ui";

export function PeoplePanel({ meetingId, me, people, online, isHost, meeting }: {
  meetingId: string;
  me: Participant | null;
  people: Participant[];
  online: Set<string>;
  isHost: boolean;
  /** Invitees and hosts can read it; guests cannot. */
  meeting: Meeting | null;
}) {
  const [error, setError] = useState<string | null>(null);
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
      {isHost && waiting.length > 0 && (
        <section>
          <h3 className="mb-2 text-xs font-semibold uppercase tracking-wider text-warning">Waiting ({waiting.length})</h3>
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
      <section>
        <h3 className="mb-2 text-xs font-semibold uppercase tracking-wider text-muted">In this meeting ({inside.filter((p) => online.has(p.uid)).length} online)</h3>
        <ul className="space-y-2">
          {inside.map((p) => (
            <Row key={p.id} p={p} online={online.has(p.uid)} me={p.uid === me?.uid}>
              {me?.uid === organizerId && p.uid !== organizerId && p.invited && (
                <IconBtn
                  label={p.role === "host" ? `Remove host role from ${p.displayName}` : `Make ${p.displayName} a host`}
                  className={p.role === "host" ? "bg-accent/25 text-accent-300" : ""}
                  onClick={() => run(() => meetingsApi.setHost(meetingId, p.id, p.role !== "host"))}
                ><Crown className="size-4" /></IconBtn>
              )}
              {isHost && p.uid !== me?.uid && p.uid !== organizerId && p.role !== "host" && (
                <IconBtn label={`Remove ${p.displayName}`} className="hover:bg-danger/20 hover:text-danger" onClick={() => run(() => meetingsApi.remove(meetingId, p.id))}><UserMinus className="size-4" /></IconBtn>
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
        <span className="block truncate text-sm text-white">{p.displayName}{me && " (you)"}</span>
        <span className="block text-[11px] text-muted">{p.role === "host" ? "Host" : p.kind === "guest" ? "Guest" : "ChitChat user"}</span>
      </span>
      <span className="flex gap-1">{children}</span>
    </li>
  );
}

function IconBtn({ label, className, onClick, children }: { label: string; className?: string; onClick: () => void; children: React.ReactNode }) {
  return (
    <button type="button" aria-label={label} title={label} onClick={onClick} className={cn("flex size-8 items-center justify-center rounded-full text-muted transition hover:bg-white/10 hover:text-white", className)}>
      {children}
    </button>
  );
}
