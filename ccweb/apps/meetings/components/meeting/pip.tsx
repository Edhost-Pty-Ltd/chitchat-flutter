"use client";
// Picture-in-picture for the meeting room.
//
// Chrome and Edge (116+) have Document Picture-in-Picture: a small always-on-top
// window we render real React into, so the call keeps its tiles and controls
// while the person scrolls or works in another tab or app. Safari and others
// get the classic video picture-in-picture of the main speaker's video instead.
import { useCallback, useEffect, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { ArrowUpRight, Mic, MicOff, PhoneOff, Video, VideoOff } from "lucide-react";
import { cn } from "@chitchat/ui";
import { Tile, type TrackRef } from "./tile";

interface DocumentPictureInPicture {
  requestWindow(options?: { width?: number; height?: number; disallowReturnToOpener?: boolean }): Promise<Window>;
  window: Window | null;
}
declare global {
  interface Window { documentPictureInPicture?: DocumentPictureInPicture }
}

function docPip(): DocumentPictureInPicture | null {
  return typeof window !== "undefined" && window.documentPictureInPicture ? window.documentPictureInPicture : null;
}

/** Copy the page's styles (Tailwind, fonts, theme) into the PiP window. */
function copyStyles(target: Window) {
  for (const sheet of [...document.styleSheets]) {
    try {
      const style = target.document.createElement("style");
      style.textContent = [...sheet.cssRules].map((r) => r.cssText).join("\n");
      target.document.head.appendChild(style);
    } catch {
      if (!sheet.href) continue;
      const link = target.document.createElement("link");
      link.rel = "stylesheet";
      link.href = sheet.href;
      target.document.head.appendChild(link);
    }
  }
  target.document.documentElement.className = document.documentElement.className;
  target.document.body.className = "h-full overflow-hidden bg-ink-950 font-sans text-fg";
  target.document.title = document.title;
}

type WebkitVideo = HTMLVideoElement & {
  webkitSupportsPresentationMode?: (mode: string) => boolean;
  webkitSetPresentationMode?: (mode: string) => void;
  webkitPresentationMode?: string;
};

/** Phones: the standard video PiP (Chrome Android, iOS 14+) or Safari's own API. */
function videoPipSupported(): boolean {
  if (typeof document === "undefined") return false;
  if ("pictureInPictureEnabled" in document && document.pictureInPictureEnabled) return true;
  const v = document.createElement("video") as WebkitVideo;
  return typeof v.webkitSupportsPresentationMode === "function" && v.webkitSupportsPresentationMode("picture-in-picture");
}

/** Find the main tile's <video> for the classic video PiP fallback. */
function mainVideo(): HTMLVideoElement | null {
  return document.querySelector<HTMLVideoElement>("[data-main-tile] video");
}

export function usePictureInPicture() {
  const [pipWindow, setPipWindow] = useState<Window | null>(null);
  const [videoPip, setVideoPip] = useState(false);
  const [supported, setSupported] = useState(false);
  const opening = useRef(false);

  useEffect(() => {
    // Feature detection only after mount (SSR has no window).
    // eslint-disable-next-line react-hooks/set-state-in-effect -- browser capability check
        setSupported(!!docPip() || videoPipSupported());
  }, []);

  const close = useCallback(() => {
    pipWindow?.close();
    setPipWindow(null);
    if (document.pictureInPictureElement) void document.exitPictureInPicture().catch(() => undefined);
    setVideoPip(false);
  }, [pipWindow]);

    /** Returns false when there is no video to float (main stage camera off). */
  const open = useCallback(async (): Promise<boolean> => {
    if (opening.current || pipWindow || videoPip) return true;
    opening.current = true;
    try {
      const api = docPip();
      if (api) {
        const w = await api.requestWindow({ width: 380, height: 260 });
        copyStyles(w);
        w.addEventListener("pagehide", () => setPipWindow(null), { once: true });
                setPipWindow(w);
        return true;
      }
      const v = mainVideo() as WebkitVideo | null;
      if (!v) return false;
      if ("pictureInPictureEnabled" in document && document.pictureInPictureEnabled && v.requestPictureInPicture) {
        await v.requestPictureInPicture();
        setVideoPip(true);
        v.addEventListener("leavepictureinpicture", () => setVideoPip(false), { once: true });
        return true;
      }
      if (typeof v.webkitSetPresentationMode === "function") {
        // Older iOS Safari.
        v.webkitSetPresentationMode("picture-in-picture");
        setVideoPip(true);
        const onMode = () => {
          if (v.webkitPresentationMode !== "picture-in-picture") {
            setVideoPip(false);
            v.removeEventListener("webkitpresentationmodechanged", onMode);
          }
        };
        v.addEventListener("webkitpresentationmodechanged", onMode);
        return true;
      }
      return false;
    } catch {
      /* the browser refused (no user gesture, or the window is already open) */
      return true;
    } finally {
      opening.current = false;
    }
  }, [pipWindow, videoPip]);

  // Chrome can open it by itself when the person switches tabs during a call.
  useEffect(() => {
    if (!docPip() || !("mediaSession" in navigator)) return;
    try {
      navigator.mediaSession.setActionHandler("enterpictureinpicture" as MediaSessionAction, () => void open());
    } catch { /* not supported in this browser */ }
    return () => {
      try { navigator.mediaSession.setActionHandler("enterpictureinpicture" as MediaSessionAction, null); } catch { /* ignore */ }
    };
  }, [open]);

  // Leaving the room closes the floating window.
  useEffect(() => () => { pipWindow?.close(); }, [pipWindow]);

  return { supported, active: !!pipWindow || videoPip, pipWindow, open, close };
}

/** The mini meeting rendered inside the Document PiP window. */
export function PipView({ pipWindow, main, others, title, isMicEnabled, isCamEnabled, onToggleMic, onToggleCam, onLeave, onBack }: {
  pipWindow: Window;
  main: TrackRef | undefined;
  others: TrackRef[];
  title: string;
  isMicEnabled: boolean;
  isCamEnabled: boolean;
  onToggleMic: () => void;
  onToggleCam: () => void;
  onLeave: () => void;
  onBack: () => void;
}) {
  const btn = "flex size-9 items-center justify-center rounded-full transition";
  const strip = others.slice(0, 3);
  return createPortal(
    <div className="group relative flex h-dvh flex-col gap-1.5 p-1.5">
      <div className="relative min-h-0 flex-1">
        {main && <Tile trackRef={main} large className="size-full" />}
        <div className="absolute inset-x-0 top-0 flex items-center justify-between gap-2 p-2 opacity-0 transition group-hover:opacity-100">
          <span className="truncate rounded-full bg-night/70 px-2.5 py-1 text-[11px] text-white backdrop-blur">{title}</span>
          <button type="button" onClick={onBack} aria-label="Back to the meeting tab" title="Back to the meeting tab"
            className="flex size-7 items-center justify-center rounded-full bg-night/70 text-white hover:bg-night">
            <ArrowUpRight className="size-4" />
          </button>
        </div>
        <div className="absolute inset-x-0 bottom-2 flex justify-center">
          <div className="flex items-center gap-1.5 rounded-full bg-night/75 p-1 ring-1 ring-white/10 backdrop-blur-xl">
            <button type="button" onClick={onToggleMic} aria-label={isMicEnabled ? "Mute" : "Unmute"}
              className={cn(btn, isMicEnabled ? "bg-white/12 text-white hover:bg-white/20" : "bg-danger text-white")}>
              {isMicEnabled ? <Mic className="size-4" /> : <MicOff className="size-4" />}
            </button>
            <button type="button" onClick={onToggleCam} aria-label={isCamEnabled ? "Camera off" : "Camera on"}
              className={cn(btn, isCamEnabled ? "bg-white/12 text-white hover:bg-white/20" : "bg-danger text-white")}>
              {isCamEnabled ? <Video className="size-4" /> : <VideoOff className="size-4" />}
            </button>
            <button type="button" onClick={onLeave} aria-label="Leave" className={cn(btn, "w-12 bg-danger text-white hover:brightness-110")}>
              <PhoneOff className="size-4" />
            </button>
          </div>
        </div>
      </div>
      {strip.length > 0 && (
        <div className="grid h-16 shrink-0 grid-cols-3 gap-1.5">
          {strip.map((t) => <Tile key={`${t.participant.identity}:${t.source}`} trackRef={t} className="h-full" />)}
        </div>
      )}
    </div>,
    pipWindow.document.body,
  );
}
