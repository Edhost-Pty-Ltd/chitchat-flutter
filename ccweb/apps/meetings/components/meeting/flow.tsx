"use client";
// Meeting entry: lobby → (waiting room) → room. The server decides who gets
// in (functions meetings.service.ts); this only walks people through it.
import Link from "next/link";
import { use, useCallback, useEffect, useState } from "react";
import { Loader2 } from "lucide-react";
import { ensureGuest, signInFromUrl, useSession } from "@chitchat/auth";
import { errorMessage } from "@chitchat/firebase";
import { isOpen, meetingsApi, statusLabel, useMyParticipant, type MeetingPreview } from "@chitchat/meetings";
import { Button } from "@chitchat/ui";
import { FullScreenMessage } from "../shell";
import { ErrorBoundary } from "../error-boundary";
import { Lobby, type DeviceChoices } from "./lobby";
import { MeetingRoom, type RoomAccess } from "./room";

type Phase = "lobby" | "waiting" | "connecting" | "room" | "left";

export function MeetingFlow({ params }: { params: Promise<{ id: string }> }) {
  const { id } = use(params);
  const session = useSession();
  const [preview, setPreview] = useState<MeetingPreview | null>(null);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [phase, setPhase] = useState<Phase>("lobby");
  const [access, setAccess] = useState<RoomAccess | null>(null);
  const [choices, setChoices] = useState<DeviceChoices>({ audio: true, video: true });
  const [joinError, setJoinError] = useState<string | null>(null);
  const uid = session.status === "user" || session.status === "guest" ? session.uid : null;
  const mine = useMyParticipant(id, phase === "waiting" ? uid : null);
  // "Open in browser" from the app: #signin=<code> signs in as the user first.
  const [urlSignIn, setUrlSignIn] = useState<"pending" | "done">("pending");
  const [notice, setNotice] = useState<string | null>(null);
  useEffect(() => {
    let live = true;
    signInFromUrl()
      .catch((err) => { if (live) setNotice(errorMessage(err, "That sign-in link did not work.") + " You can still join below."); })
      .finally(() => { if (live) setUrlSignIn("done"); });
    return () => { live = false; };
  }, []);

  const loadPreview = useCallback(async () => {
    try {
      setPreview(await meetingsApi.preview(id));
      setLoadError(null);
    } catch (err) {
      setLoadError(errorMessage(err, "Could not open this meeting."));
    }
  }, [id]);

  // Everyone needs a session to ask about a meeting; visitors get a guest one.
  useEffect(() => {
    if (session.status === "loading" || urlSignIn === "pending") return;
    if (session.status === "signed-out") {
      ensureGuest().catch((err) => setLoadError(errorMessage(err, "Could not start a guest session.")));
      return;
    }
    // eslint-disable-next-line react-hooks/set-state-in-effect -- fetches the preview for this session
    void loadPreview();
  }, [session.status, uid, urlSignIn, loadPreview]);

  // Reloaded the page while waiting: go back to the waiting room.
  // If we are now invited/host (signed in after knocking), enter immediately.
  useEffect(() => {
    // eslint-disable-next-line react-hooks/set-state-in-effect -- follows the server state
    if (preview?.myState === "waiting" && !preview?.invited && !preview?.isHost) {
      setPhase((p) => (p === "lobby" ? "waiting" : p));
    }
  }, [preview?.myState, preview?.invited, preview?.isHost]);

  const enterRoom = useCallback(async () => {
    setPhase("connecting");
    try {
      const r = await meetingsApi.joinRoom(id);
      setAccess({ token: r.token, url: r.url, role: r.role, identity: r.identity });
      setPhase("room");
    } catch (err) {
      setJoinError(errorMessage(err, "Could not join the meeting."));
      setPhase("lobby");
      void loadPreview();
    }
  }, [id, loadPreview]);

  // Waiting room: my participants row changes when a host decides.
  useEffect(() => {
    // If the preview re-fetched and we are now the host/invitee while waiting,
    // enter the room immediately — organizers should never wait for themselves.
    if ((preview?.invited || preview?.isHost) && phase === "waiting") {
      void enterRoom();
      return;
    }
    if (phase !== "waiting" || !mine.data) return;
    if (mine.data.state === "admitted") {
      // eslint-disable-next-line react-hooks/set-state-in-effect -- the host admitted us
      void enterRoom();
    } else if (mine.data.state === "denied" || mine.data.state === "removed") {
      setPhase("lobby");
      void loadPreview();
    }
  }, [phase, mine.data, enterRoom, loadPreview, preview?.invited, preview?.isHost]);

  // A guest signed in during the call: take over the seat under the ChitChat
  // account, then reconnect with a fresh token. The room remounts (key) and
  // rejoins on its own; the person never goes back through the lobby.
  const upgradeGuest = useCallback(async (ticket: string) => {
    await meetingsApi.claimGuestSeat(ticket);
    const r = await meetingsApi.joinRoom(id);
    setAccess({ token: r.token, url: r.url, role: r.role, identity: r.identity });
    void loadPreview();
  }, [id, loadPreview]);
  const requestJoin = async (accessCode: string, displayName?: string, avatar?: string) => {
    setJoinError(null);
    try {
      // Always fetch a fresh preview first — the user may have just signed in
      // via OTP and their uid now identifies them as the organizer/invitee.
      const fresh = await meetingsApi.preview(id);
      setPreview(fresh);

      // Organizer or invitee: go straight in — no waiting room.
      if (fresh.invited || fresh.isHost || fresh.myState === "admitted") {
        await enterRoom();
        return;
      }

      // Everyone else: knock (puts them in the waiting room for the host).
      const { state } = accessCode
        ? await meetingsApi.requestJoin(id, accessCode, displayName)
        : await meetingsApi.knock(id, displayName, avatar);
      if (state === "admitted") await enterRoom();
      else setPhase("waiting");
    } catch (err) {
      setJoinError(errorMessage(err, "Could not join. Please try again."));
    }
  };

  if (loadError) {
    return (
      <FullScreenMessage title="Meeting not available" body={loadError}>
        <Link href="/" className="rounded-full bg-fg/8 px-5 py-2.5 text-sm text-fg ring-1 ring-fg/12">Back</Link>
      </FullScreenMessage>
    );
  }
  if (!preview || session.status === "loading") {
    return <div className="flex min-h-dvh items-center justify-center"><Loader2 className="size-8 animate-spin text-accent" aria-label="Loading" /></div>;
  }
  if (!isOpen(preview.status)) {
    return (
      <FullScreenMessage title={preview.title} body={`This meeting is ${statusLabel(preview.status).toLowerCase()}.`}>
        <Link href="/" className="rounded-full bg-fg/8 px-5 py-2.5 text-sm text-fg ring-1 ring-fg/12">Back to meetings</Link>
      </FullScreenMessage>
    );
  }

  if (phase === "room" && access) {
    return (
      <ErrorBoundary>
        <MeetingRoom
          key={access.identity}
          meetingId={id}
          preview={preview}
          session={session}
          access={access}
          choices={choices}
          onLeft={() => { setAccess(null); setPhase("left"); void loadPreview(); }}
          onChoicesChange={setChoices}
          onGuestSignedIn={upgradeGuest}
        />
      </ErrorBoundary>
    );
  }
  if (phase === "left") {
    const removed = preview.myState === "removed";
    return (
      <FullScreenMessage
        title={removed ? "A host removed you from the meeting" : "You left the meeting"}
        body={removed ? `You can ask to join "${preview.title}" again. A host will let you back in.` : preview.title}
      >
        <Button onClick={() => void (removed ? requestJoin("") : enterRoom())}>{removed ? "Ask to rejoin" : "Rejoin"}</Button>
        {joinError && <p className="w-full text-center text-sm text-danger" role="alert">{joinError}</p>}
        <Link href="/" className="rounded-full bg-fg/8 px-5 py-2.5 text-sm text-fg ring-1 ring-fg/12">Home</Link>
      </FullScreenMessage>
    );
  }
  if (phase === "waiting" || phase === "connecting") {
    return (
      <FullScreenMessage
        title={phase === "waiting" ? "Waiting for the host" : "Joining…"}
        body={phase === "waiting" ? `You asked to join "${preview.title}". A host will let you in soon.` : preview.title}
      >
        <Loader2 className="size-6 animate-spin text-accent" aria-hidden />
        {phase === "waiting" && (
          <button
            type="button"
            onClick={() => void requestJoin("")}
            className="mt-2 rounded-full bg-fg/8 px-5 py-2 text-sm text-fg ring-1 ring-fg/12 hover:bg-fg/14"
          >
            Try joining again
          </button>
        )}
      </FullScreenMessage>
    );
  }

  return (
    <Lobby
      meetingId={id}
      preview={preview}
      session={session}
      choices={choices}
      onChoices={setChoices}
      error={joinError}
      notice={notice}
      onJoinInvited={() => void requestJoin("")}
      onRejoin={() => void enterRoom()}
      onRequest={(code, name) => requestJoin(code, name)}
      onGuest={(name, avatar) => requestJoin("", name, avatar)}
    />
  );
}
