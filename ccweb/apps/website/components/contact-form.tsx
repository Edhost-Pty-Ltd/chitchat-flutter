"use client";
// Contact form on Netlify Forms (public/__forms.html registers it). Submissions
// appear in Netlify → Forms, and Netlify can email them to you.
import { useState } from "react";
import { AnimatePresence, motion, useReducedMotion } from "framer-motion";
import { Building2, CheckCircle2, CircleHelp, KeyRound, Loader2, Send, ShieldAlert, Video, type LucideIcon } from "lucide-react";
import { cn } from "@chitchat/ui";

const topics: { id: string; label: string; icon: LucideIcon }[] = [
  { id: "account", label: "Sign-in & account", icon: KeyRound },
  { id: "scam", label: "Report a scam", icon: ShieldAlert },
  { id: "business", label: "Business", icon: Building2 },
  { id: "meetings", label: "Meetings", icon: Video },
  { id: "other", label: "Something else", icon: CircleHelp },
];

const field = "w-full rounded-2xl bg-ink-800 px-4 py-3 text-sm text-fg ring-1 ring-fg/10 placeholder:text-muted transition focus:outline-none focus:ring-2 focus:ring-accent";

export function ContactForm() {
  const reduce = useReducedMotion();
  const [topic, setTopic] = useState("account");
  const [state, setState] = useState<"idle" | "sending" | "sent" | "error">("idle");

  const submit = async (e: React.FormEvent<HTMLFormElement>) => {
    e.preventDefault();
    const form = e.currentTarget;
    const data = new FormData(form);
    data.set("form-name", "contact");
    data.set("topic", topics.find((t) => t.id === topic)?.label ?? topic);
    setState("sending");
    try {
      const res = await fetch("/__forms.html", {
        method: "POST",
        headers: { "Content-Type": "application/x-www-form-urlencoded" },
        body: new URLSearchParams(data as unknown as Record<string, string>).toString(),
      });
      if (!res.ok) throw new Error(String(res.status));
      form.reset();
      setState("sent");
    } catch {
      setState("error");
    }
  };

  return (
    <div className="relative overflow-hidden rounded-panel bg-ink-850 p-6 ring-1 ring-fg/8 sm:p-8">
      <AnimatePresence mode="wait" initial={false}>
        {state === "sent" ? (
          <motion.div
            key="sent"
            className="flex flex-col items-center py-12 text-center"
            initial={{ opacity: 0, scale: 0.95 }}
            animate={{ opacity: 1, scale: 1 }}
            exit={{ opacity: 0 }}
          >
            <motion.span
              className="flex size-16 items-center justify-center rounded-full bg-success text-white"
              initial={reduce ? false : { scale: 0 }}
              animate={{ scale: 1 }}
              transition={{ type: "spring", stiffness: 260, damping: 15 }}
            >
              <CheckCircle2 className="size-8" aria-hidden />
            </motion.span>
            <h2 className="mt-5 text-xl font-semibold text-fg">Message sent</h2>
            <p className="mt-1 text-sm text-muted">We&apos;ll get back to you by email.</p>
            <button type="button" onClick={() => setState("idle")} className="mt-6 text-sm text-accent-300 hover:text-fg">Send another</button>
          </motion.div>
        ) : (
          <motion.form
            key="form"
            name="contact"
            onSubmit={submit}
            className="space-y-5"
            initial={{ opacity: 0 }}
            animate={{ opacity: 1 }}
            exit={{ opacity: 0 }}
          >
            {/* Honeypot: people never see it; bots fill it in and Netlify drops them. */}
            <p className="hidden">
              <label>Leave empty <input name="bot-field" tabIndex={-1} autoComplete="off" /></label>
            </p>

            <fieldset>
              <legend className="mb-3 text-sm font-medium text-fg">What is it about?</legend>
              <div className="grid grid-cols-2 gap-2 sm:grid-cols-5">
                {topics.map((t) => {
                  const on = topic === t.id;
                  return (
                    <motion.button
                      key={t.id}
                      type="button"
                      aria-pressed={on}
                      onClick={() => setTopic(t.id)}
                      whileTap={reduce ? undefined : { scale: 0.96 }}
                      className={cn(
                        "flex flex-col items-center gap-2 rounded-2xl p-3 text-center text-xs font-medium ring-1 transition",
                        on ? "bg-accent text-white ring-accent shadow-glow" : "bg-ink-800 text-mist ring-fg/8 hover:ring-accent/40",
                        t.id === "scam" && !on && "text-danger",
                      )}
                    >
                      <t.icon className="size-5" aria-hidden />
                      {t.label}
                    </motion.button>
                  );
                })}
              </div>
            </fieldset>

            <AnimatePresence>
              {topic === "scam" && (
                <motion.p
                  className="flex gap-2 rounded-2xl bg-danger/10 p-3 text-xs text-danger ring-1 ring-danger/25"
                  initial={{ opacity: 0, height: 0 }}
                  animate={{ opacity: 1, height: "auto" }}
                  exit={{ opacity: 0, height: 0 }}
                >
                  <ShieldAlert className="size-4 shrink-0" aria-hidden />
                  ChitChat will never ask for your sign-in code. Tell us the number that contacted you.
                </motion.p>
              )}
            </AnimatePresence>

            <div className="grid gap-4 sm:grid-cols-2">
              <div>
                <label htmlFor="c-name" className="mb-1.5 block text-xs text-muted">Name</label>
                <input id="c-name" name="name" required maxLength={80} autoComplete="name" className={field} />
              </div>
              <div>
                <label htmlFor="c-email" className="mb-1.5 block text-xs text-muted">Email</label>
                <input id="c-email" name="email" type="email" required maxLength={120} autoComplete="email" className={field} />
              </div>
            </div>
            <div>
              <label htmlFor="c-phone" className="mb-1.5 block text-xs text-muted">ChitChat number <span className="opacity-70">(optional)</span></label>
              <input id="c-phone" name="phone" type="tel" maxLength={20} autoComplete="tel" placeholder="+27…" className={field} />
            </div>
            <div>
              <label htmlFor="c-msg" className="mb-1.5 block text-xs text-muted">Message</label>
              <textarea id="c-msg" name="message" required minLength={10} maxLength={2000} rows={4} className={cn(field, "resize-none")} />
            </div>

            {state === "error" && (
              <p role="alert" className="text-sm text-danger">Could not send. Please try again in a moment.</p>
            )}
            <motion.button
              type="submit"
              disabled={state === "sending"}
              whileTap={reduce ? undefined : { scale: 0.97 }}
              className="inline-flex w-full items-center justify-center gap-2 rounded-full bg-accent px-6 py-3 text-sm font-semibold text-white shadow-glow transition hover:bg-accent-400 disabled:opacity-60 sm:w-auto"
            >
              {state === "sending" ? <Loader2 className="size-4 animate-spin" aria-hidden /> : <Send className="size-4" aria-hidden />}
              {state === "sending" ? "Sending…" : "Send message"}
            </motion.button>
          </motion.form>
        )}
      </AnimatePresence>
    </div>
  );
}
