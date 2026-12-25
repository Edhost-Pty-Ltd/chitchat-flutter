"use client";
// The meeting room, laid out after the two reference designs: icon rail,
// header with link copy and avatars, large speaker tile with inline
// controls, tile row with "+N more", right "Chat Room" panel, and the
// Pending – Admit / Deny popup for hosts.
import { useEffect, useMemo, useState } from "react";
import { Track } from "livekit-client";
import {
  LiveKitRoom, RoomAudioRenderer, isTrackReference, useLocalParticipant, useParticipants, useRoomContext, useSpeakingParticipants, useTracks,
  type TrackReferenceOrPlaceholder,
} from "@livekit/components-react";
import { AnimatePresence, motion } from "framer-motion";
import { Copy, Info, MessageSquareText, Mic, MicOff, MonitorUp, PhoneOff, Share2, Users, Video, VideoOff, X } from "lucide-react";
import type { Session } from "@chitchat/auth";
import { meetingUrl } from "@chitchat/config";
import { errorMessage } from "@chitchat/firebase";
import {
  formatDuration, initials, meetingsApi, useChat, useMeeting, useMyParticipant, useParticipants as useMeetingPeople, visibleTiles,
  type MeetingPreview, type Participant,
} from "@chitchat/meetings";
import { Logo, cn } from "@chitchat/ui";
import type { DeviceChoices } from "./lobby";
import { Tile } from "./tile";
import { ChatPanel } from "./chat-panel";
import { PeoplePanel } from "./people-panel";
import { InfoPanel } from "./info-panel";

/** Phones (under Tailwind's sm breakpoint). */
function useIsSmall(): boolean {
  const [small, setSmall] = useState(false);
  useEffect(() => {
    const q = window.matchMedia("(max-width: 639px)");
    const update = () => setSmall(q.matches);
    update();
    q.addEventListener("change", update);
    return () => q.removeEventListener("change", update);
  }, []);
  return small;
}

export interface RoomAccess {
  token: string;
  url: string;
  role: string;
  identity: string;
}

type PanelTab = "chat" | "people" | "info";

export function MeetingRoom({ meetingId, preview, session, access, choices, onLeft }: {
  meetingId: string; preview: MeetingPreview; session: Session; access: RoomAccess; choices: DeviceChoices; onLeft: () => void;
}) {
  const [mediaError, setMediaError] = useState<string | null>(null);
  return (
    <LiveKitRoom
      serverUrl={access.url}
      token={access.token}
      connect
      audio={choices.audio}
      video={choices.video}
      options={{ adaptiveStream: true, dynacast: true }}
      onDisconnected={() => onLeft()}
      onMediaDeviceFailure={() => setMediaError("Your camera or microphone is blocked or in use. Check your browser permissions.")}
      className="h-dvh"
    >
      <RoomAudioRenderer />
      <RoomLayout meetingId={meetingId} preview={preview} session={session} access={access} mediaError={mediaError} onDismissMediaError={() => setMediaError(null)} />
    </LiveKitRoom>
  );
}

