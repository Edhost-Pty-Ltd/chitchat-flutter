"use client";
import { useMemo, useRef } from "react";
import { Ban, Check, ImagePlus, Loader2, Sparkles, X } from "lucide-react";
import { cn } from "@chitchat/ui";
import { Tip } from "../tip";
import { builtInBackdrops, effectsSupported, sameEffect, type Effect } from "./effects";

/** Background effects: none, blur (light / strong), built-in backgrounds, my own image. */
export function EffectsSheet({ effect, busy, error, cameraOn, onPick, onClose }: {
  effect: Effect;
  busy: boolean;
  error: string | null;
  cameraOn: boolean;
  onPick: (e: Effect) => void;
  onClose: () => void;
}) {
  const backdrops = useMemo(() => builtInBackdrops(), []);
  const file = useRef<HTMLInputElement>(null);
  const supported = effectsSupported();

  const tile = (e: Effect, label: string, body: React.ReactNode, style?: React.CSSProperties) => {
    const on = sameEffect(effect, e);
    return (
      <button key={label} type="button" onClick={() => onPick(e)} aria-pressed={on} aria-label={label} disabled={!supported}
        style={style}
        className={cn("group relative flex aspect-video flex-col items-center justify-center overflow-hidden rounded-2xl bg-ink-800 bg-cover bg-center text-xs text-fg ring-2 transition disabled:opacity-40",
          on ? "ring-accent" : "ring-transparent hover:ring-fg/20")}>
        {body}
        <span className="absolute inset-x-0 bottom-0 bg-gradient-to-t from-black/70 to-transparent px-2 pb-1 pt-4 text-left text-[11px] font-medium text-white">{label}</span>
        {on && <span className="absolute right-1.5 top-1.5 flex size-5 items-center justify-center rounded-full bg-accent text-white"><Check className="size-3" /></span>}
      </button>
    );
  };

  return (
    <div role="dialog" aria-modal="true" aria-labelledby="fx-title"
      className="animate-toast-in fixed inset-0 z-50 flex items-end justify-center bg-black/60 p-3 backdrop-blur-sm sm:items-center"
      onClick={onClose}>
      <div className="w-full max-w-lg rounded-panel bg-ink-900 p-5 ring-1 ring-fg/10" onClick={(e) => e.stopPropagation()}>
        <div className="mb-4 flex items-center gap-3">
          <span className="flex size-10 items-center justify-center rounded-full bg-accent/20 text-accent-300"><Sparkles className="size-5" aria-hidden /></span>
          <div className="min-w-0 flex-1">
            <h2 id="fx-title" className="font-semibold text-fg">Background effects</h2>
            <p className="text-xs text-muted">Done on your device. Nobody sees what is behind you.</p>
          </div>
          {busy && <Loader2 className="size-4 animate-spin text-accent" aria-label="Applying" />}
          <Tip label="Close" side="left">
            <button type="button" onClick={onClose} aria-label="Close" className="rounded-full p-1.5 text-muted hover:bg-fg/8 hover:text-fg"><X className="size-4" /></button>
          </Tip>
        </div>

        {!supported && (
          <p className="mb-3 rounded-2xl bg-warning/10 p-3 text-xs text-warning ring-1 ring-warning/25">
            This browser cannot apply background effects. Try Chrome, Edge or Safari on a computer.
          </p>
        )}
        {supported && !cameraOn && (
          <p className="mb-3 rounded-2xl bg-fg/6 p-3 text-xs text-muted ring-1 ring-fg/10">Your camera is off. The effect is used when you turn it on.</p>
        )}
        {error && <p className="mb-3 text-xs text-danger" role="alert">{error}</p>}

        <h3 className="mb-2 text-[11px] font-semibold uppercase tracking-wider text-muted">Blur</h3>
        <div className="mb-4 grid grid-cols-3 gap-2">
          {tile({ kind: "none" }, "No effect", <Ban className="size-6 text-muted" />)}
          {tile({ kind: "blur", strength: "light" }, "Slight blur", <span className="size-8 rounded-full bg-fg/30 blur-[3px]" />)}
          {tile({ kind: "blur", strength: "strong" }, "Blur", <span className="size-8 rounded-full bg-fg/40 blur-md" />)}
        </div>

        <h3 className="mb-2 text-[11px] font-semibold uppercase tracking-wider text-muted">Backgrounds</h3>
        <div className="grid grid-cols-3 gap-2">
          {backdrops.map((b) => tile({ kind: "image", id: b.id, url: b.url }, b.name, null, { backgroundImage: `url(${b.url})` }))}
          <button type="button" onClick={() => file.current?.click()} disabled={!supported}
            className="flex aspect-video flex-col items-center justify-center gap-1 rounded-2xl bg-fg/6 text-xs text-muted ring-1 ring-dashed ring-fg/20 hover:text-fg disabled:opacity-40">
            <ImagePlus className="size-5" aria-hidden /> Upload image
          </button>
          <input ref={file} type="file" accept="image/*" className="sr-only" onChange={(e) => {
            const f = e.target.files?.[0];
            if (!f) return;
            onPick({ kind: "image", id: `upload-${Date.now()}`, url: URL.createObjectURL(f) });
            e.target.value = "";
          }} />
        </div>
      </div>
    </div>
  );
}
