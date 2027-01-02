"use client";
// Background blur and virtual backgrounds on my camera (LiveKit track
// processors: MediaPipe segmentation in the browser, nothing leaves it).
import { useCallback, useEffect, useRef, useState } from "react";
import { Track, type LocalVideoTrack, type Room } from "livekit-client";
import { BackgroundProcessor, supportsBackgroundProcessors, type BackgroundProcessorWrapper } from "@livekit/track-processors";

export type Effect =
  | { kind: "none" }
  | { kind: "blur"; strength: "light" | "strong" }
  | { kind: "image"; id: string; url: string };

export const sameEffect = (a: Effect, b: Effect) =>
  a.kind === b.kind && (a.kind !== "blur" || a.strength === (b as { strength: string }).strength)
  && (a.kind !== "image" || a.id === (b as { id: string }).id);

const STORE = "cc-meeting-effect";

export function effectsSupported(): boolean {
  try {
    return typeof window !== "undefined" && supportsBackgroundProcessors();
  } catch {
    return false;
  }
}

/** Built-in backgrounds, drawn once on a canvas (no image files to host). */
export interface Backdrop { id: string; name: string; url: string }

function paint(draw: (c: CanvasRenderingContext2D, w: number, h: number) => void): string {
  const canvas = document.createElement("canvas");
  canvas.width = 1280;
  canvas.height = 720;
  const c = canvas.getContext("2d")!;
  draw(c, canvas.width, canvas.height);
  return canvas.toDataURL("image/jpeg", 0.9);
}

function gradient(c: CanvasRenderingContext2D, w: number, h: number, stops: string[], angle = 0) {
  const g = angle === 0 ? c.createLinearGradient(0, 0, w, h) : c.createRadialGradient(w * 0.7, h * 0.3, 40, w / 2, h / 2, w * 0.8);
  stops.forEach((s, i) => g.addColorStop(i / (stops.length - 1), s));
  c.fillStyle = g;
  c.fillRect(0, 0, w, h);
}

function bokeh(c: CanvasRenderingContext2D, w: number, h: number, colours: string[], n: number, seed: number) {
  let s = seed;
  const rnd = () => ((s = (s * 9301 + 49297) % 233280) / 233280);
  for (let i = 0; i < n; i++) {
    const r = 20 + rnd() * 90;
    c.beginPath();
    c.arc(rnd() * w, rnd() * h, r, 0, Math.PI * 2);
    c.fillStyle = colours[i % colours.length];
    c.globalAlpha = 0.08 + rnd() * 0.22;
    c.fill();
  }
  c.globalAlpha = 1;
}

let cached: Backdrop[] | null = null;
export function builtInBackdrops(): Backdrop[] {
  if (cached) return cached;
  cached = [
    { id: "studio", name: "Studio", url: paint((c, w, h) => { gradient(c, w, h, ["#1c2431", "#0b0f16"], 1); bokeh(c, w, h, ["#ffffff"], 18, 3); }) },
    { id: "ocean", name: "Ocean", url: paint((c, w, h) => { gradient(c, w, h, ["#0ea5e9", "#1e3a8a", "#0b1437"]); bokeh(c, w, h, ["#bae6fd", "#ffffff"], 26, 7); }) },
    { id: "sunset", name: "Sunset", url: paint((c, w, h) => { gradient(c, w, h, ["#f97316", "#db2777", "#4c1d95"]); bokeh(c, w, h, ["#fde68a", "#fbcfe8"], 22, 11); }) },
    { id: "office", name: "Office", url: paint((c, w, h) => {
      gradient(c, w, h, ["#e7e5e4", "#a8a29e"]);
      for (let i = 0; i < 6; i++) { c.fillStyle = `rgba(68,64,60,${0.08 + i * 0.02})`; c.fillRect(80 + i * 200, 120, 120, 420); }
      bokeh(c, w, h, ["#fef3c7", "#ffffff"], 30, 5);
    }) },
    { id: "forest", name: "Forest", url: paint((c, w, h) => { gradient(c, w, h, ["#14532d", "#166534", "#052e16"]); bokeh(c, w, h, ["#bbf7d0", "#fef9c3"], 34, 13); }) },
    { id: "brand", name: "ChitChat", url: paint((c, w, h) => {
      gradient(c, w, h, ["#0b1437", "#1d4ed8", "#38bdf8"]);
      c.strokeStyle = "rgba(255,255,255,0.08)";
      c.lineWidth = 40;
      for (let i = -4; i < 10; i++) { c.beginPath(); c.moveTo(i * 180, 0); c.lineTo(i * 180 + 500, h); c.stroke(); }
    }) },
  ];
  return cached;
}

