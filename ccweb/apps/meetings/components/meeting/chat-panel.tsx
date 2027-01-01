"use client";
import { useEffect, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { Download, FileText, Maximize2, Paperclip, SendHorizontal, X } from "lucide-react";
import { errorMessage } from "@chitchat/firebase";
import { sendChat, sendChatFile, type ChatMessage, type Participant } from "@chitchat/meetings";
import { cn } from "@chitchat/ui";

const MAX_FILE_BYTES = 25 * 1024 * 1024;
const IMAGE_TYPES = ["image/jpeg", "image/png", "image/gif", "image/webp", "image/svg+xml"];

function isImage(fileType?: string) {
  return fileType ? IMAGE_TYPES.some((t) => fileType.startsWith(t.split("/")[0]) && fileType === t) : false;
}

function isVideo(fileType?: string) {
  return !!fileType && fileType.startsWith("video/");
}

/** Full-window viewer for a chat image or video. Esc or a click outside closes it. */
function Lightbox({ url, name, video, onClose }: { url: string; name?: string; video: boolean; onClose: () => void }) {
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => { if (e.key === "Escape") onClose(); };
    window.addEventListener("keydown", onKey);
    const prev = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    return () => { window.removeEventListener("keydown", onKey); document.body.style.overflow = prev; };
  }, [onClose]);
  return createPortal(
    <div className="fixed inset-0 z-[100] flex items-center justify-center bg-black/90 p-4" role="dialog" aria-modal="true" aria-label={name ?? "Media preview"} onClick={onClose}>
      <div className="absolute right-4 top-4 flex gap-2" onClick={(e) => e.stopPropagation()}>
        <a href={url} download={name} target="_blank" rel="noopener noreferrer" aria-label="Download"
          className="rounded-full bg-white/10 p-2.5 text-white hover:bg-white/20"><Download className="size-5" /></a>
        <button type="button" onClick={onClose} aria-label="Close"
          className="rounded-full bg-white/10 p-2.5 text-white hover:bg-white/20"><X className="size-5" /></button>
      </div>
      <div onClick={(e) => e.stopPropagation()} className="flex max-h-full max-w-full items-center justify-center">
        {video ? (
          <video src={url} controls autoPlay playsInline className="max-h-[90dvh] max-w-full rounded-lg" />
        ) : (
          // eslint-disable-next-line @next/next/no-img-element
          <img src={url} alt={name ?? "Image"} className="max-h-[90dvh] max-w-full rounded-lg object-contain" />
        )}
      </div>
    </div>,
    document.body,
  );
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
  const [viewing, setViewing] = useState<{ url: string; name?: string; video: boolean } | null>(null);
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
      {viewing && <Lightbox url={viewing.url} name={viewing.name} video={viewing.video} onClose={() => setViewing(null)} />}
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
                <button type="button" onClick={() => setViewing({ url: m.fileUrl!, name: m.fileName, video: false })} aria-label={`Open ${m.fileName ?? "image"}`}
                  className="group relative block max-w-[85%] overflow-hidden rounded-2xl ring-1 ring-fg/10 transition hover:ring-accent">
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
                </button>
              ) : m.fileUrl && isVideo(m.fileType) ? (
                <div className="relative max-w-[85%] overflow-hidden rounded-2xl ring-1 ring-fg/10">
                  <video src={m.fileUrl} controls preload="metadata" playsInline className="block max-h-64 w-full bg-black" />
                  <button type="button" onClick={() => setViewing({ url: m.fileUrl!, name: m.fileName, video: true })} aria-label="View fullscreen"
                    className="absolute right-2 top-2 rounded-full bg-night/70 p-1.5 text-white hover:bg-night"><Maximize2 className="size-3.5" /></button>
                </div>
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
