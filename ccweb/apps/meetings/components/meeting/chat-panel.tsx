"use client";
import { useEffect, useRef, useState } from "react";
import { SendHorizontal } from "lucide-react";
import { errorMessage } from "@chitchat/firebase";
import { sendChat, type ChatMessage, type Participant } from "@chitchat/meetings";
import { cn } from "@chitchat/ui";

/** "Chat Room" from the reference design: blue bubbles for me. */
export function ChatPanel({ meetingId, me, messages, canSend }: { meetingId: string; me: Participant | null; messages: ChatMessage[]; canSend: boolean }) {
  const [text, setText] = useState("");
  const [error, setError] = useState<string | null>(null);
  const end = useRef<HTMLDivElement>(null);
  useEffect(() => end.current?.scrollIntoView({ block: "end" }), [messages.length]);

  const send = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!me || !text.trim()) return;
    const body = text;
    setText("");
    setError(null);
    try {
      await sendChat(meetingId, me, body);
    } catch (err) {
      setText(body);
      setError(errorMessage(err, "Message not sent."));
    }
  };

  return (
    <div className="flex min-h-0 flex-1 flex-col">
      <div className="scroll-thin flex-1 space-y-3 overflow-y-auto px-4 py-4" aria-live="polite">
        {messages.length === 0 && <p className="pt-10 text-center text-sm text-muted">No messages yet. Say hello 👋</p>}
        {messages.map((m) => {
          const mine = m.senderId === me?.uid;
          return (
            <div key={m.id} className={cn("flex flex-col", mine ? "items-end" : "items-start")}>
              {!mine && (
                <span className="mb-1 px-1 text-[11px] text-muted">
                  {m.senderName}{m.senderKind === "guest" && " · Guest"}
                </span>
              )}
              <p className={cn("max-w-[85%] whitespace-pre-wrap break-words rounded-2xl px-4 py-2.5 text-sm", mine ? "rounded-br-md bg-accent text-white" : "rounded-bl-md bg-ink-700 text-mist")}>
                {m.text}
              </p>
              {m.createdAt && (
                <span className="mt-1 px-1 text-[10px] text-muted">{new Date(m.createdAt).toLocaleTimeString(undefined, { hour: "2-digit", minute: "2-digit" })}</span>
              )}
            </div>
          );
        })}
        <div ref={end} />
      </div>
      <form onSubmit={send} className="border-t border-white/6 p-3">
        {error && <p className="mb-2 text-xs text-danger" role="alert">{error}</p>}
        <div className="flex items-center gap-2 rounded-full bg-ink-800 p-1.5 pl-4 ring-1 ring-white/10 focus-within:ring-accent">
          <label htmlFor="chat-input" className="sr-only">Message</label>
          <input
            id="chat-input"
            value={text}
            onChange={(e) => setText(e.target.value)}
            maxLength={2000}
            disabled={!canSend}
            placeholder={canSend ? "Type a message…" : "Chat is closed"}
            className="min-w-0 flex-1 bg-transparent text-sm text-white placeholder:text-muted focus:outline-none"
          />
          <button type="submit" disabled={!canSend || !text.trim()} aria-label="Send" className="flex size-9 items-center justify-center rounded-full bg-accent text-white transition hover:bg-accent-400 disabled:opacity-40">
            <SendHorizontal className="size-4" aria-hidden />
          </button>
        </div>
      </form>
    </div>
  );
}
