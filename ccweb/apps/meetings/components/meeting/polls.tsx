"use client";
// In-meeting polls: the host asks from the chat, everyone votes on the card,
// results update live for all. Votes can be changed until the host ends it.
import { useState } from "react";
import { BarChart3, Check, CircleStop, Loader2, Lock, Plus, Trash2, X } from "lucide-react";
import { errorMessage } from "@chitchat/firebase";
import { closePoll, createPoll, usePoll, usePollVotes, votePoll, type Participant } from "@chitchat/meetings";
import { cn } from "@chitchat/ui";
import { Tip } from "../tip";

export function PollCard({ meetingId, pollId, me, isHost }: { meetingId: string; pollId: string; me: Participant | null; isHost: boolean }) {
  const poll = usePoll(meetingId, pollId);
  const votes = usePollVotes(meetingId, pollId);
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const p = poll.data;
  if (!p) {
    return <div className="w-full max-w-[92%] animate-pulse rounded-2xl bg-ink-700/60 p-4 text-xs text-muted">Loading poll…</div>;
  }
  const mine = votes.data.find((v) => v.uid === me?.uid)?.choices ?? [];
  const counts = p.options.map((_, i) => votes.data.filter((v) => v.choices.includes(i)).length);
  const total = votes.data.length;
  const top = Math.max(0, ...counts);
  const canVote = !!me && !p.closed;

  const choose = async (i: number) => {
    if (!me || !canVote || busy) return;
    const next = p.multi ? (mine.includes(i) ? mine.filter((x) => x !== i) : [...mine, i].sort()) : mine[0] === i ? [] : [i];
    setBusy(true);
    setErr(null);
    try {
      await votePoll(meetingId, pollId, me, next);
    } catch (e) {
      setErr(errorMessage(e, "Vote not saved."));
    } finally {
      setBusy(false);
    }
  };

  return (
    <div className="w-full max-w-[92%] rounded-2xl bg-ink-700/80 p-3.5 ring-1 ring-fg/10">
      <div className="mb-2 flex items-start gap-2">
        <span className="mt-0.5 flex size-7 shrink-0 items-center justify-center rounded-full bg-accent/20 text-accent-300"><BarChart3 className="size-4" aria-hidden /></span>
        <div className="min-w-0 flex-1">
          <p className="text-sm font-semibold text-fg">{p.question}</p>
          <p className="text-[11px] text-muted">
            {p.closed ? "Poll ended" : p.multi ? "Choose one or more" : "Choose one"} · {total} {total === 1 ? "vote" : "votes"}
            {p.anonymous && " · anonymous"}
          </p>
        </div>
        {p.closed && <Lock className="size-4 text-muted" aria-label="Closed" />}
      </div>
      <ul className="space-y-1.5">
        {p.options.map((o, i) => {
          const pct = total ? Math.round((counts[i] / total) * 100) : 0;
          const picked = mine.includes(i);
          const winner = p.closed && counts[i] === top && top > 0;
          const voters = p.anonymous ? [] : votes.data.filter((v) => v.choices.includes(i)).map((v) => v.name);
          return (
            <li key={i}>
              <button type="button" disabled={!canVote || busy} onClick={() => void choose(i)} aria-pressed={picked}
                title={voters.length ? voters.join(", ") : undefined}
                className={cn("relative w-full overflow-hidden rounded-xl px-3 py-2 text-left text-sm ring-1 transition",
                  picked ? "ring-accent" : "ring-fg/10 hover:ring-fg/25", !canVote && "cursor-default")}>
                <span className={cn("absolute inset-y-0 left-0 transition-all duration-500", winner ? "bg-success/25" : picked ? "bg-accent/25" : "bg-fg/8")} style={{ width: `${pct}%` }} />
                <span className="relative flex items-center gap-2">
                  <span className={cn("flex size-4 shrink-0 items-center justify-center border", p.multi ? "rounded" : "rounded-full",
                    picked ? "border-accent bg-accent text-white" : "border-fg/30")}>
                    {picked && <Check className="size-3" />}
                  </span>
                  <span className="min-w-0 flex-1 truncate text-fg">{o}</span>
                  <span className="shrink-0 text-xs font-semibold tabular-nums text-muted">{pct}%</span>
                </span>
              </button>
            </li>
          );
        })}
      </ul>
      {err && <p className="mt-2 text-xs text-danger">{err}</p>}
      <div className="mt-2 flex items-center justify-between text-[11px] text-muted">
        <span>Asked by {p.createdByName}</span>
        {isHost && !p.closed && (
          <Tip label="End the poll and show the final result" side="left">
            <button type="button" onClick={() => void closePoll(meetingId, pollId).catch((e) => setErr(errorMessage(e)))}
              className="inline-flex items-center gap-1 rounded-full bg-fg/8 px-2.5 py-1 text-fg ring-1 ring-fg/10 hover:bg-fg/14">
              <CircleStop className="size-3.5" aria-hidden /> End poll
            </button>
          </Tip>
        )}
      </div>
    </div>
  );
}

