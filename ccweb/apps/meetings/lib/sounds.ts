// Short UI sounds made with Web Audio, so there are no audio files to ship.
// Browsers only allow audio after a user gesture; joining the meeting is one.
type Note = { f: number; t: number; d: number };
let ctx: AudioContext | null = null;
function audio(): AudioContext | null {
  if (typeof window === "undefined") return null;
  const Ctor = window.AudioContext ?? (window as unknown as { webkitAudioContext?: typeof AudioContext }).webkitAudioContext;
  if (!Ctor) return null;
  ctx ??= new Ctor();
  if (ctx.state === "suspended") void ctx.resume().catch(() => undefined);
  return ctx;
}
function play(notes: Note[], volume = 0.08, type: OscillatorType = "sine") {
  const a = audio();
  if (!a) return;
  const start = a.currentTime + 0.01;
  for (const n of notes) {
    const osc = a.createOscillator();
    const gain = a.createGain();
    osc.type = type;
    osc.frequency.value = n.f;
    gain.gain.setValueAtTime(0, start + n.t);
    gain.gain.linearRampToValueAtTime(volume, start + n.t + 0.015);
    gain.gain.exponentialRampToValueAtTime(0.0001, start + n.t + n.d);
    osc.connect(gain).connect(a.destination);
    osc.start(start + n.t);
    osc.stop(start + n.t + n.d + 0.05);
  }
}
export const sounds = {
  /** Someone joined: two rising notes. */
  join: () => play([{ f: 660, t: 0, d: 0.18 }, { f: 880, t: 0.12, d: 0.26 }]),
  /** Someone left: two falling notes, quieter. */
  leave: () => play([{ f: 660, t: 0, d: 0.16 }, { f: 494, t: 0.12, d: 0.24 }], 0.05),
  /** New chat message: a soft single pop. */
  message: () => play([{ f: 1046, t: 0, d: 0.14 }], 0.06, "triangle"),
  /** Connection lost: low double beep. */
  offline: () => play([{ f: 330, t: 0, d: 0.2 }, { f: 262, t: 0.25, d: 0.32 }], 0.09, "square"),
  /** Back online: bright rising triad. */
  online: () => play([{ f: 523, t: 0, d: 0.14 }, { f: 659, t: 0.1, d: 0.14 }, { f: 784, t: 0.2, d: 0.24 }]),
  /** Reaction sent or received. */
  reaction: () => play([{ f: 1318, t: 0, d: 0.1 }], 0.04, "triangle"),
};
