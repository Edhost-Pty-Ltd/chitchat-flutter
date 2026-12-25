"use client";
// Animated illustrations for the home page. They show how the features look;
// they are not live data. Animations stop when the user prefers reduced motion.
import { motion, useReducedMotion } from "framer-motion";
import { AlarmClock, BadgeCheck, Bell, CheckCircle2, CreditCard, Package, ScanFace, ShoppingBag, Truck } from "lucide-react";

const loop = { repeat: Infinity, ease: "easeInOut" } as const;

/** Face check: a scan line sweeps the face, then the badge confirms it. */
export function FaceScanArt() {
  const reduce = useReducedMotion();
  return (
    <div aria-hidden className="relative mx-auto flex aspect-square w-full max-w-sm items-center justify-center">
      <motion.div
        className="absolute inset-6 rounded-full bg-glow/20 blur-3xl"
        animate={reduce ? undefined : { opacity: [0.4, 0.9, 0.4], scale: [0.95, 1.05, 0.95] }}
        transition={{ duration: 4, ...loop }}
      />
      <div className="relative size-64 overflow-hidden rounded-[2.5rem] bg-ink-900 shadow-glow ring-1 ring-accent/30">
        {/* Corner brackets */}
        {["left-4 top-4 border-l-4 border-t-4 rounded-tl-2xl", "right-4 top-4 border-r-4 border-t-4 rounded-tr-2xl", "left-4 bottom-4 border-l-4 border-b-4 rounded-bl-2xl", "right-4 bottom-4 border-r-4 border-b-4 rounded-br-2xl"].map((c, i) => (
          <motion.span
            key={c}
            className={`absolute size-10 border-accent ${c}`}
            animate={reduce ? undefined : { opacity: [0.5, 1, 0.5] }}
            transition={{ duration: 2, delay: i * 0.15, ...loop }}
          />
        ))}
        <ScanFace className="absolute inset-0 m-auto size-32 text-accent-300" strokeWidth={1.2} />
        {/* Scan line */}
        <motion.div
          className="absolute inset-x-6 h-16 bg-gradient-to-b from-transparent via-accent/35 to-transparent"
          initial={{ top: "-20%" }}
          animate={reduce ? { top: "40%" } : { top: ["-20%", "100%", "-20%"] }}
          transition={{ duration: 3.2, ...loop }}
        />
        {/* Verified badge */}
        <motion.div
          className="absolute inset-x-0 bottom-5 mx-auto flex w-fit items-center gap-1.5 rounded-full bg-success px-3 py-1.5 text-xs font-semibold text-white shadow-lg"
          animate={reduce ? undefined : { opacity: [0, 0, 1, 1, 0], y: [8, 8, 0, 0, 8] }}
          transition={{ duration: 3.2, times: [0, 0.45, 0.55, 0.9, 1], ...loop }}
        >
          <BadgeCheck className="size-4" /> Verified
        </motion.div>
      </div>
    </div>
  );
}

