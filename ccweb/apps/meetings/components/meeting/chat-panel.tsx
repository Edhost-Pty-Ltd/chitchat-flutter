"use client";
import { useEffect, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { BarChart3, BookmarkPlus, Download, FileText, LogIn, Maximize2, Paperclip, SendHorizontal, Sticker, X } from "lucide-react";
import { errorMessage } from "@chitchat/firebase";
import { REACTIONS, reactToMessage, sendChat, sendChatFile, sendSticker, useMyStickers, type ChatMessage, type MySticker, type Participant } from "@chitchat/meetings";
import { Tip } from "../tip";
import { StickerView } from "./sticker-view";
import { PollCard, PollComposer } from "./polls";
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
        <Tip label="Download" side="bottom"><a href={url} download={name} target="_blank" rel="noopener noreferrer" aria-label="Download"
          className="rounded-full bg-white/10 p-2.5 text-white hover:bg-white/20"><Download className="size-5" /></a></Tip>
        <Tip label="Close (Esc)" side="bottom"><button type="button" onClick={onClose} aria-label="Close"
          className="rounded-full bg-white/10 p-2.5 text-white hover:bg-white/20"><X className="size-5" /></button></Tip>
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

function ReactionChips({ m, myUid, onToggle }: { m: ChatMessage; myUid: string | null; onToggle?: (emoji: string) => void }) {
  const counts = new Map<string, number>();
  for (const e of Object.values(m.reactions)) counts.set(e, (counts.get(e) ?? 0) + 1);
  if (counts.size === 0) return null;
  const mineEmoji = myUid ? m.reactions[myUid] : undefined;
  return (
    <div className="-mt-1.5 flex flex-wrap gap-1 px-1">
      {[...counts.entries()].map(([e, n]) => (
        <button key={e} type="button" disabled={!onToggle} onClick={() => onToggle?.(e)}
          aria-label={`${e} ${n}${mineEmoji === e ? ", including you" : ""}`}
          className={cn("animate-reaction-pop flex items-center gap-1 rounded-full px-1.5 py-0.5 text-xs ring-1 transition",
            mineEmoji === e ? "bg-accent/25 text-fg ring-accent/50" : "bg-ink-700 text-mist ring-fg/10 hover:bg-ink-600")}>
          <span>{e}</span>{n > 1 && <span className="text-[10px]">{n}</span>}
        </button>
      ))}
    </div>
  );
}

export function ChatPanel({ meetingId, me, messages, canSend, signedIn, onSaveSticker, onSignIn, isHost = false, pollRequest = 0 }: {
  meetingId: string;
  me: Participant | null;
  messages: ChatMessage[];
  canSend: boolean;
  /** Signed in with a ChitChat account (not a guest). */
  signedIn: boolean;
  onSaveSticker: (messageId: string) => void;
    /** Guest wants a ChitChat feature: sign in without leaving the call. */
  onSignIn: () => void;
  /** Hosts can ask polls. */
  isHost?: boolean;
  /** Bumped by "Create poll" in the More menu: opens the poll form. */
  pollRequest?: number;
}) {
  const [pollOpen, setPollOpen] = useState(false);
  useEffect(() => {
    // eslint-disable-next-line react-hooks/set-state-in-effect -- opened from the More menu
    if (pollRequest > 0 && isHost) setPollOpen(true);
  }, [pollRequest, isHost]);
  const [stickersOpen, setStickersOpen] = useState(false);
  const myStickers = useMyStickers(signedIn && stickersOpen ? me?.uid ?? null : null);
  const pickSticker = async (st: MySticker) => {
    if (!me) return;
    setStickersOpen(false);
    setError(null);
    try {
      await sendSticker(meetingId, me, st);
    } catch (err) {
      setError(errorMessage(err, "Sticker not sent. Please try again."));
    }
  };
  const [text, setText] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [uploading, setUploading] = useState(false);
  const [viewing, setViewing] = useState<{ url: string; name?: string; video: boolean } | null>(null);
  const [pickerFor, setPickerFor] = useState<string | null>(null);
  const press = useRef<{ timer: ReturnType<typeof setTimeout> | null; fired: boolean }>({ timer: null, fired: false });
  const startPress = (id: string) => {
    if (!canSend) return;
    press.current.fired = false;
    if (press.current.timer) clearTimeout(press.current.timer);
    press.current.timer = setTimeout(() => {
      press.current.fired = true;
      setPickerFor(id);
      navigator.vibrate?.(15);
    }, 450);
  };
  const endPress = () => {
    if (press.current.timer) clearTimeout(press.current.timer);
    press.current.timer = null;
  };
  const react = async (m: ChatMessage, emoji: string) => {
    if (!me) return;
    setPickerFor(null);
    const next = m.reactions[me.uid] === emoji ? null : emoji;
    try {
      await reactToMessage(meetingId, m.id, me.uid, next);
    } catch (err) {
      setError(errorMessage(err, "Reaction not sent."));
    }
  };
  useEffect(() => {
    if (!pickerFor) return;
    const close = (e: PointerEvent) => {
      if (!(e.target as HTMLElement).closest?.("[data-reaction-picker]")) setPickerFor(null);
    };
    const esc = (e: KeyboardEvent) => { if (e.key === "Escape") setPickerFor(null); };
    window.addEventListener("pointerdown", close);
    window.addEventListener("keydown", esc);
    return () => { window.removeEventListener("pointerdown", close); window.removeEventListener("keydown", esc); };
  }, [pickerFor]);
  const [pendingFile, setPendingFile] = useState<File | null>(null);
  const [pendingPreview, setPendingPreview] = useState<string | null>(null);
  const end = useRef<HTMLDivElement>(null);
  const fileRef = useRef<HTMLInputElement>(null);

  // Braces matter: Chrome's scrollIntoView now returns a Promise, and React
  // would call a returned value as the cleanup function ("h is not a function").
  useEffect(() => {
    end.current?.scrollIntoView({ block: "end" });
  }, [messages.length]);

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
      {pollOpen && me && <PollComposer meetingId={meetingId} me={me} onClose={() => setPollOpen(false)} />}
      {viewing && <Lightbox url={viewing.url} name={viewing.name} video={viewing.video} onClose={() => setViewing(null)} />}
      {/* Messages */}
      <div className="scroll-thin flex-1 space-y-2 overflow-y-auto px-4 py-4" aria-live="polite">
        {messages.length === 0 && (
          <p className="pt-10 text-center text-sm text-muted">No messages yet. Say hello 👋</p>
        )}
        {messages.map((m) => {
          const mine = m.senderId === me?.uid;
          return (
            <div
              key={m.id}
              className={cn("relative flex select-none flex-col", mine ? "items-end" : "items-start")}
              onPointerDown={(e) => { if (e.button === 0) startPress(m.id); }}
              onPointerUp={endPress}
              onPointerLeave={endPress}
              onPointerCancel={endPress}
              onContextMenu={(e) => { if (!canSend) return; e.preventDefault(); setPickerFor(m.id); }}
              onClickCapture={(e) => {
                // A long press should not also open the image viewer.
                if (press.current.fired) { e.stopPropagation(); e.preventDefault(); press.current.fired = false; }
              }}
            >
              {pickerFor === m.id && (
                <div data-reaction-picker role="menu" aria-label="React to message"
                  className={cn("animate-toast-in absolute -top-12 z-10 flex gap-0.5 rounded-full bg-ink-700 p-1 shadow-xl ring-1 ring-fg/10", mine ? "right-0" : "left-0")}>
                  {REACTIONS.map((e) => (
                    <button key={e} type="button" role="menuitem" aria-label={`React ${e}`} onClick={() => void react(m, e)}
                      className={cn("flex size-9 items-center justify-center rounded-full text-xl transition hover:scale-125 hover:bg-fg/10",
                        me && m.reactions[me.uid] === e && "bg-accent/30")}>
                      {e}
                    </button>
                  ))}
                </div>
              )}
              {!mine && (
                <span className="mb-1 px-1 text-[11px] text-muted">
                  {m.senderName}{m.senderKind === "guest" && " · Guest"}
                </span>
              )}

                            {/* Poll card, then sticker: no bubble, like in ChitChat chats */}
              {m.pollId ? (
                <PollCard meetingId={meetingId} pollId={m.pollId} me={me} isHost={isHost} />
              ) : m.sticker && m.stickerUrl ? (
                <div className={cn("flex items-end gap-1.5", mine && "flex-row-reverse")}>
                  <StickerView sticker={m.sticker} url={m.stickerUrl} />
                  {!mine && (
                    <Tip label={signedIn ? "Save to my stickers" : "Sign in to save this sticker"}>
                      <button type="button" onClick={() => onSaveSticker(m.id)} aria-label="Save sticker"
                        className="flex size-8 items-center justify-center rounded-full bg-ink-700 text-muted ring-1 ring-fg/10 transition hover:bg-accent hover:text-white">
                        <BookmarkPlus className="size-4" />
                      </button>
                    </Tip>
                  )}
                </div>
              ) : m.fileUrl && isImage(m.fileType) ? (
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
                  <Tip label="Full screen" side="left" className="absolute right-2 top-2">
                    <button type="button" onClick={() => setViewing({ url: m.fileUrl!, name: m.fileName, video: true })} aria-label="View fullscreen"
                      className="rounded-full bg-night/70 p-1.5 text-white hover:bg-night"><Maximize2 className="size-3.5" /></button>
                  </Tip>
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

              <ReactionChips m={m} myUid={me?.uid ?? null} onToggle={canSend ? (e) => void react(m, e) : undefined} />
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
      <form onSubmit={send} className="relative border-t border-fg/6 p-3 space-y-2">
        {stickersOpen && (
          <div className="animate-toast-in absolute inset-x-3 bottom-full mb-2 max-h-72 overflow-hidden rounded-panel bg-ink-800 shadow-2xl ring-1 ring-fg/10">
            <div className="flex items-center justify-between border-b border-fg/6 px-3 py-2">
              <span className="flex items-center gap-1.5 text-xs font-medium text-fg"><Sticker className="size-3.5 text-accent-300" aria-hidden /> My ChitChat stickers</span>
              <Tip label="Close" side="left">
                <button type="button" onClick={() => setStickersOpen(false)} aria-label="Close stickers" className="rounded-full p-1 text-muted hover:bg-fg/10 hover:text-fg"><X className="size-3.5" /></button>
              </Tip>
            </div>
            {!signedIn ? (
              <div className="flex flex-col items-center gap-3 p-5 text-center">
                <p className="text-xs text-muted">Sign in with your ChitChat number to use your stickers. The meeting keeps going while you sign in.</p>
                <button type="button" onClick={() => { setStickersOpen(false); onSignIn(); }}
                  className="inline-flex items-center gap-2 rounded-full bg-accent px-4 py-2 text-xs font-semibold text-white hover:bg-accent-400">
                  <LogIn className="size-3.5" aria-hidden /> Sign in
                </button>
              </div>
            ) : myStickers.loading ? (
              <div className="grid grid-cols-4 gap-2 p-3">
                {Array.from({ length: 8 }, (_, i) => <span key={i} className="aspect-square animate-pulse rounded-xl bg-ink-700" />)}
              </div>
            ) : myStickers.data.length === 0 ? (
              <p className="p-5 text-center text-xs text-muted">No stickers yet. Make some in the ChitChat app and they will show up here.</p>
            ) : (
              <div className="scroll-thin grid max-h-60 grid-cols-4 gap-2 overflow-y-auto p-3">
                {myStickers.data.map((st) => (
                  <button key={st.id} type="button" onClick={() => void pickSticker(st)} aria-label="Send sticker"
                    className="flex aspect-square items-center justify-center rounded-xl p-1 transition hover:scale-105 hover:bg-fg/8">
                    <StickerView sticker={st} url={st.url} size={64} showSpeaker={false} />
                  </button>
                ))}
              </div>
            )}
          </div>
        )}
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
          <Tip label="Attach a photo, video or file">
            <button
              type="button"
              aria-label="Attach a file"
              disabled={!canSend || uploading}
              onClick={() => fileRef.current?.click()}
              className="shrink-0 text-muted hover:text-fg disabled:opacity-40"
            >
              <Paperclip className="size-4" aria-hidden />
            </button>
          </Tip>
                    {isHost && (
            <Tip label="Create a poll">
              <button type="button" aria-label="Create a poll" disabled={!canSend} onClick={() => setPollOpen(true)}
                className="shrink-0 text-muted hover:text-fg disabled:opacity-40">
                <BarChart3 className="size-4" aria-hidden />
              </button>
            </Tip>
          )}
          <Tip label="Stickers">
            <button
              type="button"
              aria-label="Stickers"
              aria-expanded={stickersOpen}
              disabled={!canSend || uploading}
              onClick={() => setStickersOpen((o) => !o)}
              className={cn("shrink-0 hover:text-fg disabled:opacity-40", stickersOpen ? "text-accent-300" : "text-muted")}
            >
              <Sticker className="size-4" aria-hidden />
            </button>
          </Tip>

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

          <Tip label={uploading ? "Uploading…" : "Send"}>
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
          </Tip>
        </div>
      </form>
    </div>
  );
}
