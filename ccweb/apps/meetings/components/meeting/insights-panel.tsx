"use client";
// Host Insights: who came, when, for how long, and how steadily.
import { useMemo, useState } from "react";
import { Activity, ArrowDownUp, Clock, Download, Hand, Radio, ShieldCheck, Users, WifiOff } from "lucide-react";
import { initials, useAttendance, type AttendanceRow } from "@chitchat/meetings";
import { cn } from "@chitchat/ui";
import { Tip } from "../tip";

type Sort = "attendance" | "joined" | "name";

const minutes = (ms: number) => Math.max(0, Math.round(ms / 60_000));
const clock = (t: number | null) => (t ? new Date(t).toLocaleTimeString(undefined, { hour: "2-digit", minute: "2-digit" }) : "—");
const dur = (ms: number) => {
  const m = minutes(ms);
  return m < 60 ? `${m} min` : `${Math.floor(m / 60)} h ${m % 60} min`;
};

/** Consistent: one session, no drops, there for 90 % of the meeting so far. */
function consistent(r: AttendanceRow, pct: number) {
  return r.sessions <= 1 && r.interruptions === 0 && pct >= 90;
}

export function InsightsPanel({ meetingId, startsAt, now }: { meetingId: string; startsAt: number; now: number }) {
  const att = useAttendance(meetingId, true);
  const [sort, setSort] = useState<Sort>("attendance");
  const rows = att.data;

  // The meeting "began" at the scheduled time or the first join, whichever is later.
  const firstJoin = Math.min(...rows.map((r) => r.firstJoinedAt ?? now), now);
  const began = Math.max(Math.min(startsAt, now), firstJoin);
  const span = Math.max(60_000, now - began);

  const enriched = useMemo(() => rows.map((r) => {
    const pct = Math.min(100, Math.round((r.totalMs / span) * 100));
    const late = r.firstJoinedAt !== null && r.firstJoinedAt - startsAt > 5 * 60_000;
    return { r, pct, late, steady: consistent(r, pct), drops: r.interruptions + Math.max(0, r.sessions - 1) };
  }), [rows, span, startsAt]);

  const sorted = useMemo(() => [...enriched].sort((a, b) => {
    if (sort === "name") return a.r.name.localeCompare(b.r.name);
    if (sort === "joined") return (a.r.firstJoinedAt ?? 0) - (b.r.firstJoinedAt ?? 0);
    return b.pct - a.pct;
  }), [enriched, sort]);

  const inNow = enriched.filter((e) => e.r.online).length;
  const avg = enriched.length ? enriched.reduce((s, e) => s + e.r.totalMs, 0) / enriched.length : 0;
  const steady = enriched.filter((e) => e.steady).length;
  const onTime = enriched.filter((e) => !e.late).length;

  const exportCsv = () => {
    const head = ["Name", "Type", "First joined", "Last left", "Time in meeting (min)", "Attendance %", "Sessions", "Connection drops", "Hand raises", "Consistent"];
    const lines = sorted.map(({ r, pct, steady: s }) => [
      r.name, r.kind, r.firstJoinedAt ? new Date(r.firstJoinedAt).toISOString() : "", r.lastLeftAt ? new Date(r.lastLeftAt).toISOString() : "",
      String(minutes(r.totalMs)), String(pct), String(r.sessions), String(r.interruptions), String(r.handRaises), s ? "yes" : "no",
    ].map((v) => `"${v.replace(/"/g, '""')}"`).join(","));
    const blob = new Blob([[head.join(","), ...lines].join("\n")], { type: "text/csv" });
    const a = document.createElement("a");
    a.href = URL.createObjectURL(blob);
    a.download = `meeting-attendance-${meetingId}.csv`;
    a.click();
    URL.revokeObjectURL(a.href);
  };

  return (
    <div className="scroll-thin flex-1 space-y-4 overflow-y-auto p-4">
      <div className="grid grid-cols-2 gap-2">
        <Stat icon={Users} label="Joined" value={String(enriched.length)} hint={`${inNow} in now`} tone="accent" />
        <Stat icon={Clock} label="Average time" value={dur(avg)} hint={`of ${dur(span)} so far`} />
        <Stat icon={ShieldCheck} label="Consistent" value={String(steady)} hint="no drops, stayed 90 %+" tone="success" />
        <Stat icon={Activity} label="On time" value={String(onTime)} hint="joined within 5 min" />
      </div>

      <div className="flex items-center justify-between gap-2">
        <h3 className="text-xs font-semibold uppercase tracking-wider text-muted">Attendance</h3>
        <div className="flex items-center gap-1">
          <Tip label="Change the order" side="bottom">
            <label className="flex items-center gap-1 rounded-full bg-fg/8 px-2.5 py-1 text-xs text-fg ring-1 ring-fg/10">
              <ArrowDownUp className="size-3.5" aria-hidden />
              <select value={sort} onChange={(e) => setSort(e.target.value as Sort)} aria-label="Sort attendance" className="bg-transparent focus:outline-none">
                <option value="attendance">Most present</option>
                <option value="joined">Joined first</option>
                <option value="name">Name</option>
              </select>
            </label>
          </Tip>
          <Tip label="Download as CSV" side="bottom">
            <button type="button" onClick={exportCsv} disabled={!rows.length} aria-label="Download attendance as CSV"
              className="flex size-7 items-center justify-center rounded-full bg-fg/8 text-fg ring-1 ring-fg/10 hover:bg-fg/14 disabled:opacity-40">
              <Download className="size-3.5" />
            </button>
          </Tip>
        </div>
      </div>

      {att.loading && <p className="text-center text-xs text-muted">Loading attendance…</p>}
      {!att.loading && !rows.length && <p className="text-center text-xs text-muted">Attendance appears here as people join.</p>}

      <ul className="space-y-2">
        {sorted.map(({ r, pct, late, steady: s, drops }) => (
          <li key={r.uid} className="rounded-2xl bg-ink-800/70 p-3 ring-1 ring-fg/6">
            <div className="flex items-center gap-3">
              <span className="relative flex size-9 shrink-0 items-center justify-center rounded-full bg-accent/20 text-xs font-semibold text-accent-300">
                {initials(r.name)}
                <span className={cn("absolute -bottom-0.5 -right-0.5 size-3 rounded-full ring-2 ring-ink-800", r.online ? "bg-success" : "bg-muted")} />
              </span>
              <div className="min-w-0 flex-1">
                <p className="flex items-center gap-1.5 truncate text-sm font-medium text-fg">
                  {r.name}
                  {r.kind === "guest" && <span className="rounded bg-fg/10 px-1 text-[10px] text-muted">Guest</span>}
                </p>
                <p className="text-[11px] text-muted">
                  Joined {clock(r.firstJoinedAt)}{late && <span className="text-warning"> · late</span>} · {dur(r.totalMs)}
                  {!r.online && r.lastLeftAt ? ` · left ${clock(r.lastLeftAt)}` : ""}
                </p>
              </div>
              <span className={cn("text-sm font-semibold tabular-nums", pct >= 90 ? "text-success" : pct >= 60 ? "text-fg" : "text-warning")}>{pct}%</span>
            </div>
            <div className="mt-2 h-1.5 overflow-hidden rounded-full bg-fg/8">
              <div className={cn("h-full rounded-full transition-all", pct >= 90 ? "bg-success" : pct >= 60 ? "bg-accent" : "bg-warning")} style={{ width: `${pct}%` }} />
            </div>
            <div className="mt-2 flex flex-wrap gap-1.5">
              {s && <Chip icon={ShieldCheck} tone="success">Consistent</Chip>}
              {r.online && <Chip icon={Radio} tone="accent">In now</Chip>}
              {drops > 0 && <Chip icon={WifiOff} tone="warning">{drops} {drops === 1 ? "interruption" : "interruptions"}</Chip>}
              {r.sessions > 1 && <Chip icon={Activity}>Rejoined {r.sessions - 1}×</Chip>}
              {r.handRaises > 0 && <Chip icon={Hand}>✋ {r.handRaises}</Chip>}
            </div>
          </li>
        ))}
      </ul>
      <p className="text-center text-[10px] text-muted">Counted from each person's own connection, every 30 seconds.</p>
    </div>
  );
}