function RoomLayout({ meetingId, preview, session, access, mediaError, onDismissMediaError }: {
  meetingId: string; preview: MeetingPreview; session: Session; access: RoomAccess; mediaError: string | null; onDismissMediaError: () => void;
}) {
  const isHost = access.role === "host";
  const invited = preview.invited;
  const meeting = useMeeting(meetingId, invited);
  const me = useMyParticipant(meetingId, access.identity);
  const people = useMeetingPeople(meetingId, true);
  const chat = useChat(meetingId, true);
  const [panel, setPanel] = useState<PanelTab | null>("chat");
  const [pinned, setPinned] = useState<string | null>(null);
  const [joinedAt] = useState(() => Date.now());
  const [now, setNow] = useState(() => Date.now());
  const [seenChat, setSeenChat] = useState(0);
  useEffect(() => {
    const t = setInterval(() => setNow(Date.now()), 1000);
    return () => clearInterval(t);
  }, []);

  const lkPeople = useParticipants();
  const online = useMemo(() => new Set(lkPeople.map((p) => p.identity)), [lkPeople]);
  const tracks = useTracks(
    [{ source: Track.Source.Camera, withPlaceholder: true }, { source: Track.Source.ScreenShare, withPlaceholder: false }],
    { onlySubscribed: false },
  );
  const speaking = useSpeakingParticipants();

  // Main tile: pinned > someone presenting > the loudest other speaker > first other person > me.
  const key = (t: TrackReferenceOrPlaceholder) => `${t.participant.identity}:${t.source}`;
  const main = useMemo(() => {
    const byKey = (k: string | null) => tracks.find((t) => key(t) === k);
    const screen = tracks.find((t) => t.source === Track.Source.ScreenShare && isTrackReference(t));
    const speaker = speaking.find((p) => !p.isLocal);
    const cameraOf = (identity: string) => tracks.find((t) => t.participant.identity === identity && t.source === Track.Source.Camera);
    return byKey(pinned) ?? screen ?? (speaker && cameraOf(speaker.identity)) ?? tracks.find((t) => !t.participant.isLocal) ?? tracks[0];
  }, [tracks, speaking, pinned]);
  const others = tracks.filter((t) => t !== main);
  // Phones scroll the tile row sideways; wider screens show 6 cells with "+N more".
  const small = useIsSmall();
  const { shown, more } = visibleTiles(others, small ? 12 : 6);

  const waiting = people.data.filter((p) => p.state === "waiting");
  const unread = panel === "chat" ? 0 : Math.max(0, chat.data.length - seenChat);
  useEffect(() => {
    // eslint-disable-next-line react-hooks/set-state-in-effect -- the open chat counts as read
    if (panel === "chat") setSeenChat(chat.data.length);
  }, [panel, chat.data.length]);

  const ended = meeting.data && (meeting.data.status === "ended" || meeting.data.status === "cancelled");
  const room = useRoomContext();
  useEffect(() => {
    if (ended) void room.disconnect();
  }, [ended, room]);
  // A host removed me: leave the room.
  useEffect(() => {
    if (me.data?.state === "removed") void room.disconnect();
  }, [me.data?.state, room]);

  const isOrganizer = session.status === "user" && meeting.data?.organizerId === session.uid;
  const tabs: { id: PanelTab; icon: React.ElementType; label: string; badge?: number }[] = [
    { id: "chat", icon: MessageSquareText, label: "Chat", badge: unread },
    { id: "people", icon: Users, label: "Participants", badge: isHost ? waiting.length : 0 },
    { id: "info", icon: Info, label: "Meeting info" },
  ];

  return (
    <div className="flex h-dvh gap-3 p-2 sm:p-3">
      {/* Icon rail */}
      <nav aria-label="Meeting" className="hidden w-16 shrink-0 flex-col items-center gap-2 rounded-panel bg-ink-900/90 py-4 ring-1 ring-white/6 sm:flex">
        <Logo variant={preview.organizerApp === "business" ? "business" : "messenger"} size={36} withName={false} className="mb-4" />
        {tabs.map((t) => (
          <RailButton key={t.id} active={panel === t.id} label={t.label} badge={t.badge} onClick={() => setPanel(panel === t.id ? null : t.id)}>
            <t.icon className="size-5" aria-hidden />
          </RailButton>
        ))}
      </nav>

      {/* Stage */}
      <section className="flex min-w-0 flex-1 flex-col gap-3">
        <Header title={preview.title} elapsed={formatDuration(now - joinedAt)} meetingId={meetingId} people={lkPeople.map((p) => p.name || p.identity)} />
        <div className="relative min-h-0 flex-1">
          {main && <Tile trackRef={main} large className="size-full" onClick={pinned ? () => setPinned(null) : undefined} />}
          <Controls />
          {isHost && <AdmitPopup meetingId={meetingId} waiting={waiting} onViewAll={() => setPanel("people")} />}
          {mediaError && (
            <div role="alert" className="absolute inset-x-0 top-5 mx-auto flex w-fit max-w-[90%] items-center gap-3 rounded-full bg-ink-950/85 px-4 py-2 text-xs text-warning">
              {mediaError}
              <button type="button" onClick={onDismissMediaError} aria-label="Dismiss"><X className="size-3.5" /></button>
            </div>
          )}
        </div>
        {others.length > 0 && (
          <div className="scroll-thin flex h-24 shrink-0 snap-x gap-2 overflow-x-auto sm:grid sm:h-32 sm:grid-cols-6 sm:gap-3 sm:overflow-visible">
            {shown.map((t) => (
              <Tile key={key(t)} trackRef={t} className="h-full w-32 shrink-0 snap-start sm:w-auto" onClick={() => setPinned(pinned === key(t) ? null : key(t))} />
            ))}
            {more > 0 && (
              <button type="button" onClick={() => setPanel("people")} className="flex h-full w-24 shrink-0 items-center justify-center rounded-card bg-ink-800 text-lg font-semibold text-white ring-1 ring-white/8 hover:bg-ink-700 sm:w-auto">
                +{more} more
              </button>
            )}
          </div>
        )}
      </section>

      {/* Right panel */}
      <AnimatePresence initial={false}>
        {panel && (
          <motion.aside
            key="panel"
            initial={{ opacity: 0, x: 24 }}
            animate={{ opacity: 1, x: 0 }}
            exit={{ opacity: 0, x: 24 }}
            transition={{ duration: 0.2 }}
            className="fixed inset-3 z-30 flex flex-col overflow-hidden rounded-panel bg-ink-900 ring-1 ring-white/8 lg:static lg:inset-auto lg:w-[360px] lg:shrink-0"
          >
            <div className="flex items-center justify-between border-b border-white/6 px-4 py-3">
              <div className="flex gap-1" role="tablist">
                {tabs.map((t) => (
                  <button key={t.id} role="tab" aria-selected={panel === t.id} type="button" onClick={() => setPanel(t.id)}
                    className={cn("rounded-full px-3 py-1.5 text-sm", panel === t.id ? "bg-white/10 font-medium text-white" : "text-muted hover:text-white")}>
                    {t.id === "chat" ? "Chat Room" : t.label}
                  </button>
                ))}
              </div>
              <button type="button" onClick={() => setPanel(null)} aria-label="Close panel" className="rounded-full p-1.5 text-muted hover:bg-white/8 hover:text-white"><X className="size-4" /></button>
            </div>
            {panel === "chat" && <ChatPanel meetingId={meetingId} me={me.data} messages={chat.data} canSend={me.data?.state === "admitted" && !ended} />}
            {panel === "people" && <PeoplePanel meetingId={meetingId} me={me.data} people={people.data} online={online} isHost={isHost} meeting={meeting.data} />}
            {panel === "info" && <InfoPanel meetingId={meetingId} preview={preview} meeting={meeting.data} isHost={isHost} isOrganizer={isOrganizer} onEnded={() => void room.disconnect()} />}
          </motion.aside>
        )}
      </AnimatePresence>

      {/* Small screens: panel buttons where the rail would be */}
      <div className="fixed right-4 top-1/3 z-20 flex flex-col gap-2 sm:hidden">
        {tabs.map((t) => (
          <RailButton key={t.id} active={panel === t.id} label={t.label} badge={t.badge} onClick={() => setPanel(t.id)}>
            <t.icon className="size-5" aria-hidden />
          </RailButton>
        ))}
      </div>
    </div>
  );
}

