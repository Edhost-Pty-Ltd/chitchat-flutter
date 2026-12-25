"use client";
import { Track } from "livekit-client";
import { VideoTrack, isTrackReference, useIsMuted, useIsSpeaking, type TrackReferenceOrPlaceholder } from "@livekit/components-react";
import { MicOff, MonitorUp } from "lucide-react";
import { initials, usePhotoUrl } from "@chitchat/meetings";
import { cn } from "@chitchat/ui";

export function participantMeta(metadata: string | undefined): { kind: "user" | "guest"; role: string; photoPath: string | null } {
  try {
    const m = JSON.parse(metadata ?? "{}") as { kind?: string; role?: string; photoPath?: string | null };
    return { kind: m.kind === "user" ? "user" : "guest", role: m.role ?? "participant", photoPath: m.photoPath ?? null };
  } catch {
    return { kind: "user", role: "participant", photoPath: null };
  }
}

/** One person (or a screen share). Speaking adds the accent ring. */
export function Tile({ trackRef, large, className, onClick }: {
  trackRef: TrackReferenceOrPlaceholder; large?: boolean; className?: string; onClick?: () => void;
}) {
  const p = trackRef.participant;
  const speaking = useIsSpeaking(p);
  const micMuted = useIsMuted({ participant: p, source: Track.Source.Microphone });
  const camMuted = useIsMuted(trackRef);
  const screen = trackRef.source === Track.Source.ScreenShare;
  const hasVideo = isTrackReference(trackRef) && !camMuted;
  const name = p.name || p.identity;
  const meta = participantMeta(p.metadata);
  // ChitChat profile photo when the camera is off (guests cannot read photos).
  const photo = usePhotoUrl(meta.kind === "user" && !screen ? meta.photoPath : null);

  return (
    <div
      onClick={onClick}
      className={cn(
        "group relative overflow-hidden bg-ink-800 ring-1 transition",
        large ? "rounded-panel" : "rounded-card",
        speaking && !screen ? "ring-2 ring-accent shadow-glow" : "ring-white/8",
        onClick && "cursor-pointer",
        className,
      )}
    >
      {hasVideo ? (
        <VideoTrack
          trackRef={trackRef}
          className={cn("size-full", screen ? "object-contain bg-ink-950" : "object-cover", p.isLocal && !screen && "-scale-x-100")}
        />
      ) : (
        <div className="flex size-full items-center justify-center bg-gradient-to-br from-ink-700 to-ink-850">
          {photo ? (
            // eslint-disable-next-line @next/next/no-img-element -- Firebase Storage URL with a token
            <img src={photo} alt="" className={cn("rounded-full object-cover ring-4 ring-white/10", large ? "size-28 sm:size-36" : "size-12 sm:size-14")} />
          ) : (
            <span className={cn("flex items-center justify-center rounded-full bg-accent/25 font-semibold text-accent-300", large ? "size-24 text-3xl sm:size-28 sm:text-4xl" : "size-12 text-base sm:size-14 sm:text-lg")}>
              {initials(name)}
            </span>
          )}
        </div>
      )}
      <div className={cn("absolute flex items-center gap-1.5 rounded-full bg-ink-950/70 px-3 py-1 text-xs text-white backdrop-blur", large ? "left-3 top-3 sm:left-5 sm:top-5" : "bottom-2 left-2 max-w-[calc(100%-1rem)]")}>
        {screen && <MonitorUp className="size-3.5 text-accent-300" aria-hidden />}
        <span className={cn("truncate", large ? "max-w-48 sm:max-w-72" : "max-w-24 sm:max-w-40")}>{screen ? `${name} is presenting` : p.isLocal ? `${name} (you)` : name}</span>
        {!screen && meta.kind === "guest" && <span className="rounded bg-white/10 px-1 text-[10px] text-muted">Guest</span>}
        {!screen && meta.role === "host" && <span className="rounded bg-accent/30 px-1 text-[10px] text-accent-300">Host</span>}
        {!screen && micMuted && <MicOff className="size-3.5 text-danger" aria-label="Muted" />}
      </div>
    </div>
  );
}
