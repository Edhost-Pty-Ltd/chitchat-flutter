"use client";
// Meeting room — uses livekit-client directly (no @livekit/components-react)
// to avoid React 19 incompatibilities in that package.
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import {
  Room, RoomEvent, Track,
  type Participant, type TrackPublication, type RemoteTrackPublication,
} from "livekit-client";
import { Copy, Info, LogIn, Smartphone, PictureInPicture2, MessageSquareText, Mic, MicOff, MonitorUp, PhoneOff, Share2, SmilePlus, Users, Video, VideoOff, WifiOff, X } from "lucide-react";
import { sounds } from "../../lib/sounds";
import type { Session } from "@chitchat/auth";
import { meetingUrl } from "@chitchat/config";
import { errorMessage } from "@chitchat/firebase";
import {
  REACTIONS, formatDuration, initials, meetingsApi, useChat, useMeeting, useMyParticipant, useParticipants as useMeetingPeople, visibleTiles,
  type MeetingPreview, type Participant as MeetingParticipant,
} from "@chitchat/meetings";
import { Logo, cn } from "@chitchat/ui";
import type { DeviceChoices } from "./lobby";
import type { TrackRef } from "./tile";
import { Tile } from "./tile";
import { PipView, usePictureInPicture } from "./pip";
import { OtpSignInForm } from "./lobby";
import { Tip } from "../tip";
import { ErrorBoundary } from "../error-boundary";
import { ChatPanel } from "./chat-panel";
import { PeoplePanel } from "./people-panel";
import { InfoPanel } from "./info-panel";

export interface RoomAccess { token: string; url: string; role: string; identity: string; }
type PanelTab = "chat" | "people" | "info";

// ── Custom hook: all LiveKit state without @livekit/components-react ──────────

interface RoomState {
  participants: Participant[];
  localParticipant: Participant | null;
  isMicEnabled: boolean;
  isCamEnabled: boolean;
  isScreenSharing: boolean;
  tracks: TrackRef[];
}

