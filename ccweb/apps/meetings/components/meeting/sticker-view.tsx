"use client";
import { useEffect, useRef, useState } from "react";
import { Volume2, VolumeX } from "lucide-react";
import type { StickerRef } from "@chitchat/meetings";
import { cn } from "@chitchat/ui";

/**
 * A ChitChat sticker: image, or a short video clip that loops its
 * startMs..endMs window (like StickerView in the app). Video starts muted;
 * the speaker button plays its sound.
 */
export function StickerView({ sticker, url, size = 132, className, showSpeaker = true }: {
  sticker: Pick<StickerRef, "kind" | "startMs" | "endMs">;
  url: string;
  size?: number;
  className?: string;
  showSpeaker?: boolean;
}) {
  const video = useRef<HTMLVideoElement>(null);
  const [muted, setMuted] = useState(true);
  const start = (sticker.startMs ?? 0) / 1000;
  const end = sticker.endMs != null ? sticker.endMs / 1000 : null;

  useEffect(() => {
    const v = video.current;
    if (!v) return;
    const onTime = () => {
      if (end != null && v.currentTime >= end) v.currentTime = start;
    };
    const onLoaded = () => { if (start > 0) v.currentTime = start; };
    v.addEventListener("timeupdate", onTime);
    v.addEventListener("loadedmetadata", onLoaded);
    return () => {
      v.removeEventListener("timeupdate", onTime);
      v.removeEventListener("loadedmetadata", onLoaded);
    };
  }, [start, end]);

  if (sticker.kind !== "video") {
    return (
      // eslint-disable-next-line @next/next/no-img-element
      <img src={url} alt="Sticker" draggable={false} style={{ width: size, height: size }} className={cn("object-contain", className)} loading="lazy" />
    );
  }
  return (
    <span className={cn("relative inline-block", className)} style={{ width: size, height: size }}>
      <video ref={video} src={url} autoPlay loop muted={muted} playsInline preload="auto" className="size-full object-contain" />
      {showSpeaker && (
        <button
          type="button"
          onClick={(e) => { e.stopPropagation(); setMuted((m) => !m); }}
          aria-label={muted ? "Play sticker sound" : "Mute sticker"}
          className="absolute bottom-1 right-1 flex size-6 items-center justify-center rounded-full bg-night/70 text-white hover:bg-night"
        >
          {muted ? <VolumeX className="size-3.5" /> : <Volume2 className="size-3.5" />}
        </button>
      )}
    </span>
  );
}
