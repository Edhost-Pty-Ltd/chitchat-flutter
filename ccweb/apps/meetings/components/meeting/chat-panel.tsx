"use client";
import { useEffect, useRef, useState } from "react";
import { FileText, Paperclip, SendHorizontal, X } from "lucide-react";
import { errorMessage } from "@chitchat/firebase";
import { sendChat, sendChatFile, type ChatMessage, type Participant } from "@chitchat/meetings";
import { cn } from "@chitchat/ui";

const MAX_FILE_BYTES = 25 * 1024 * 1024;
const IMAGE_TYPES = ["image/jpeg", "image/png", "image/gif", "image/webp", "image/svg+xml"];

function isImage(fileType?: string) {
  return fileType ? IMAGE_TYPES.some((t) => fileType.startsWith(t.split("/")[0]) && fileType === t) : false;
}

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
  const [pendingPreview, setPendingPreview] = useState<string | null>(null);
  const end = useRef<HTMLDivElement>(null);
  const fileRef = useRef<HTMLInputElement>(null);

  useEffect(() => end.current?.scrollIntoView({ block: "end" }), [messages.length]);

  const send = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!me) return;

    if (pendingFile) {
      setUploading(true);
      setError(null);
      try {
        await sendChatFile(meetingId, me, pendingFile);
        setPendingFile(null);
        setPendingPreview(null);
      } catch (err) {
        // Catch error — never let it escape to crash the room
        setError(errorMessage(err, "File not sent. Please try again."));
      } finally {
        setUploading(false);
      }
      return;
    }

    if (!text.trim()) return;
    const body = text;
    setText("");
    setError(null);
    try {
      await sendChat(meetingId, me, body);
    } catch (err) {
      setText(body);
      setError(errorMessage(err, "Message not sent. Please try again."));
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
    // Generate local preview for images
    if (IMAGE_TYPES.some((t) => file.type === t)) {
      const url = URL.createObjectURL(file);
      setPendingPreview(url);
    } else {
      setPendingPreview(null);
    }
    e.target.value = "";
  };

  const clearPending = () => {
    if (pendingPreview) URL.revokeObjectURL(pendingPreview);
    setPendingFile(null);
    setPendingPreview(null);
  };

  return (
    <div className="flex min-h-0 flex-1 flex-col">
      {/* Messages */}
      <div className="scroll-thin flex-1 space-y-2 overflow-y-auto px-4 py-4" aria-live="polite">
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

              {/* Image preview inline */}
              {m.fileUrl && isImage(m.fileType) ? (
                <a href={m.fileUrl} target="_blank" rel="noopener noreferrer" className="group relative block max-w-[85%] overflow-hidden rounded-2xl ring-1 ring-fg/10 hover:ring-accent transition">
                  {/* eslint-disable-next-line @next/next/no-img-element */}
                  <img
                    src={m.fileUrl}
                    alt={m.fileName ?? "Image"}
                    className="block max-h-64 w-full object-cover"
                    loading="lazy"
                  />
                  <span className="absolute bottom-0 left-0 right-0 bg-night/60 px-2 py-1 text-[10px] text-white/80 truncate opacity-0 group-hover:opacity-100 transition">
                    {m.fileName}
                  </span>
                </a>
              ) : m.fileUrl ? (
                /* Non-image file */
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
                /* Text message */
                <p className={cn(
                  "max-w-[85%] whitespace-pre-wrap break-words rounded-2xl px-4 py-2.5 text-sm",
                  mine ? "rounded-br-md bg-accent text-white" : "rounded-bl-md bg-ink-700 text-mist",
                )}>
                  {m.text}
                </p>
              )}

              {m.createdAt && (
                <span className="mt-0.5 px-1 text-[10px] text-muted">
                  {new Date(m.createdAt).toLocaleTimeString(undefined, { hour: "2-digit", minute: "2-digit" })}
                </span>
              )}
            </div>
          );
        })}
        <div ref={end} />
      </div>

      {/* Compose */}
      <form onSubmit={send} className="border-t border-fg/6 p-3 space-y-2">
        {error && (
          <p className="rounded-2xl bg-danger/10 px-3 py-2 text-xs text-danger ring-1 ring-danger/20" role="alert">
            {error}
          </p>
        )}

        {/* Pending file preview */}
        {pendingFile && (
          <div className="overflow-hidden rounded-2xl ring-1 ring-fg/10">
            {pendingPreview ? (
              <div className="relative">
                {/* eslint-disable-next-line @next/next/no-img-element */}
                <img src={pendingPreview} alt="Preview" className="max-h-40 w-full object-cover" />
                <button
                  type="button"
                  aria-label="Remove"
                  onClick={clearPending}
                  className="absolute right-2 top-2 flex size-6 items-center justify-center rounded-full bg-night/70 text-white hover:bg-night"
                >
                  <X className="size-3.5" />
                </button>
              </div>
            ) : (
              <div className="flex items-center gap-2 bg-ink-800 px-3 py-2 text-xs text-fg">
                <FileText className="size-4 shrink-0 text-accent-300" aria-hidden />
                <span className="min-w-0 flex-1 truncate">{pendingFile.name}</span>
                <span className="shrink-0 text-muted">{(pendingFile.size / 1024).toFixed(0)} KB</span>
                <button type="button" aria-label="Remove file" onClick={clearPending} className="rounded-full p-0.5 hover:bg-fg/10">
                  <X className="size-3.5 text-muted" />
                </button>
              </div>
            )}
          </div>
        )}

        <div className="flex items-center gap-2 rounded-full bg-ink-800 p-1.5 pl-4 ring-1 ring-fg/10 focus-within:ring-accent">
          <input ref={fileRef} type="file" className="sr-only" aria-label="Attach file" onChange={pickFile} disabled={!canSend || uploading} />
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