export function PollComposer({ meetingId, me, onClose }: { meetingId: string; me: Participant; onClose: () => void }) {
  const [question, setQuestion] = useState("");
  const [options, setOptions] = useState(["", ""]);
  const [multi, setMulti] = useState(false);
  const [anonymous, setAnonymous] = useState(false);
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const filled = options.map((o) => o.trim()).filter(Boolean);
  const valid = question.trim().length > 0 && filled.length >= 2;
  const field = "w-full rounded-xl bg-ink-800 px-3 py-2.5 text-sm text-fg ring-1 ring-fg/10 placeholder:text-muted focus:outline-none focus:ring-accent";

  const submit = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!valid || busy) return;
    setBusy(true);
    setErr(null);
    try {
      await createPoll(meetingId, me, { question, options: filled, multi, anonymous });
      onClose();
    } catch (e2) {
      setErr(errorMessage(e2, "Poll not created."));
      setBusy(false);
    }
  };

  return (
    <div role="dialog" aria-modal="true" aria-labelledby="poll-title"
      className="animate-toast-in fixed inset-0 z-50 flex items-end justify-center bg-black/60 p-3 backdrop-blur-sm sm:items-center" onClick={onClose}>
      <form onSubmit={submit} className="w-full max-w-md space-y-3 rounded-panel bg-ink-900 p-5 ring-1 ring-fg/10" onClick={(e) => e.stopPropagation()}>
        <div className="flex items-center gap-3">
          <span className="flex size-10 items-center justify-center rounded-full bg-accent/20 text-accent-300"><BarChart3 className="size-5" aria-hidden /></span>
          <h2 id="poll-title" className="flex-1 font-semibold text-fg">Create a poll</h2>
          <Tip label="Close" side="left">
            <button type="button" onClick={onClose} aria-label="Close" className="rounded-full p-1.5 text-muted hover:bg-fg/8 hover:text-fg"><X className="size-4" /></button>
          </Tip>
        </div>
        <input className={field} placeholder="Ask a question" value={question} onChange={(e) => setQuestion(e.target.value)} maxLength={300} autoFocus aria-label="Question" />
        <div className="space-y-2">
          {options.map((o, i) => (
            <div key={i} className="flex items-center gap-2">
              <input className={field} placeholder={`Option ${i + 1}`} value={o} maxLength={120} aria-label={`Option ${i + 1}`}
                onChange={(e) => setOptions((all) => all.map((x, k) => (k === i ? e.target.value : x)))} />
              {options.length > 2 && (
                <Tip label="Remove option" side="left">
                  <button type="button" aria-label={`Remove option ${i + 1}`} onClick={() => setOptions((all) => all.filter((_, k) => k !== i))}
                    className="rounded-full p-2 text-muted hover:bg-fg/8 hover:text-danger"><Trash2 className="size-4" /></button>
                </Tip>
              )}
            </div>
          ))}
          {options.length < 8 && (
            <button type="button" onClick={() => setOptions((all) => [...all, ""])}
              className="inline-flex items-center gap-1.5 rounded-full px-2 py-1 text-xs text-accent-300 hover:bg-accent/10">
              <Plus className="size-3.5" aria-hidden /> Add option
            </button>
          )}
        </div>
        <label className="flex items-center justify-between gap-3 rounded-xl bg-ink-800/70 px-3 py-2.5 text-sm text-fg">
          Allow more than one answer
          <input type="checkbox" checked={multi} onChange={(e) => setMulti(e.target.checked)} className="size-4 accent-[var(--color-accent,#3b82f6)]" />
        </label>
        <label className="flex items-center justify-between gap-3 rounded-xl bg-ink-800/70 px-3 py-2.5 text-sm text-fg">
          Anonymous (hide who voted what)
          <input type="checkbox" checked={anonymous} onChange={(e) => setAnonymous(e.target.checked)} className="size-4" />
        </label>
        {err && <p className="text-xs text-danger" role="alert">{err}</p>}
        <button type="submit" disabled={!valid || busy}
          className="flex w-full items-center justify-center gap-2 rounded-full bg-accent py-3 text-sm font-semibold text-white hover:bg-accent-400 disabled:opacity-50">
          {busy ? <Loader2 className="size-4 animate-spin" aria-hidden /> : <BarChart3 className="size-4" aria-hidden />} Post poll to the chat
        </button>
      </form>
    </div>
  );
}
