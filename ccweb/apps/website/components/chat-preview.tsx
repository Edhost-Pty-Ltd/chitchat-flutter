import { CheckCheck, Mic, Paperclip, Phone, Video } from "lucide-react";

/** An illustration of the chat screen (static sample, not live data). */
export function ChatPreview() {
  const bubbles: { me: boolean; text: string; time: string }[] = [
    { me: false, text: "Are we still on for the client prep at 3?", time: "14:02" },
    { me: true, text: "Yes! I scheduled it in ChitChat. The link is in the invite.", time: "14:03" },
    { me: false, text: "Perfect, I'll send it to Thabo too. He doesn't have the app.", time: "14:04" },
    { me: true, text: "No problem, he can join as a guest from his browser.", time: "14:04" },
  ];
  return (
    <div aria-hidden className="relative mx-auto w-full max-w-md">
      <div className="absolute -inset-6 rounded-[2.5rem] bg-glow/20 blur-3xl" />
      <div className="relative overflow-hidden rounded-panel bg-ink-900 ring-1 ring-white/10 shadow-glow">
        <div className="flex items-center justify-between border-b border-white/6 px-5 py-4">
          <div className="flex items-center gap-3">
            <span className="flex size-10 items-center justify-center rounded-full bg-accent/25 font-semibold text-accent-300">NM</span>
            <div>
              <p className="font-medium text-white">Naledi M.</p>
              <p className="text-xs text-success">online</p>
            </div>
          </div>
          <div className="flex gap-3 text-mist">
            <Video className="size-5" />
            <Phone className="size-5" />
          </div>
        </div>
        <div className="space-y-3 px-4 py-5">
          {bubbles.map((b, i) => (
            <div key={i} className={b.me ? "flex justify-end" : "flex"}>
              <p className={`max-w-[80%] rounded-2xl px-4 py-2.5 text-sm ${b.me ? "rounded-br-md bg-accent text-white" : "rounded-bl-md bg-ink-700 text-mist"}`}>
                {b.text}
                <span className="ml-2 inline-flex items-center gap-1 align-bottom text-[10px] opacity-70">
                  {b.time} {b.me && <CheckCheck className="size-3" />}
                </span>
              </p>
            </div>
          ))}
          <div className="mx-auto w-fit rounded-2xl bg-ink-800 px-4 py-3 text-xs ring-1 ring-accent/30">
            <p className="font-medium text-white">📅 Client presentation prep</p>
            <p className="text-muted">Today · 15:00 – 15:45 · Online</p>
          </div>
        </div>
        <div className="flex items-center gap-3 border-t border-white/6 px-4 py-3 text-muted">
          <Paperclip className="size-5" />
          <span className="flex-1 rounded-full bg-ink-800 px-4 py-2 text-sm">Message</span>
          <Mic className="size-5" />
        </div>
      </div>
    </div>
  );
}