/** Checkout: items drop in, the button pulses, the order is placed. */
export function CheckoutArt() {
  const reduce = useReducedMotion();
  const items = [
    { name: "Leather sneakers", qty: 1, price: "R 899" },
    { name: "Canvas tote", qty: 2, price: "R 340" },
  ];
  return (
    <div aria-hidden className="relative mx-auto w-full max-w-sm">
      <div className="absolute -inset-6 rounded-[2.5rem] bg-glow/15 blur-3xl" />
      <div className="relative overflow-hidden rounded-panel bg-ink-900 p-5 shadow-glow ring-1 ring-fg/10">
        <div className="mb-4 flex items-center gap-2 text-sm font-semibold text-fg">
          <ShoppingBag className="size-4 text-accent-300" /> Checkout
        </div>
        <div className="space-y-2">
          {items.map((it, i) => (
            <motion.div
              key={it.name}
              className="flex items-center gap-3 rounded-2xl bg-ink-800 p-3"
              initial={{ opacity: 0, x: -16 }}
              whileInView={{ opacity: 1, x: 0 }}
              viewport={{ once: true }}
              transition={{ delay: 0.2 + i * 0.15 }}
            >
              <span className="flex size-9 items-center justify-center rounded-xl bg-accent/15 text-accent-300"><Package className="size-4" /></span>
              <span className="flex-1 text-sm text-fg">{it.name} <span className="text-muted">× {it.qty}</span></span>
              <span className="text-sm font-medium text-fg">{it.price}</span>
            </motion.div>
          ))}
        </div>
        <div className="mt-4 flex items-center justify-between border-t border-fg/8 pt-4 text-sm">
          <span className="text-muted">Total</span>
          <span className="text-lg font-semibold text-fg">R 1 239</span>
        </div>
        <motion.div
          className="mt-4 flex items-center justify-center gap-2 rounded-full bg-accent py-3 text-sm font-semibold text-white"
          animate={reduce ? undefined : { scale: [1, 1.03, 1] }}
          transition={{ duration: 1.6, ...loop }}
        >
          <CreditCard className="size-4" /> Place order
        </motion.div>
        <motion.div
          className="mt-3 flex items-center gap-2 rounded-2xl bg-success/12 p-3 text-xs text-success"
          animate={reduce ? undefined : { opacity: [0, 0, 1, 1, 0] }}
          transition={{ duration: 4, times: [0, 0.4, 0.5, 0.9, 1], ...loop }}
        >
          <CheckCircle2 className="size-4" /> Order sent to the chat
          <Truck className="ml-auto size-4" />
        </motion.div>
      </div>
    </div>
  );
}

/** Reminders: the bell rings and the reminder card slides in with a countdown. */
export function ReminderArt() {
  const reduce = useReducedMotion();
  return (
    <div aria-hidden className="relative mx-auto flex w-full max-w-sm flex-col items-center gap-5">
      <div className="absolute -inset-6 rounded-[2.5rem] bg-glow/15 blur-3xl" />
      <motion.span
        className="relative flex size-20 items-center justify-center rounded-3xl bg-accent text-white shadow-glow"
        animate={reduce ? undefined : { rotate: [0, -14, 12, -8, 6, 0, 0] }}
        transition={{ duration: 2.4, times: [0, 0.08, 0.16, 0.24, 0.32, 0.4, 1], ...loop }}
      >
        <Bell className="size-9" />
      </motion.span>
      <motion.div
        className="relative w-full rounded-card bg-ink-900 p-4 shadow-glow ring-1 ring-fg/10"
        initial={{ opacity: 0, y: 20 }}
        whileInView={{ opacity: 1, y: 0 }}
        viewport={{ once: true }}
        transition={{ delay: 0.2 }}
      >
        <div className="flex items-center gap-3">
          <span className="flex size-10 items-center justify-center rounded-2xl bg-accent/15 text-accent-300"><AlarmClock className="size-5" /></span>
          <div className="min-w-0 flex-1">
            <p className="truncate text-sm font-semibold text-fg">Client call</p>
            <p className="text-xs text-muted">Starts in 10 min · 15:00</p>
          </div>
        </div>
        <div className="mt-3 h-1.5 overflow-hidden rounded-full bg-accent/15">
          <motion.div
            className="h-full rounded-full bg-accent"
            initial={{ width: "15%" }}
            animate={reduce ? { width: "70%" } : { width: ["15%", "95%"] }}
            transition={{ duration: 5, ...loop, repeatType: "loop", ease: "linear" }}
          />
        </div>
      </motion.div>
      <div className="relative flex gap-2">
        {["1 hr", "30 min", "10 min", "Now"].map((t, i) => (
          <motion.span
            key={t}
            className="rounded-full bg-ink-800 px-3 py-1 text-xs text-mist ring-1 ring-fg/8"
            initial={{ opacity: 0, scale: 0.8 }}
            whileInView={{ opacity: 1, scale: 1 }}
            viewport={{ once: true }}
            transition={{ delay: 0.4 + i * 0.1 }}
          >
            {t}
          </motion.span>
        ))}
      </div>
    </div>
  );
}