function RailButton({ active, label, badge, onClick, children }: { active: boolean; label: string; badge?: number; onClick: () => void; children: React.ReactNode }) {
  return (
    <button type="button" onClick={onClick} aria-label={label} title={label} aria-pressed={active}
      className={cn("relative flex size-11 items-center justify-center rounded-2xl transition", active ? "bg-accent text-white shadow-glow" : "bg-ink-900/90 text-muted hover:bg-white/8 hover:text-white")}>
      {children}
      {!!badge && badge > 0 && (
        <span className="absolute -right-1 -top-1 flex min-w-5 items-center justify-center rounded-full bg-danger px-1 text-[10px] font-semibold text-white">{badge}</span>
      )}
    </button>
  );
}

function Header({ title, elapsed, meetingId, people }: { title: string; elapsed: string; meetingId: string; people: string[] }) {
  const [copied, setCopied] = useState(false);
  const copy = async () => {
    await navigator.clipboard.writeText(meetingUrl(meetingId, window.location.origin));
    setCopied(true);
    setTimeout(() => setCopied(false), 1500);
  };
  const faces = people.slice(0, 4);
  return (
    <header className="flex shrink-0 items-center gap-3 rounded-panel bg-ink-900/90 px-4 py-2.5 ring-1 ring-white/6 sm:px-5 sm:py-3">
      <div className="min-w-0 flex-1">
        <h1 className="truncate font-semibold text-white">{title}</h1>
        <p className="flex items-center gap-2 text-xs text-muted">
          <span className="flex items-center gap-1.5 text-danger"><span className="size-2 animate-pulse rounded-full bg-danger" />Live</span>
          <span title="Time since you joined">{elapsed}</span>
        </p>
      </div>
      <div className="hidden -space-x-2 sm:flex" aria-label={`${people.length} in the meeting`}>
        {faces.map((n, i) => (
          <span key={i} title={n} className="flex size-8 items-center justify-center rounded-full bg-accent/30 text-[11px] font-semibold text-accent-300 ring-2 ring-ink-900">{initials(n)}</span>
        ))}
        {people.length > faces.length && <span className="flex size-8 items-center justify-center rounded-full bg-ink-700 text-[11px] text-white ring-2 ring-ink-900">+{people.length - faces.length}</span>}
      </div>
      <button type="button" onClick={() => void copy()} aria-label="Copy meeting link" className="inline-flex shrink-0 items-center gap-2 rounded-full bg-white/8 px-3 py-2 text-xs text-white ring-1 ring-white/10 hover:bg-white/14 sm:px-4">
        <Copy className="size-3.5" aria-hidden /> <span className="hidden sm:inline">{copied ? "Link copied" : "Copy meeting link"}</span>
        {copied && <span className="sm:hidden">Copied</span>}
      </button>
      {typeof navigator !== "undefined" && "share" in navigator && (
        <button type="button" aria-label="Share meeting link" onClick={() => void navigator.share({ title, url: meetingUrl(meetingId, window.location.origin) }).catch(() => undefined)}
          className="inline-flex shrink-0 items-center rounded-full bg-white/8 p-2 text-white ring-1 ring-white/10 hover:bg-white/14">
          <Share2 className="size-3.5" aria-hidden />
        </button>
      )}
    </header>
  );
}