export interface RoomEvents {
  onJoined: (name: string) => void;
  onLeft: (name: string) => void;
  onConnection: (state: "reconnecting" | "reconnected") => void;
  onReaction: (emoji: string, name: string, mine: boolean) => void;
  onMutedByHost: () => void;
}
const REACTION_TOPIC = "reaction";
function useRoom(access: RoomAccess, choices: DeviceChoices, onLeft: () => void, events: RoomEvents) {
  const roomRef = useRef<Room | null>(null);
  const eventsRef = useRef(events);
  const selfMuting = useRef(false);
  eventsRef.current = events;
  const unmounting = useRef(false);
  const [state, setState] = useState<RoomState>({
    participants: [], localParticipant: null,
    isMicEnabled: choices.audio, isCamEnabled: choices.video,
    isScreenSharing: false, tracks: [],
  });
  const [mediaError, setMediaError] = useState<string | null>(null);

  const buildTracks = useCallback((room: Room): TrackRef[] => {
    const refs: TrackRef[] = [];
    const addPub = (p: Participant, pub: TrackPublication) => {
      if (pub.source === Track.Source.Camera || pub.source === Track.Source.ScreenShare) {
        refs.push({ participant: p, publication: pub, source: pub.source });
      }
    };
    // Local
    for (const pub of room.localParticipant.trackPublications.values()) addPub(room.localParticipant, pub);
    // Remote
    for (const p of room.remoteParticipants.values()) {
      for (const pub of p.trackPublications.values()) addPub(p, pub);
    }
    return refs;
  }, []);

  const sync = useCallback((room: Room) => {
    const all = [room.localParticipant, ...room.remoteParticipants.values()];
    const local = room.localParticipant;
    setState({
      participants: all,
      localParticipant: local,
      isMicEnabled: local.isMicrophoneEnabled,
      isCamEnabled: local.isCameraEnabled,
      isScreenSharing: local.isScreenShareEnabled,
      tracks: buildTracks(room),
    });
  }, [buildTracks]);

  useEffect(() => {
    const room = new Room({ adaptiveStream: { pauseVideoInBackground: false }, dynacast: true });
    roomRef.current = room;

    const onAny = () => sync(room);
    room.on(RoomEvent.ParticipantConnected, (p) => { onAny(); eventsRef.current.onJoined(p.name || p.identity); })
      .on(RoomEvent.ParticipantDisconnected, (p) => { onAny(); eventsRef.current.onLeft(p.name || p.identity); })
      .on(RoomEvent.Reconnecting, () => eventsRef.current.onConnection("reconnecting"))
      .on(RoomEvent.Reconnected, () => { eventsRef.current.onConnection("reconnected"); onAny(); })
      .on(RoomEvent.DataReceived, (payload, participant, _kind, topic) => {
        if (topic !== REACTION_TOPIC) return;
        const emoji = new TextDecoder().decode(payload).slice(0, 8);
        if (!(REACTIONS as readonly string[]).includes(emoji)) return;
        eventsRef.current.onReaction(emoji, participant?.name || participant?.identity || "Someone", false);
      })
      .on(RoomEvent.TrackPublished, onAny)
      .on(RoomEvent.TrackUnpublished, onAny)
      .on(RoomEvent.TrackSubscribed, onAny)
      .on(RoomEvent.TrackUnsubscribed, onAny)
      .on(RoomEvent.TrackMuted, (pub, p) => {
        onAny();
        if (p.isLocal && pub.source === Track.Source.Microphone && !selfMuting.current) eventsRef.current.onMutedByHost();
      })
      .on(RoomEvent.TrackUnmuted, onAny)
      .on(RoomEvent.LocalTrackPublished, onAny)
      .on(RoomEvent.LocalTrackUnpublished, onAny)
      .on(RoomEvent.ParticipantMetadataChanged, onAny)
      .on(RoomEvent.ActiveSpeakersChanged, onAny)
      .on(RoomEvent.Disconnected, () => { if (!unmounting.current) onLeft(); });

    room.connect(access.url, access.token).then(async () => {
      if (choices.audio) await room.localParticipant.setMicrophoneEnabled(true).catch(() => {});
      if (choices.video) await room.localParticipant.setCameraEnabled(true).catch(() => {});
      sync(room);
    }).catch((err) => {
      setMediaError(errorMessage(err, "Could not connect to the meeting."));
    });

    return () => {
      unmounting.current = true;
      room.disconnect();
      roomRef.current = null;
    };
  // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []); // only on mount

  const toggleMic = useCallback(async () => {
    const room = roomRef.current;
    if (!room) return;
    try {
      selfMuting.current = true;
      await room.localParticipant.setMicrophoneEnabled(!room.localParticipant.isMicrophoneEnabled);
      setTimeout(() => { selfMuting.current = false; }, 500);
      sync(room);
    } catch { /* camera/mic blocked */ }
  }, [sync]);

  const toggleCam = useCallback(async () => {
    const room = roomRef.current;
    if (!room) return;
    try {
      await room.localParticipant.setCameraEnabled(!room.localParticipant.isCameraEnabled);
      sync(room);
    } catch { /* camera blocked */ }
  }, [sync]);

  const toggleScreen = useCallback(async () => {
    const room = roomRef.current;
    if (!room) return;
    try {
      await room.localParticipant.setScreenShareEnabled(!room.localParticipant.isScreenShareEnabled);
      sync(room);
    } catch { /* screen share denied */ }
  }, [sync]);

  const disconnect = useCallback(() => {
    roomRef.current?.disconnect();
  }, []);
  const sendReaction = useCallback((emoji: string) => {
    const room = roomRef.current;
    if (!room) return;
    eventsRef.current.onReaction(emoji, "You", true);
    void room.localParticipant
      .publishData(new TextEncoder().encode(emoji), { reliable: false, topic: REACTION_TOPIC })
      .catch(() => undefined);
  }, []);
  return { state, mediaError, toggleMic, toggleCam, toggleScreen, disconnect, sendReaction };
}

// ── Audio renderer — attaches remote audio tracks to hidden audio elements ───

function AudioRenderer({ participants }: { participants: Participant[] }) {
  const audioRefs = useRef<Map<string, HTMLAudioElement>>(new Map());

  useEffect(() => {
    for (const p of participants) {
      if (p.isLocal) continue;
      for (const pub of p.trackPublications.values()) {
        if (pub.kind !== Track.Kind.Audio || !pub.track) continue;
        const key = pub.trackSid;
        if (!audioRefs.current.has(key)) {
          const el = document.createElement("audio");
          el.autoplay = true;
          document.body.appendChild(el);
          pub.track.attach(el);
          audioRefs.current.set(key, el);
        }
      }
    }
    // Cleanup removed tracks
    for (const [sid, el] of audioRefs.current.entries()) {
      const exists = participants.some((p) =>
        !p.isLocal && [...p.trackPublications.values()].some((pub) => pub.trackSid === sid),
      );
      if (!exists) { el.remove(); audioRefs.current.delete(sid); }
    }
  });

  useEffect(() => () => {
    for (const el of audioRefs.current.values()) el.remove();
    audioRefs.current.clear();
  }, []);

  return null;
}

// ── Main room export ──────────────────────────────────────────────────────────

export function MeetingRoom({ meetingId, preview, session, access, choices, onLeft, onChoicesChange, onGuestSignedIn }: {
  meetingId: string; preview: MeetingPreview; session: Session;
  access: RoomAccess; choices: DeviceChoices; onLeft: () => void;
  /** Keeps the lobby choices in step, so a reconnect keeps mic/camera as they are. */
  onChoicesChange: (c: DeviceChoices) => void;
  /** A guest signed in during the call: swap to their ChitChat seat. */
  onGuestSignedIn: (ticket: string, pendingStickerId: string | null) => Promise<void>;
}) {
  const [toasts, setToasts] = useState<Toast[]>([]);
    const [offline, setOffline] = useState(false);
  const [noShare, setNoShare] = useState(false);
  const [floaters, setFloaters] = useState<Floater[]>([]);
  const toast = useCallback((text: string, tone: Toast["tone"] = "info") => {
    const id = Math.random().toString(36).slice(2);
    setToasts((t) => [...t.slice(-3), { id, text, tone }]);
    setTimeout(() => setToasts((t) => t.filter((x) => x.id !== id)), 3500);
  }, []);
  const { state, mediaError, toggleMic, toggleCam, toggleScreen, disconnect, sendReaction } = useRoom(access, choices, onLeft, {
    onJoined: (name) => { sounds.join(); toast(`${name} joined`, "join"); },
    onLeft: (name) => { sounds.leave(); toast(`${name} left`); },
    onMutedByHost: () => toast("A host muted you. Tap the mic to unmute."),
    onConnection: (c) => {
      if (c === "reconnecting") { setOffline(true); sounds.offline(); }
      else { setOffline(false); sounds.online(); toast("You're back online", "join"); }
    },
    onReaction: (emoji, name, mine) => {
      if (!mine) sounds.reaction();
      const id = Math.random().toString(36).slice(2);
      const left = 8 + Math.random() * 30;
      setFloaters((f) => [...f.slice(-24), { id, emoji, name, left }]);
      setTimeout(() => setFloaters((f) => f.filter((x) => x.id !== id)), 3200);
    },
  });
  useEffect(() => {
    onChoicesChange({ audio: state.isMicEnabled, video: state.isCamEnabled });
  // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [state.isMicEnabled, state.isCamEnabled]);

  // ── Guest signs in without leaving (stickers need a ChitChat account) ──
  const signedIn = session.status === "user";
  const [signIn, setSignIn] = useState<{ ticket: string; pending: string | null } | null>(null);
  const startSignIn = useCallback(async (pending: string | null) => {
    try {
      const { ticket } = await meetingsApi.guestUpgradeTicket(meetingId);
      setSignIn({ ticket, pending });
    } catch (err) {
      toast(errorMessage(err, "Could not start sign-in. Please try again."));
    }
  }, [meetingId, toast]);
  const saveSticker = useCallback(async (messageId: string) => {
    if (!signedIn) { await startSignIn(messageId); return; }
    try {
      const r = await meetingsApi.saveSticker(meetingId, messageId);
      toast(r.saved ? "Sticker saved to your ChitChat stickers" : r.reason === "yours" ? "This is already your sticker" : "You already have this sticker", "join");
    } catch (err) {
      toast(errorMessage(err, "Could not save the sticker."));
    }
  }, [signedIn, startSignIn, meetingId, toast]);
  // After the sign-in swap the room remounts: finish the sticker they wanted.
  useEffect(() => {
    // Only in the room that runs under the new account (not the guest one).
    if (!signedIn || session.status !== "user" || session.uid !== access.identity) return;
    const key = `cc-save-sticker:${meetingId}`;
    const pending = sessionStorage.getItem(key);
    if (!pending) return;
    sessionStorage.removeItem(key);
    void saveSticker(pending);
  }, [signedIn, session, access.identity, meetingId, saveSticker]);

  // Browser-level network loss (before LiveKit notices).
  useEffect(() => {
    const down = () => { setOffline(true); sounds.offline(); };
    const up = () => { setOffline(false); };
    window.addEventListener("offline", down);
    window.addEventListener("online", up);
    return () => { window.removeEventListener("offline", down); window.removeEventListener("online", up); };
  }, []);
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

  // End meeting when status changes
  useEffect(() => {
    const ended = meeting.data && (meeting.data.status === "ended" || meeting.data.status === "cancelled");
    if (ended) disconnect();
  }, [meeting.data, disconnect]);

  useEffect(() => {
    if (me.data?.state === "removed") disconnect();
  }, [me.data?.state, disconnect]);

  const tracks = state.tracks;
  const key = (t: TrackRef) => `${t.participant.identity}:${t.source}`;

  const main = useMemo(() => {
    if (pinned) { const f = tracks.find((t) => key(t) === pinned); if (f) return f; }
    const screen = tracks.find((t) => t.source === Track.Source.ScreenShare && t.publication?.track);
    if (screen) return screen;
    const remote = tracks.find((t) => !t.participant.isLocal && t.source === Track.Source.Camera);
    return remote ?? tracks[0];
  // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [tracks, pinned]);

  const others = tracks.filter((t) => t !== main);
  const { shown, more } = visibleTiles(others, 6);

  const pip = usePictureInPicture();
  const online = useMemo(() => new Set(state.participants.map((p) => p.identity)), [state.participants]);
  const micOn = useMemo(() => new Set(state.participants.filter((p) => {
    const mic = p.getTrackPublication(Track.Source.Microphone);
    return !!mic && !mic.isMuted;
  }).map((p) => p.identity)), [state.participants]);
  const waiting = people.data.filter((p) => p.state === "waiting");
  // New message from someone else: sound, plus a toast when the chat is closed.
  const lastChatId = useRef<string | null | undefined>(undefined);
  useEffect(() => {
    const last = chat.data[chat.data.length - 1];
    const prev = lastChatId.current;
    lastChatId.current = last?.id ?? null;
    if (prev === undefined || !last || last.id === prev || last.senderId === access.identity) return;
    sounds.message();
    if (panel !== "chat") toast(`${last.senderName}: ${last.text || last.fileName || (last.sticker ? "sent a sticker" : "sent a file")}`, "message");
  }, [chat.data, panel, access.identity, toast]);
  const unread = panel === "chat" ? 0 : Math.max(0, chat.data.length - seenChat);
  useEffect(() => {
    if (panel === "chat") setSeenChat(chat.data.length);
  }, [panel, chat.data.length]);

  const isOrganizer = session.status === "user" && meeting.data?.organizerId === session.uid;
  const tabs: { id: PanelTab; icon: React.ElementType; label: string; badge?: number }[] = [
    { id: "chat", icon: MessageSquareText, label: "Chat", badge: unread },
    { id: "people", icon: Users, label: "Participants", badge: isHost ? waiting.length : 0 },
    { id: "info", icon: Info, label: "Meeting info" },
  ];

  const ended = meeting.data && (meeting.data.status === "ended" || meeting.data.status === "cancelled");
  const canSend = me.data?.state === "admitted" && !ended;

  return (
    <div className="flex h-dvh gap-3 p-2 sm:p-3">
      <AudioRenderer participants={state.participants} />

      {/* Icon rail */}
      <nav aria-label="Meeting" className="hidden w-16 shrink-0 flex-col items-center gap-2 rounded-panel bg-ink-900/90 py-4 ring-1 ring-fg/6 sm:flex">
        <Logo variant={preview.organizerApp === "business" ? "business" : "messenger"} size={36} withName={false} className="mb-4" />
        {tabs.map((t) => (
          <RailButton key={t.id} active={panel === t.id} label={t.label} badge={t.badge} onClick={() => setPanel(panel === t.id ? null : t.id)}>
            <t.icon className="size-5" aria-hidden />
          </RailButton>
        ))}
      </nav>

      {/* Stage */}
      <section className="flex min-w-0 flex-1 flex-col gap-3">
        <Header title={preview.title} elapsed={formatDuration(now - joinedAt)} meetingId={meetingId} people={state.participants.map((p) => p.name || p.identity)} />
        <div className="relative min-h-0 flex-1">
          {main && (
            <Tile
              trackRef={main}
              large
              mainTile
              className="size-full"
              onClick={pinned ? () => setPinned(null) : undefined}
            />
          )}
          <Controls
            isMicEnabled={state.isMicEnabled}
            isCamEnabled={state.isCamEnabled}
            isScreenSharing={state.isScreenSharing}
            onToggleMic={() => void toggleMic()}
            onToggleCam={() => void toggleCam()}
                        onToggleScreen={() => {
              // Phone browsers have no screen capture (getDisplayMedia):
              // explain and offer the app, where sharing works.
              if (!state.isScreenSharing && !canShareScreenHere()) {
                setNoShare(true);
                return;
              }
              void toggleScreen();
            }}
            onLeave={() => disconnect()}
            onReact={sendReaction}
            pip={pip.supported ? { active: pip.active, toggle: () => void (pip.active ? pip.close() : pip.open()) } : undefined}
          />
          {pip.pipWindow && (
            <PipView
              pipWindow={pip.pipWindow}
              main={main}
              others={others}
              title={preview.title}
              isMicEnabled={state.isMicEnabled}
              isCamEnabled={state.isCamEnabled}
              onToggleMic={() => void toggleMic()}
              onToggleCam={() => void toggleCam()}
              onLeave={() => { pip.close(); disconnect(); }}
              onBack={() => { window.focus(); pip.close(); }}
            />
          )}
                    <Reactions items={floaters} />
          {noShare && (
            <div role="dialog" aria-modal="true" aria-labelledby="no-share-title"
              className="animate-toast-in fixed inset-0 z-50 flex items-end justify-center bg-black/60 p-4 backdrop-blur-sm sm:items-center"
              onClick={() => setNoShare(false)}>
              <div className="w-full max-w-sm rounded-panel bg-ink-900 p-6 ring-1 ring-fg/10" onClick={(e) => e.stopPropagation()}>
                <div className="mb-3 flex items-center gap-3">
                  <span className="flex size-10 items-center justify-center rounded-full bg-accent/20 text-accent-300"><MonitorUp className="size-5" aria-hidden /></span>
                  <h2 id="no-share-title" className="font-semibold text-fg">Share your screen from the app</h2>
                </div>
                <p className="text-sm text-muted">
                  Phone browsers don't allow websites to share the screen. Open this meeting in the ChitChat app to share your
                  phone's screen, or join from a computer.
                </p>
                <div className="mt-5 flex flex-col gap-2">
                  {session.status === "user" && (
                    <a href={`chitchat://meet/${encodeURIComponent(meetingId)}`}
                      className="flex items-center justify-center gap-2 rounded-full bg-accent px-4 py-2.5 text-sm font-semibold text-white hover:bg-accent-400">
                      <Smartphone className="size-4" aria-hidden /> Open in ChitChat
                    </a>
                  )}
                  <button type="button" onClick={() => setNoShare(false)}
                    className="rounded-full bg-fg/8 px-4 py-2.5 text-sm text-fg ring-1 ring-fg/12 hover:bg-fg/14">OK</button>
                </div>
              </div>
            </div>
          )}
          {signIn && (
            <div role="dialog" aria-modal="true" aria-labelledby="in-call-signin"
              className="animate-toast-in fixed inset-0 z-50 flex items-center justify-center bg-black/60 p-4 backdrop-blur-sm"
              onClick={() => setSignIn(null)}>
              <div className="w-full max-w-sm rounded-panel bg-ink-900 p-6 ring-1 ring-fg/10" onClick={(e) => e.stopPropagation()}>
                <div className="mb-4 flex items-start gap-3">
                  <span className="flex size-10 shrink-0 items-center justify-center rounded-full bg-accent/20 text-accent-300"><LogIn className="size-5" aria-hidden /></span>
                  <div className="min-w-0 flex-1">
                    <h2 id="in-call-signin" className="font-semibold text-fg">Sign in to ChitChat</h2>
                    <p className="mt-1 text-xs text-muted">
                      {signIn.pending ? "Save this sticker to your collection." : "Use your own ChitChat stickers."} You stay in the meeting while you sign in.
                    </p>
                  </div>
                  <Tip label="Close" side="left">
                    <button type="button" onClick={() => setSignIn(null)} aria-label="Close" className="rounded-full p-1.5 text-muted hover:bg-fg/8 hover:text-fg"><X className="size-4" /></button>
                  </Tip>
                </div>
                <OtpSignInForm
                  submitLabel="Verify and continue"
                  onSignedIn={async () => {
                    const s = signIn;
                    setSignIn(null);
                    if (s.pending) sessionStorage.setItem(`cc-save-sticker:${meetingId}`, s.pending);
                    try {
                      await onGuestSignedIn(s.ticket, s.pending);
                    } catch (err) {
                      toast(`Signed in, but your seat could not be moved: ${errorMessage(err)}`);
                    }
                  }}
                />
              </div>
            </div>
          )}
          <Toasts items={toasts} />
          {offline && (
            <div role="status" className="absolute inset-x-0 top-5 z-20 mx-auto flex w-fit items-center gap-2 rounded-full bg-warning/90 px-4 py-2 text-xs font-medium text-night shadow-lg">
              <WifiOff className="size-4" aria-hidden /> Connection lost. Reconnecting…
            </div>
          )}
          {isHost && <AdmitPopup meetingId={meetingId} waiting={waiting} onViewAll={() => setPanel("people")} />}
          {mediaError && (
            <div role="alert" className="absolute inset-x-0 top-5 mx-auto flex w-fit max-w-[90%] items-center gap-3 rounded-full bg-night/85 px-4 py-2 text-xs text-warning">
              {mediaError}
            </div>
          )}
        </div>
        {others.length > 0 && (
          <div className="scroll-thin flex h-24 shrink-0 snap-x gap-2 overflow-x-auto sm:grid sm:h-32 sm:grid-cols-6 sm:gap-3 sm:overflow-visible">
            {shown.map((t) => (
              <Tile key={key(t)} trackRef={t} className="h-full w-32 shrink-0 snap-start sm:w-auto" onClick={() => setPinned(pinned === key(t) ? null : key(t))} />
            ))}
            {more > 0 && (
              <button type="button" onClick={() => setPanel("people")} className="flex h-full w-24 shrink-0 items-center justify-center rounded-card bg-ink-800 text-lg font-semibold text-fg ring-1 ring-fg/8 hover:bg-ink-700 sm:w-auto">
                +{more} more
              </button>
            )}
          </div>
        )}
      </section>

      {/* Right panel */}
      {panel && (
        <aside className="fixed inset-3 z-30 flex flex-col overflow-hidden rounded-panel bg-ink-900 ring-1 ring-fg/8 lg:static lg:inset-auto lg:w-[360px] lg:shrink-0">
          <div className="flex items-center justify-between border-b border-fg/6 px-4 py-3">
            <div className="flex gap-1" role="tablist">
              {tabs.map((t) => (
                <button key={t.id} role="tab" aria-selected={panel === t.id} type="button" onClick={() => setPanel(t.id)}
                  className={cn("rounded-full px-3 py-1.5 text-sm", panel === t.id ? "bg-fg/10 font-medium text-fg" : "text-muted hover:text-fg")}>
                  {t.id === "chat" ? "Chat Room" : t.label}
                </button>
              ))}
            </div>
            <Tip label="Close panel" side="left"><button type="button" onClick={() => setPanel(null)} aria-label="Close panel" className="rounded-full p-1.5 text-muted hover:bg-fg/8 hover:text-fg"><X className="size-4" /></button></Tip>
          </div>
          {panel === "chat" && <ErrorBoundary compact><ChatPanel meetingId={meetingId} me={me.data} messages={chat.data} canSend={canSend} signedIn={signedIn} onSaveSticker={(id) => void saveSticker(id)} onSignIn={() => void startSignIn(null)} /></ErrorBoundary>}
          {panel === "people" && <ErrorBoundary compact><PeoplePanel meetingId={meetingId} me={me.data} people={people.data} online={online} micOn={micOn} isHost={isHost} meeting={meeting.data} /></ErrorBoundary>}
          {panel === "info" && <ErrorBoundary compact><InfoPanel meetingId={meetingId} preview={preview} meeting={meeting.data} isHost={isHost} isOrganizer={isOrganizer} onEnded={() => disconnect()} /></ErrorBoundary>}
        </aside>
      )}

      {/* Small screens panel buttons */}
      <div className="fixed right-4 top-1/3 z-20 flex flex-col gap-2 sm:hidden">
        {tabs.map((t) => (
          <RailButton side="top" key={t.id} active={panel === t.id} label={t.label} badge={t.badge} onClick={() => setPanel(panel === t.id ? null : t.id)}>
            <t.icon className="size-5" aria-hidden />
          </RailButton>
        ))}
      </div>
    </div>
  );
}

// ── Sub-components ────────────────────────────────────────────────────────────

function RailButton({ active, label, badge, onClick, children, side = "right" }: {
  active: boolean; label: string; badge?: number; onClick: () => void; children: React.ReactNode; side?: "right" | "top";
}) {
  return (
    <Tip label={label} side={side}>
    <button type="button" onClick={onClick} aria-label={label} aria-pressed={active}
      className={cn("relative flex size-11 items-center justify-center rounded-2xl transition", active ? "bg-accent text-white shadow-glow" : "bg-ink-900/90 text-muted hover:bg-fg/8 hover:text-fg")}>
      {children}
      {!!badge && badge > 0 && (
        <span className="absolute -right-1 -top-1 flex min-w-5 items-center justify-center rounded-full bg-danger px-1 text-[10px] font-semibold text-white">{badge}</span>
      )}
    </button>
    </Tip>
  );
}

function Header({ title, elapsed, meetingId, people }: {
  title: string; elapsed: string; meetingId: string; people: string[];
}) {
  const [copied, setCopied] = useState(false);
  const copy = async () => {
    await navigator.clipboard.writeText(meetingUrl(meetingId, window.location.origin));
    setCopied(true);
    setTimeout(() => setCopied(false), 1500);
  };
  const faces = people.slice(0, 4);
  return (
    <header className="flex shrink-0 items-center gap-3 rounded-panel bg-ink-900/90 px-4 py-2.5 ring-1 ring-fg/6 sm:px-5 sm:py-3">
      <div className="min-w-0 flex-1">
        <h1 className="truncate font-semibold text-fg">{title}</h1>
        <p className="flex items-center gap-2 text-xs text-muted">
          <span className="flex items-center gap-1.5 text-danger"><span className="size-2 animate-pulse rounded-full bg-danger" />Live</span>
          <span>{elapsed}</span>
        </p>
      </div>
      <div className="hidden -space-x-2 sm:flex">
        {faces.map((n, i) => (
          <span key={i} title={n} className="flex size-8 items-center justify-center rounded-full bg-accent/30 text-[11px] font-semibold text-accent-300 ring-2 ring-ink-900">{initials(n)}</span>
        ))}
        {people.length > faces.length && <span className="flex size-8 items-center justify-center rounded-full bg-ink-700 text-[11px] text-fg ring-2 ring-ink-900">+{people.length - faces.length}</span>}
      </div>
      <Tip label="Copy meeting link" side="bottom"><button type="button" onClick={() => void copy()} aria-label="Copy meeting link" className="inline-flex shrink-0 items-center gap-2 rounded-full bg-fg/8 px-3 py-2 text-xs text-fg ring-1 ring-fg/10 hover:bg-fg/14 sm:px-4">
        <Copy className="size-3.5" aria-hidden /> <span className="hidden sm:inline">{copied ? "Link copied" : "Copy link"}</span>
      </button></Tip>
      {typeof navigator !== "undefined" && "share" in navigator && (
        <Tip label="Share" side="bottom"><button type="button" aria-label="Share" onClick={() => void navigator.share({ title, url: meetingUrl(meetingId, window.location.origin) }).catch(() => undefined)}
          className="inline-flex shrink-0 items-center rounded-full bg-fg/8 p-2 text-fg ring-1 ring-fg/10 hover:bg-fg/14">
          <Share2 className="size-3.5" aria-hidden />
        </button></Tip>
      )}
    </header>
  );
}

/** Desktop browsers can share the screen; phone and tablet browsers cannot. */
function canShareScreenHere(): boolean {
  if (typeof navigator === "undefined") return false;
  const mobile = /Android|iPhone|iPad|iPod|Mobile/i.test(navigator.userAgent)
    || (navigator.platform === "MacIntel" && navigator.maxTouchPoints > 1); // iPadOS reports a Mac
  return !mobile && typeof navigator.mediaDevices?.getDisplayMedia === "function";
}

interface Toast { id: string; text: string; tone: "info" | "join" | "message"; }
interface Floater { id: string; emoji: string; name: string; left: number; }
function Toasts({ items }: { items: Toast[] }) {
  return (
    <div aria-live="polite" className="pointer-events-none absolute right-3 top-3 z-20 flex w-72 max-w-[80%] flex-col items-end gap-2">
      {items.map((t) => (
        <div key={t.id} className="animate-toast-in flex max-w-full items-center gap-2 rounded-2xl bg-night/85 px-3.5 py-2.5 text-xs text-white shadow-lg ring-1 ring-white/10 backdrop-blur">
          <span className={cn("size-2 shrink-0 rounded-full", t.tone === "join" ? "bg-success" : t.tone === "message" ? "bg-accent" : "bg-white/50")} />
          <span className="truncate">{t.text}</span>
        </div>
      ))}
    </div>
  );
}
function Reactions({ items }: { items: Floater[] }) {
  return (
    <div aria-hidden className="pointer-events-none absolute inset-0 z-10 overflow-hidden">
      {items.map((r) => (
        <div key={r.id} className="animate-reaction-float absolute bottom-20 flex flex-col items-center" style={{ left: `${r.left}%` }}>
          <span className="text-4xl drop-shadow-lg sm:text-5xl">{r.emoji}</span>
          <span className="mt-1 rounded-full bg-night/70 px-2 py-0.5 text-[10px] text-white">{r.name}</span>
        </div>
      ))}
    </div>
  );
}
function ReactionButton({ onReact, className }: { onReact: (emoji: string) => void; className: string }) {
  const [open, setOpen] = useState(false);
  const wrap = useRef<HTMLDivElement>(null);
  useEffect(() => {
    if (!open) return;
    const close = (e: PointerEvent) => { if (!wrap.current?.contains(e.target as Node)) setOpen(false); };
    window.addEventListener("pointerdown", close);
    return () => window.removeEventListener("pointerdown", close);
  }, [open]);
  return (
    <div ref={wrap} className="relative">
      {open && (
        <div role="menu" className="animate-toast-in absolute bottom-full left-1/2 mb-3 flex -translate-x-1/2 gap-1 rounded-full bg-night/90 p-1.5 ring-1 ring-white/10 backdrop-blur-xl">
          {REACTIONS.map((e) => (
            <button key={e} type="button" role="menuitem" aria-label={`React ${e}`} onClick={() => onReact(e)}
              className="flex size-10 items-center justify-center rounded-full text-2xl transition hover:scale-125 hover:bg-white/10">
              {e}
            </button>
          ))}
        </div>
      )}
      <Tip label="Send a reaction" side="top">
      <button type="button" aria-label="Send a reaction" aria-expanded={open} onClick={() => setOpen((o) => !o)}
        className={cn(className, open ? "bg-accent text-white" : "bg-white/12 text-white hover:bg-white/20")}>
        <SmilePlus className="size-5" />
      </button>
      </Tip>
    </div>
  );
}
function Controls({ isMicEnabled, isCamEnabled, isScreenSharing, onToggleMic, onToggleCam, onToggleScreen, onLeave, onReact, pip }: {
  isMicEnabled: boolean; isCamEnabled: boolean; isScreenSharing: boolean;
  onToggleMic: () => void; onToggleCam: () => void; onToggleScreen: () => void; onLeave: () => void;
  onReact: (emoji: string) => void;
  pip?: { active: boolean; toggle: () => void };
}) {
  const btn = "flex size-11 items-center justify-center rounded-full transition sm:size-12";
  return (
    <div className="absolute inset-x-0 bottom-3 z-20 flex flex-col items-center gap-2 sm:bottom-5">
      <div className="flex items-center gap-2 rounded-full bg-night/70 p-1.5 ring-1 ring-white/10 backdrop-blur-xl sm:gap-3 sm:p-2">
        <Tip label={isMicEnabled ? "Mute" : "Unmute"} side="top"><button type="button" aria-pressed={isMicEnabled} aria-label={isMicEnabled ? "Mute microphone" : "Unmute microphone"} onClick={onToggleMic}
          className={cn(btn, isMicEnabled ? "bg-white/12 text-white hover:bg-white/20" : "bg-danger text-white")}>
          {isMicEnabled ? <Mic className="size-5" /> : <MicOff className="size-5" />}
        </button></Tip>
        <Tip label={isCamEnabled ? "Camera off" : "Camera on"} side="top"><button type="button" aria-pressed={isCamEnabled} aria-label={isCamEnabled ? "Turn camera off" : "Turn camera on"} onClick={onToggleCam}
          className={cn(btn, isCamEnabled ? "bg-white/12 text-white hover:bg-white/20" : "bg-danger text-white")}>
          {isCamEnabled ? <Video className="size-5" /> : <VideoOff className="size-5" />}
        </button></Tip>
        <Tip label={isScreenSharing ? "Stop sharing" : "Share screen"} side="top"><button type="button" aria-pressed={isScreenSharing} aria-label={isScreenSharing ? "Stop sharing" : "Share screen"} onClick={onToggleScreen}
          className={cn(btn, isScreenSharing ? "bg-accent text-white" : "bg-white/12 text-white hover:bg-white/20")}>
          <MonitorUp className="size-5" />
        </button></Tip>
        <ReactionButton onReact={onReact} className={btn} />
        {pip && (
          <Tip label={pip.active ? "Close picture-in-picture" : "Picture-in-picture"} side="top"><button type="button" aria-pressed={pip.active} aria-label={pip.active ? "Close picture-in-picture" : "Picture-in-picture"} onClick={pip.toggle}
            className={cn(btn, "hidden sm:flex", pip.active ? "bg-accent text-white" : "bg-white/12 text-white hover:bg-white/20")}>
            <PictureInPicture2 className="size-5" />
          </button></Tip>
        )}
        <Tip label="Leave" side="top"><button type="button" aria-label="Leave meeting" onClick={onLeave} className={cn(btn, "w-16 bg-danger text-white hover:brightness-110")}>
          <PhoneOff className="size-5" />
        </button></Tip>
      </div>
    </div>
  );
}

function AdmitPopup({ meetingId, waiting, onViewAll }: {
  meetingId: string; waiting: MeetingParticipant[]; onViewAll: () => void;
}) {
  const [error, setError] = useState<string | null>(null);
  const first = waiting[0];
  if (!first) return null;
  const decide = async (admit: boolean) => {
    setError(null);
    try { await meetingsApi.respond(meetingId, first.id, admit); } catch (err) { setError(errorMessage(err)); }
  };
  return (
    <div role="alertdialog" aria-label="Someone wants to join"
      className="absolute inset-x-3 top-3 z-10 rounded-card sm:inset-x-auto sm:right-5 sm:top-5 sm:w-72 bg-ink-900/95 p-4 shadow-glow ring-1 ring-fg/10 backdrop-blur-xl">
      <p className="text-xs font-semibold uppercase tracking-wider text-warning">Pending</p>
      <div className="mt-3 flex items-center gap-3">
        <span className="flex size-10 items-center justify-center rounded-full bg-accent/25 text-sm font-semibold text-accent-300">{initials(first.displayName)}</span>
        <div className="min-w-0">
          <p className="truncate text-sm font-medium text-fg">{first.displayName}</p>
          <p className="text-xs text-muted">{first.kind === "guest" ? "Guest" : "ChitChat user"} · wants to join</p>
        </div>
      </div>
      <div className="mt-4 grid grid-cols-2 gap-2">
        <button type="button" onClick={() => void decide(true)} className="rounded-full bg-accent py-2 text-sm font-medium text-white hover:bg-accent-400">Admit</button>
        <button type="button" onClick={() => void decide(false)} className="rounded-full bg-fg/8 py-2 text-sm text-fg ring-1 ring-fg/12 hover:bg-fg/14">Deny</button>
      </div>
      {waiting.length > 1 && (
        <button type="button" onClick={onViewAll} className="mt-3 w-full text-center text-xs text-accent-300 hover:text-fg">+{waiting.length - 1} more · View all</button>
      )}
      {error && <p className="mt-2 text-xs text-danger" role="alert">{error}</p>}
    </div>
  );
}
