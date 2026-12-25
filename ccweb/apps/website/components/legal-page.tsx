"use client";
// Privacy / Terms layout: a few big highlights first, then one line per
// topic with the details folded away, so most people read very little.
import Link from "next/link";
import { useState } from "react";
import { AnimatePresence, motion, useReducedMotion } from "framer-motion";
import { ChevronDown, Mail, Scale, ShieldCheck } from "lucide-react";
import { Badge, cn } from "@chitchat/ui";
import { LEGAL_STATUS, LEGAL_UPDATED, privacy, privacyHighlights, terms, termsHighlights } from "@/content/legal";

const pages = {
  privacy: {
    icon: ShieldCheck, eyebrow: "Privacy", title: "Your privacy, in plain words",
    intro: "What we collect, why, and how long we keep it. Tap a topic for details.",
    highlights: privacyHighlights, items: privacy,
  },
  terms: {
    icon: Scale, eyebrow: "Terms of Use", title: "The rules, short and simple",
    intro: "Keep ChitChat safe and friendly. Tap a topic for details.",
    highlights: termsHighlights, items: terms,
  },
};

export function LegalPage({ kind }: { kind: keyof typeof pages }) {
  const { icon: Icon, eyebrow, title, intro, highlights, items } = pages[kind];
  const updated = LEGAL_UPDATED;
  const draft = LEGAL_STATUS === "draft";
  const reduce = useReducedMotion();
  const [open, setOpen] = useState<number | null>(null);
  const fade = (delay = 0) => (reduce ? {} : { initial: { opacity: 0, y: 16 }, animate: { opacity: 1, y: 0 }, transition: { duration: 0.45, delay } });

  return (
    <div className="mx-auto max-w-4xl px-5 pb-24 pt-16">
      <motion.header className="text-center" {...fade()}>
        <motion.span
          className="mx-auto mb-6 flex size-16 items-center justify-center rounded-3xl bg-accent text-white shadow-glow"
          animate={reduce ? undefined : { y: [0, -6, 0] }}
          transition={{ duration: 3, repeat: Infinity, ease: "easeInOut" }}
        >
          <Icon className="size-8" aria-hidden />
        </motion.span>
        <Badge>{eyebrow}</Badge>
        <h1 className="mt-4 text-4xl font-semibold tracking-tight text-fg sm:text-5xl">{title}</h1>
        <p className="mx-auto mt-4 max-w-xl text-lg text-muted">{intro}</p>
        <p className="mt-3 text-xs text-muted">
          Updated {updated}
          {draft && <span className="ml-2 rounded-full bg-warning/12 px-2 py-0.5 text-warning ring-1 ring-warning/30">Draft · under legal review</span>}
        </p>
      </motion.header>

      <ul className="mt-12 grid grid-cols-2 gap-3 sm:grid-cols-4">
        {highlights.map((h, i) => (
          <motion.li
            key={h.label}
            className="flex flex-col items-center gap-3 rounded-card bg-ink-850 p-5 text-center ring-1 ring-fg/8"
            {...fade(0.1 + i * 0.07)}
            whileHover={reduce ? undefined : { y: -4 }}
          >
            <span className="flex size-12 items-center justify-center rounded-2xl bg-accent/15 text-accent-300">
              <h.icon className="size-6" aria-hidden />
            </span>
            <span className="text-sm font-medium text-fg">{h.label}</span>
          </motion.li>
        ))}
      </ul>

      <ul className="mt-10 space-y-3">
        {items.map((it, i) => {
          const isOpen = open === i;
          return (
            <motion.li
              key={it.title}
              className={cn("overflow-hidden rounded-card bg-ink-850 ring-1 transition", isOpen ? "ring-accent/40" : "ring-fg/8")}
              initial={reduce ? false : { opacity: 0, y: 12 }}
              whileInView={{ opacity: 1, y: 0 }}
              viewport={{ once: true, margin: "-40px" }}
              transition={{ duration: 0.35, delay: (i % 4) * 0.05 }}
            >
              <button
                type="button"
                onClick={() => setOpen(isOpen ? null : i)}
                aria-expanded={isOpen}
                className="flex w-full items-center gap-4 p-4 text-left sm:p-5"
              >
                <span className="flex size-11 shrink-0 items-center justify-center rounded-2xl bg-accent/12 text-accent-300">
                  <it.icon className="size-5" aria-hidden />
                </span>
                <span className="min-w-0 flex-1">
                  <span className="block font-semibold text-fg">{it.title}</span>
                  <span className="mt-0.5 block text-sm text-muted">{it.short}</span>
                </span>
                <motion.span animate={{ rotate: isOpen ? 180 : 0 }} transition={{ duration: 0.2 }} className="text-muted">
                  <ChevronDown className="size-5" aria-hidden />
                </motion.span>
              </button>
              <AnimatePresence initial={false}>
                {isOpen && (
                  <motion.div
                    key="details"
                    initial={{ height: 0, opacity: 0 }}
                    animate={{ height: "auto", opacity: 1 }}
                    exit={{ height: 0, opacity: 0 }}
                    transition={{ duration: 0.25 }}
                  >
                    <ul className="space-y-2 px-5 pb-5 pl-[4.75rem] text-sm text-mist">
                      {it.details.map((d) => (
                        <li key={d} className="relative before:absolute before:-left-4 before:top-2 before:size-1.5 before:rounded-full before:bg-accent">{d}</li>
                      ))}
                    </ul>
                  </motion.div>
                )}
              </AnimatePresence>
            </motion.li>
          );
        })}
      </ul>

      <motion.div className="mt-12 text-center" {...fade(0.2)}>
        <Link href="/contact" className="inline-flex items-center gap-2 rounded-full bg-accent px-5 py-2.5 text-sm font-medium text-white shadow-glow hover:bg-accent-400">
          <Mail className="size-4" aria-hidden /> Questions? Contact us
        </Link>
      </motion.div>
    </div>
  );
}