function Controls() {
  const { localParticipant, isMicrophoneEnabled, isCameraEnabled, isScreenShareEnabled } = useLocalParticipant();
  const room = useRoomContext();
  const [error, setError] = useState<string | null>(null);
  const run = async (fn: () => Promise<unknown>) => {
    setError(null);
    try { await fn(); } catch (err) { setError(errorMessage(err, "Could not change that device.")); }
  };
  const btn = "flex size-11 items-center justify-center rounded-full transition sm:size-12";
  return (
    <div className="absolute inset-x-0 bottom-3 flex flex-col items-center gap-2 sm:bottom-5">
      {error && <p role="alert" className="rounded-full bg-ink-950/85 px-4 py-1.5 text-xs text-warning">{error}</p>}
      <div className="flex items-center gap-2 rounded-full bg-ink-950/70 p-1.5 ring-1 ring-white/10 backdrop-blur-xl sm:gap-3 sm:p-2">
        <button type="button" aria-pressed={isMicrophoneEnabled} aria-label={isMicrophoneEnabled ? "Mute" : "Unmute"} onClick={() => run(() => localParticipant.setMicrophoneEnabled(!isMicrophoneEnabled))}
          className={cn(btn, isMicrophoneEnabled ? "bg-white/12 text-white hover:bg-white/20" : "bg-danger text-white")}>
          {isMicrophoneEnabled ? <Mic className="size-5" /> : <MicOff className="size-5" />}
        </button>
        <button type="button" aria-pressed={isCameraEnabled} aria-label={isCameraEnabled ? "Turn camera off" : "Turn camera on"} onClick={() => run(() => localParticipant.setCameraEnabled(!isCameraEnabled))}
          className={cn(btn, isCameraEnabled ? "bg-white/12 text-white hover:bg-white/20" : "bg-danger text-white")}>
          {isCameraEnabled ? <Video className="size-5" /> : <VideoOff className="size-5" />}
        </button>
        <button type="button" aria-pressed={isScreenShareEnabled} aria-label={isScreenShareEnabled ? "Stop sharing" : "Share screen"} onClick={() => run(() => localParticipant.setScreenShareEnabled(!isScreenShareEnabled))}
          className={cn(btn, isScreenShareEnabled ? "bg-accent text-white" : "bg-white/12 text-white hover:bg-white/20")}>
          <MonitorUp className="size-5" />
        </button>
        <button type="button" aria-label="Leave meeting" onClick={() => void room.disconnect()} className={cn(btn, "w-16 bg-danger text-white hover:brightness-110")}>
          <PhoneOff className="size-5" />
        </button>
      </div>
    </div>
  );
}

