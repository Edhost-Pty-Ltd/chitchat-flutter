"use client";
import { useEffect, useRef, useState } from "react";
import { FileText, Paperclip, SendHorizontal, X } from "lucide-react";
import { errorMessage } from "@chitchat/firebase";
import { sendChat, sendChatFile, type ChatMessage, type Participant } from "@chitchat/meetings";
import { cn } from "@chitchat/ui";

const MAX_FILE_BYTES = 25 * 1024 * 1024; // 25 MB

/** "Chat Room" from the reference design: blue bubbles for me. */
export function ChatPanel({ meetingId, me, messages, canSend }: {
  meetingId: string;
  me: Participant | null;
  messages: ChatMessage[];
  canSend: boolean;
}) {
  const [text, setText] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [uploading, setUploading] = useState(false);
  const [pendingFile, setPendingFile] = useState<File | null>(null);
  const end = useRef<HTMLDivElement>(null);
  const fileRef = useRef<HTMLInputElement>(null);
  useEffect(() => end.current?.scrollIntoView({ block: "end" }), [messages.length]);

  const send = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!me) return;

    // File send
    if (pendingFile) {
      setUploading(true);
      setError(null);
      try {
        await sendChatFile(meetingId, me, pendingFile);
        setPendingFile(null);
      } catch (err) {
        setError(errorMessage(err, "File not sent."));
      } finally {
        setUploading(false);
      }
      return;
    }

    // Text send
    if (!text.trim()) return;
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

  const pickFile = (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    if (!file) return;
    if (file.size > MAX_FILE_BYTES) {
      setError("File is too large (max 25 MB).");
      return;
    }
    setError(null);
    setPendingFile(file);
    // Reset so the same file can be re-picked after clearing.
    e.target.value = "";
  };

  return (
    <div className="flex min-h-0 flex-1 flex-col">
      <div className="scroll-thin flex-1 space-y-3 overflow-y-auto px-4 py-4" aria-live="polite">
        {messages.length === 0 && (
          <p className="pt-10 text-center text-sm text-muted">No messages yet. Say hello 👋</p>
        )}
        {messages.map((m) => {
          const mine = m.senderId === me?.uid;
          return (
            <div key={m.id} className={cn("flex flex-col", mine ? "items-end" : "items-start")}>
              {!mine && (
                <span className="mb-1 px-1 text-[11px] text-muted">
                  {m.senderName}{m.senderKind === "guest" && " · Guest"}
                </span>
              )}
              {m.fileUrl ? (
                <a
                  href={m.fileUrl}
                  target="_blank"
                  rel="noopener noreferrer"
                  className={cn(
                    "flex max-w-[85%] items-center gap-2.5 rounded-2xl px-4 py-2.5 text-sm transition hover:opacity-90",
                    mine ? "rounded-br-md bg-accent text-white" : "rounded-bl-md bg-ink-700 text-mist",
                  )}
                >
                  <FileText className="size-4 shrink-0" aria-hidden />
                  <span className="min-w-0 truncate">{m.fileName ?? "File"}</span>
                </a>
              ) : (
                <p className={cn(
                  "max-w-[85%] whitespace-pre-wrap break-words rounded-2xl px-4 py-2.5 text-sm",
                  mine ? "rounded-br-md bg-accent text-white" : "rounded-bl-md bg-ink-700 text-mist",
                )}>
                  {m.text}
                </p>
              )}
              {m.createdAt && (
                <span className="mt-1 px-1 text-[10px] text-muted">
                  {new Date(m.createdAt).toLocaleTimeString(undefined, { hour: "2-digit", minute: "2-digit" })}
                </span>
              )}
            </div>
          );
        })}
        <div ref={end} />
      </div>

      <form onSubmit={send} className="border-t border-fg/6 p-3 space-y-2">
        {error && <p className="text-xs text-danger" role="alert">{error}</p>}

        {/* Pending file preview */}
        {pendingFile && (
          <div className="flex items-center gap-2 rounded-2xl bg-ink-800 px-3 py-2 text-xs text-fg ring-1 ring-fg/10">
            <FileText className="size-4 shrink-0 text-accent-300" aria-hidden />
            <span className="min-w-0 flex-1 truncate">{pendingFile.name}</span>
            <span className="shrink-0 text-muted">{(pendingFile.size / 1024).toFixed(0)} KB</span>
            <button type="button" aria-label="Remove file" onClick={() => setPendingFile(null)} className="rounded-full p-0.5 hover:bg-fg/10">
              <X className="size-3.5 text-muted" />
            </button>
          </div>
        )}

        <div className="flex items-center gap-2 rounded-full bg-ink-800 p-1.5 pl-4 ring-1 ring-fg/10 focus-within:ring-accent">
          {/* File picker */}
          <input
            ref={fileRef}
            type="file"
            className="sr-only"
            aria-label="Attach file"
            onChange={pickFile}
            disabled={!canSend || uploading}
          />
          <button
            type="button"
            aria-label="Attach a file"
            disabled={!canSend || uploading}
            onClick={() => fileRef.current?.click()}
            className="shrink-0 text-muted hover:text-fg disabled:opacity-40"
          >
            <Paperclip className="size-4" aria-hidden />
          </button>

          <label htmlFor="chat-input" className="sr-only">Message</label>
          <input
            id="chat-input"
            value={pendingFile ? "" : text}
            onChange={(e) => { if (!pendingFile) setText(e.target.value); }}
            maxLength={2000}
            disabled={!canSend || !!pendingFile || uploading}
            placeholder={!canSend ? "Chat is closed" : pendingFile ? pendingFile.name : "Type a message…"}
            className="min-w-0 flex-1 bg-transparent text-sm text-fg placeholder:text-muted focus:outline-none disabled:opacity-60"
          />

          <button
            type="submit"
            disabled={!canSend || uploading || (!text.trim() && !pendingFile)}
            aria-label={uploading ? "Uploading…" : "Send"}
            className="flex size-9 items-center justify-center rounded-full bg-accent text-white transition hover:bg-accent-400 disabled:opacity-40"
          >
            {uploading ? (
              <span className="size-4 animate-spin rounded-full border-2 border-white/30 border-t-white" aria-hidden />
            ) : (
              <SendHorizontal className="size-4" aria-hidden />
            )}
          </button>
        </div>
      </form>
    </div>
  );
}
