import type { LucideIcon } from "lucide-react";
import { Apple, Play } from "lucide-react";
import { content, isPlaceholder, type Placeholder } from "@chitchat/config";
import { Badge, Card, PlaceholderNote } from "@chitchat/ui";
import { Reveal } from "./reveal";

export function Section({ id, eyebrow, title, intro, children }: {
  id?: string; eyebrow?: string; title: string; intro?: string; children: React.ReactNode;
}) {
  return (
    <section id={id} className="mx-auto max-w-6xl scroll-mt-20 px-5 py-20">
      <Reveal className="mx-auto mb-12 max-w-2xl text-center">
        {eyebrow && <Badge className="mb-4">{eyebrow}</Badge>}
        <h2 className="text-3xl font-semibold tracking-tight text-fg sm:text-4xl">{title}</h2>
        {intro && <p className="mt-4 text-lg text-muted">{intro}</p>}
      </Reveal>
      {children}
    </section>
  );
}

export interface Feature {
  icon: LucideIcon;
  title: string;
  body: string;
}

export function FeatureGrid({ features }: { features: Feature[] }) {
  return (
    <div className="grid gap-5 sm:grid-cols-2 lg:grid-cols-3">
      {features.map((f, i) => (
        <Reveal key={f.title} delay={(i % 3) * 0.06}>
          <Card className="h-full transition hover:ring-accent/40">
            <span className="mb-4 inline-flex size-11 items-center justify-center rounded-xl bg-accent/15 text-accent-300 ring-1 ring-accent/30">
              <f.icon className="size-5" aria-hidden />
            </span>
            <h3 className="text-lg font-semibold text-fg">{f.title}</h3>
            <p className="mt-2 text-sm leading-relaxed text-muted">{f.body}</p>
          </Card>
        </Reveal>
      ))}
    </div>
  );
}

/** Store buttons: links only once the owner confirms them, otherwise a labelled placeholder. */
export function StoreButtons({ className }: { className?: string }) {
  const stores: { label: string; sub: string; icon: LucideIcon; url: string | Placeholder }[] = [
    { label: "App Store", sub: "Download on the", icon: Apple, url: content.appStoreUrl },
    { label: "Google Play", sub: "Get it on", icon: Play, url: content.playStoreUrl },
  ];
  return (
    <div className={className}>
      <div className="flex flex-wrap gap-3">
        {stores.map((s) =>
          isPlaceholder(s.url) ? (
            <div key={s.label} className="flex flex-col items-start gap-1.5">
              <span aria-disabled className="flex cursor-not-allowed items-center gap-3 rounded-2xl bg-fg/6 px-5 py-3 text-left opacity-70 ring-1 ring-fg/10">
                <s.icon className="size-6 text-fg" aria-hidden />
                <span>
                  <span className="block text-[11px] text-muted">{s.sub}</span>
                  <span className="block text-sm font-semibold text-fg">{s.label}</span>
                </span>
              </span>
              <PlaceholderNote label={s.url.label} />
            </div>
          ) : (
            <a key={s.label} href={s.url} className="flex items-center gap-3 rounded-2xl bg-fg/8 px-5 py-3 ring-1 ring-fg/12 transition hover:bg-fg/14">
              <s.icon className="size-6 text-fg" aria-hidden />
              <span>
                <span className="block text-[11px] text-muted">{s.sub}</span>
                <span className="block text-sm font-semibold text-fg">{s.label}</span>
              </span>
            </a>
          ),
        )}
      </div>
    </div>
  );
}

export function PageHero({ eyebrow, title, intro, children }: { eyebrow: string; title: string; intro: string; children?: React.ReactNode }) {
  return (
    <section className="mx-auto max-w-4xl px-5 pb-8 pt-20 text-center">
      <Reveal>
        <Badge className="mb-5">{eyebrow}</Badge>
        <h1 className="text-4xl font-semibold tracking-tight text-fg sm:text-5xl">{title}</h1>
        <p className="mx-auto mt-5 max-w-2xl text-lg text-muted">{intro}</p>
        {children && <div className="mt-8 flex flex-wrap justify-center gap-3">{children}</div>}
      </Reveal>
    </section>
  );
}

export function PlaceholderPage({ title, label, intro }: { title: string; label: string; intro: string }) {
  return (
    <section className="mx-auto max-w-3xl px-5 py-20">
      <h1 className="text-4xl font-semibold tracking-tight text-fg">{title}</h1>
      <p className="mt-4 text-muted">{intro}</p>
      <Card className="mt-8 border border-dashed border-warning/50">
        <PlaceholderNote label={label} />
        <p className="mt-3 text-sm text-muted">This page will show the approved text once it is supplied. Nothing here is a legal statement yet.</p>
      </Card>
    </section>
  );
}

/** A feature row: art on one side, a short headline and icon chips on the other. */
export function ShowcaseRow({ id, eyebrow, title, body, chips, art, flip }: {
  id?: string;
  eyebrow: string;
  title: string;
  body: string;
  chips: { icon: LucideIcon; label: string }[];
  art: React.ReactNode;
  flip?: boolean;
}) {
  return (
    <section id={id} className="mx-auto grid max-w-6xl scroll-mt-20 items-center gap-12 px-5 py-16 md:grid-cols-2 md:py-20">
      <Reveal className={flip ? "md:order-2" : undefined}>
        <Badge className="mb-4">{eyebrow}</Badge>
        <h2 className="text-3xl font-semibold tracking-tight text-fg sm:text-4xl">{title}</h2>
        <p className="mt-4 max-w-md text-lg text-muted">{body}</p>
        <ul className="mt-6 flex flex-wrap gap-2">
          {chips.map((c) => (
            <li key={c.label} className="inline-flex items-center gap-2 rounded-full bg-ink-850 px-3.5 py-2 text-sm text-mist ring-1 ring-fg/8">
              <c.icon className="size-4 text-accent-300" aria-hidden /> {c.label}
            </li>
          ))}
        </ul>
      </Reveal>
      <Reveal delay={0.1} className={flip ? "md:order-1" : undefined}>
        {art}
      </Reveal>
    </section>
  );
}