/** "Pending – Admit / Deny" from the reference design. */
function AdmitPopup({ meetingId, waiting, onViewAll }: { meetingId: string; waiting: Participant[]; onViewAll: () => void }) {
  const [error, setError] = useState<string | null>(null);
  const first = waiting[0];
  const decide = async (admit: boolean) => {
    if (!first) return;
    setError(null);
    try { await meetingsApi.respond(meetingId, first.id, admit); } catch (err) { setError(errorMessage(err)); }
  };
  return (
    <AnimatePresence>
      {first && (
        <motion.div
          key="admit"
          initial={{ opacity: 0, y: -12 }}
          animate={{ opacity: 1, y: 0 }}
          exit={{ opacity: 0, y: -12 }}
          role="alertdialog"
          aria-label="Someone wants to join"
          className="absolute inset-x-3 top-3 z-10 rounded-card sm:inset-x-auto sm:right-5 sm:top-5 sm:w-72 bg-ink-900/95 p-4 shadow-glow ring-1 ring-white/10 backdrop-blur-xl"
        >
          <p className="text-xs font-semibold uppercase tracking-wider text-warning">Pending</p>
          <div className="mt-3 flex items-center gap-3">
            <span className="flex size-10 items-center justify-center rounded-full bg-accent/25 text-sm font-semibold text-accent-300">{initials(first.displayName)}</span>
            <div className="min-w-0">
              <p className="truncate text-sm font-medium text-white">{first.displayName}</p>
              <p className="text-xs text-muted">{first.kind === "guest" ? "Guest" : "ChitChat user"} · wants to join</p>
            </div>
          </div>
          <div className="mt-4 grid grid-cols-2 gap-2">
            <button type="button" onClick={() => void decide(true)} className="rounded-full bg-accent py-2 text-sm font-medium text-white hover:bg-accent-400">Admit</button>
            <button type="button" onClick={() => void decide(false)} className="rounded-full bg-white/8 py-2 text-sm text-white ring-1 ring-white/12 hover:bg-white/14">Deny</button>
          </div>
          {waiting.length > 1 && (
            <button type="button" onClick={onViewAll} className="mt-3 w-full text-center text-xs text-accent-300 hover:text-white">+{waiting.length - 1} more waiting · View all</button>
          )}
          {error && <p className="mt-2 text-xs text-danger" role="alert">{error}</p>}
        </motion.div>
      )}
    </AnimatePresence>
  );
}