/** Keeps the chosen effect on my camera, also after the camera restarts. */
export function useBackgroundEffects(getRoom: () => Room | null) {
  const [effect, setEffect] = useState<Effect>({ kind: "none" });
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const processor = useRef<BackgroundProcessorWrapper | null>(null);
  const attachedTo = useRef<LocalVideoTrack | null>(null);
  const wanted = useRef<Effect>({ kind: "none" });

  const camera = useCallback((): LocalVideoTrack | null => {
    const pub = getRoom()?.localParticipant.getTrackPublication(Track.Source.Camera);
    return (pub?.track as LocalVideoTrack | undefined) ?? null;
  }, [getRoom]);

  const applyTo = useCallback(async (track: LocalVideoTrack, e: Effect) => {
    if (e.kind === "none") {
      if (attachedTo.current === track && processor.current) await processor.current.switchTo({ mode: "disabled" });
      return;
    }
    const options = e.kind === "blur"
      ? { mode: "background-blur" as const, blurRadius: e.strength === "light" ? 6 : 16 }
      : { mode: "virtual-background" as const, imagePath: e.url };
    if (attachedTo.current === track && processor.current) {
      await processor.current.switchTo(options);
      return;
    }
    processor.current = BackgroundProcessor(options, "chitchat-background");
    await track.setProcessor(processor.current);
    attachedTo.current = track;
  }, []);

  const apply = useCallback(async (e: Effect) => {
    wanted.current = e;
    setEffect(e);
    setError(null);
    try {
      if (e.kind !== "image" || !e.id.startsWith("upload")) sessionStorage.setItem(STORE, JSON.stringify(e.kind === "image" ? { kind: "image", id: e.id } : e));
    } catch { /* private mode */ }
    const track = camera();
    if (!track) return; // applied when the camera starts
    setBusy(true);
    try {
      await applyTo(track, e);
    } catch (err) {
      setError(`Could not apply the effect: ${(err as Error).message ?? err}`);
    } finally {
      setBusy(false);
    }
  }, [applyTo, camera]);

  /** Call when my camera (re)published: put the chosen effect back on. */
  const onCameraStarted = useCallback(() => {
    const track = camera();
    if (!track || wanted.current.kind === "none" || attachedTo.current === track) return;
    void applyTo(track, wanted.current).catch(() => undefined);
  }, [applyTo, camera]);

  // Restore the last built-in choice for this tab.
  useEffect(() => {
    try {
      const saved = JSON.parse(sessionStorage.getItem(STORE) ?? "null") as Effect | { kind: "image"; id: string } | null;
      if (!saved || saved.kind === "none") return;
      if (saved.kind === "image") {
        const b = builtInBackdrops().find((x) => x.id === saved.id);
        if (b) wanted.current = { kind: "image", id: b.id, url: b.url };
      } else {
        wanted.current = saved;
      }
      // eslint-disable-next-line react-hooks/set-state-in-effect -- restore the saved choice
      setEffect(wanted.current);
    } catch { /* ignore */ }
  }, []);

  return { effect, apply, busy, error, onCameraStarted };
}
