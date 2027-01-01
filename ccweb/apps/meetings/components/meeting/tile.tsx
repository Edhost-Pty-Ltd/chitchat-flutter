"use client";
import { useEffect, useRef } from "react";
import { Track, type Participant, type TrackPublication } from "livekit-client";
import { MicOff, MonitorUp } from "lucide-react";
import { GUEST_AVATARS, initials, usePhotoUrl } from "@chitchat/meetings";
import { cn } from "@chitchat/ui";

export function participantMeta(metadata: string | undefined): {
  kind: "user" | "guest"; role: string; photoPath: string | null; avatar: string | null;
} {
  try {
    const m = JSON.parse(metadata ?? "{}") as { kind?: string; role?: string; photoPath?: string | null; avatar?: string | null };
    return { kind: m.kind === "user" ? "user" : "guest", role: m.role ?? "participant", photoPath: m.photoPath ?? null, avatar: m.avatar ?? null };
  } catch {
    return { kind: "user", role: "participant", photoPath: null, avatar: null };
  }
}

export interface TrackRef {
  participant: Participant;
  publication?: TrackPublication;
  source: Track.Source;
}

/** One person (or a screen share) tile — uses livekit-client directly, no @livekit/components-react. */
export function Tile({ trackRef, large, mainTile, className, onClick }: {
  trackRef: TrackRef; large?: boolean; mainTile?: boolean; className?: string; onClick?: () => void;
}) {
  const p = trackRef.participant;
  const pub = trackRef.publication;
  const screen = trackRef.source === Track.Source.ScreenShare;
  const hasVideo = pub && !pub.isMuted && pub.track;
  const name = p.name || p.identity;
  const meta = participantMeta(p.metadata);
  const uploaded = meta.avatar?.startsWith("path:") ? meta.avatar.slice(5) : null;
  const preset = meta.avatar?.startsWith("preset:") ? GUEST_AVATARS.find((a) => a.id === meta.avatar!.slice(7)) : undefined;
  const photo = usePhotoUrl(screen ? null : meta.kind === "user" ? meta.photoPath : uploaded);

  // mic muted state — read from participant directly
  const micPub = p.getTrackPublication(Track.Source.Microphone);
  const micMuted = !micPub || micPub.isMuted;

  // speaking — use audioLevel heuristic
  const speaking = p.isSpeaking;

  const videoRef = useRef<HTMLVideoElement>(null);

  useEffect(() => {
    const video = videoRef.current;
    if (!video || !pub?.track) return;
    pub.track.attach(video);
    return () => { pub.track?.detach(video); };
  }, [pub?.track]);

  return (
    <div
      data-main-tile={mainTile ? "" : undefined}
      onClick={onClick}
      className={cn(
        "group relative overflow-hidden bg-ink-800 ring-1 transition",
        large ? "rounded-panel" : "rounded-card",
        speaking && !screen ? "ring-2 ring-accent shadow-glow" : "ring-fg/8",
        onClick && "cursor-pointer",
        className,
      )}
    >
      {hasVideo ? (
        <video
          ref={videoRef}
          autoPlay
          playsInline
          muted
          className={cn("size-full", screen ? "object-contain bg-ink-950" : "object-cover", p.isLocal && !screen && "-scale-x-100")}
        />
      ) : (
        <div className="flex size-full items-center justify-center bg-gradient-to-br from-ink-700 to-ink-850">
          {photo ? (
            // eslint-disable-next-line @next/next/no-img-element
            <img src={photo} alt="" className={cn("rounded-full object-cover ring-4 ring-fg/10", large ? "size-28 sm:size-36" : "size-12 sm:size-14")} />
          ) : preset ? (
            <span
              style={{ backgroundImage: `linear-gradient(135deg, ${preset.from}, ${preset.to})` }}
              className={cn("flex items-center justify-center rounded-full", large ? "size-24 text-5xl sm:size-28" : "size-12 text-2xl sm:size-14")}
              aria-hidden
            >
              {preset.emoji}
            </span>
          ) : (
            <span className={cn("flex items-center justify-center rounded-full bg-accent/25 font-semibold text-accent-300", large ? "size-24 text-3xl sm:size-28 sm:text-4xl" : "size-12 text-base sm:size-14 sm:text-lg")}>
              {initials(name)}
            </span>
          )}
        </div>
      )}
      <div className={cn("absolute flex items-center gap-1.5 rounded-full bg-night/70 px-3 py-1 text-xs text-white backdrop-blur", large ? "left-3 top-3 sm:left-5 sm:top-5" : "bottom-2 left-2 max-w-[calc(100%-1rem)]")}>
        {screen && <MonitorUp className="size-3.5 text-accent-300" aria-hidden />}
        <span className={cn("truncate", large ? "max-w-48 sm:max-w-72" : "max-w-24 sm:max-w-40")}>
          {screen ? `${name} is presenting` : p.isLocal ? `${name} (you)` : name}
        </span>
        {!screen && meta.kind === "guest" && <span className="rounded bg-white/15 px-1 text-[10px] text-white/80">Guest</span>}
        {!screen && meta.role === "host" && <span className="rounded bg-accent/30 px-1 text-[10px] text-accent-300">Host</span>}
        {!screen && micMuted && <MicOff className="size-3.5 text-danger" aria-label="Muted" />}
      </div>
    </div>
  );
}