function Stat({ icon: Icon, label, value, hint, tone }: {
  icon: React.ElementType; label: string; value: string; hint: string; tone?: "accent" | "success";
}) {
  return (
    <div className="rounded-2xl bg-ink-800/70 p-3 ring-1 ring-fg/6">
      <div className={cn("mb-1 flex items-center gap-1.5 text-[11px] font-medium", tone === "success" ? "text-success" : tone === "accent" ? "text-accent-300" : "text-muted")}>
        <Icon className="size-3.5" aria-hidden /> {label}
      </div>
      <p className="text-lg font-semibold text-fg">{value}</p>
      <p className="text-[10px] text-muted">{hint}</p>
    </div>
  );
}

function Chip({ icon: Icon, tone, children }: { icon: React.ElementType; tone?: "success" | "warning" | "accent"; children: React.ReactNode }) {
  return (
    <span className={cn("inline-flex items-center gap-1 rounded-full px-2 py-0.5 text-[10px] font-medium ring-1",
      tone === "success" ? "bg-success/12 text-success ring-success/25"
        : tone === "warning" ? "bg-warning/12 text-warning ring-warning/25"
          : tone === "accent" ? "bg-accent/15 text-accent-300 ring-accent/25" : "bg-fg/6 text-muted ring-fg/10")}>
      <Icon className="size-3" aria-hidden /> {children}
    </span>
  );
}
