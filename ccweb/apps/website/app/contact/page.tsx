import type { Metadata } from "next";
import { Clock, Mail, ShieldAlert } from "lucide-react";
import { ContactForm } from "@/components/contact-form";
import { Reveal } from "@/components/reveal";
import { Badge } from "@chitchat/ui";

export const metadata: Metadata = { title: "Contact us", description: "Questions, account help or a scam to report. Send us a message." };

export default function ContactPage() {
  return (
    <div className="mx-auto grid max-w-6xl gap-10 px-5 pb-24 pt-16 lg:grid-cols-[1fr_1.4fr]">
      <Reveal>
        <span className="mb-6 flex size-16 items-center justify-center rounded-3xl bg-accent text-white shadow-glow">
          <Mail className="size-8" aria-hidden />
        </span>
        <Badge>Contact us</Badge>
        <h1 className="mt-4 text-4xl font-semibold tracking-tight text-fg sm:text-5xl">How can we help?</h1>
        <p className="mt-4 text-lg text-muted">Pick a topic, write a few words, done.</p>
        <ul className="mt-8 space-y-3 text-sm text-mist">
          <li className="flex items-center gap-3"><Clock className="size-5 text-accent-300" aria-hidden /> We reply by email</li>
          <li className="flex items-center gap-3"><ShieldAlert className="size-5 text-danger" aria-hidden /> We never ask for your sign-in code</li>
        </ul>
      </Reveal>
      <Reveal delay={0.1}>
        <ContactForm />
      </Reveal>
    </div>
  );
}
