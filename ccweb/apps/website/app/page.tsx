import Link from "next/link";
import {
  AlarmClock, BellRing, Building2, KeyRound, Lock, PackageCheck, ShieldAlert, ShoppingBag, Smartphone, Store, CalendarDays, Images, Laptop, MapPin, MessageCircle, Phone, ScanFace, ShieldCheck, Sparkles, Users, Video,
} from "lucide-react";
import { urls } from "@chitchat/config";
import { Badge, ButtonLink, Card, Logo } from "@chitchat/ui";
import { FeatureGrid, Section, ShowcaseRow, StoreButtons, type Feature } from "@/components/blocks";
import { CheckoutArt, FaceScanArt, ReminderArt } from "@/components/showcase";
import { Reveal } from "@/components/reveal";
import { ChatPreview } from "@/components/chat-preview";

// Everything listed here exists in the ChitChat apps today (ccmobile/).
const features: Feature[] = [
  { icon: MessageCircle, title: "Chats and groups", body: "One-to-one and group chats with photos, videos, documents, voice notes and reactions." },
  { icon: Phone, title: "Voice and video calls", body: "Calls that ring your phone even when it is asleep. Add people to make a group call of up to 30." },
  { icon: CalendarDays, title: "Meetings", body: "Schedule a meeting, invite people from your chats and get reminders. Anyone you allow can join from a browser." },
  { icon: Sparkles, title: "Status updates", body: "Share photos, videos and text that disappear after 24 hours, and choose who sees them." },
  { icon: MapPin, title: "Location and live location", body: "Send a place from the map, or share where you are live while you travel." },
  { icon: AlarmClock, title: "Reminders", body: "Set a reminder inside a chat. ChitChat Calendar messages you before it is due." },
  { icon: Laptop, title: "Linked devices", body: "Use ChitChat on your computer: scan a QR code with your phone and your chats and contacts follow." },
  { icon: ScanFace, title: "Face check at sign-in", body: "Signing in on a new phone asks for a face check, so a code alone is not enough to take over your account." },
  { icon: ShieldCheck, title: "One phone, one login", body: "Signing in on another phone signs the old one out, so your account is only active where you are." },
];

export default function Home() {
  return (
    <>
      <section className="mx-auto grid max-w-6xl items-center gap-12 px-5 pb-16 pt-16 lg:grid-cols-[1.05fr_1fr] lg:pt-24">
        <Reveal>
          <Badge className="mb-6">Messenger · Business · Meetings</Badge>
          <h1 className="text-4xl font-semibold leading-[1.08] tracking-tight text-fg sm:text-6xl">
            Chat, call and meet with the people who matter.
          </h1>
          <p className="mt-6 max-w-xl text-lg text-muted">
            ChitChat brings messaging, voice and video calls and meetings together. ChitChat Business adds a catalog, orders, broadcasts and a team inbox for talking to customers.
          </p>
          <div className="mt-8 flex flex-wrap gap-3">
            <ButtonLink href={urls.meetings}>
              <Video className="size-4" aria-hidden /> Start or join a meeting
            </ButtonLink>
            <ButtonLink tone="secondary" href={urls.webApp}>
              <Laptop className="size-4" aria-hidden /> Open ChitChat Web
            </ButtonLink>
          </div>
          <StoreButtons className="mt-8" />
        </Reveal>
        <Reveal delay={0.1}>
          <ChatPreview />
        </Reveal>
      </section>

      <ShowcaseRow
        id="safety"
        eyebrow="Safety"
        title="Your face is the key"
        body="A stolen SMS code is not enough. Signing in on a new phone needs your face."
        chips={[
          { icon: ScanFace, label: "Live face check" },
          { icon: ShieldAlert, label: "Stops SIM-swap scams" },
          { icon: Smartphone, label: "One phone, one login" },
          { icon: KeyRound, label: "Meeting access codes" },
        ]}
        art={<FaceScanArt />}
      />

      <ShowcaseRow
        eyebrow="ChitChat Business"
        title="Order in the chat"
        body="Customers pick from your catalog and check out. The order lands in your chat."
        chips={[
          { icon: Store, label: "Catalog" },
          { icon: ShoppingBag, label: "Checkout" },
          { icon: PackageCheck, label: "Order tracking" },
        ]}
        art={<CheckoutArt />}
        flip
      />

      <ShowcaseRow
        eyebrow="Reminders"
        title="Never miss it"
        body="Set a reminder in any chat. ChitChat Calendar nudges you before it is due."
        chips={[
          { icon: BellRing, label: "Countdown alerts" },
          { icon: AlarmClock, label: "Meeting reminders" },
          { icon: Lock, label: "Only you see yours" },
        ]}
        art={<ReminderArt />}
      />

      <Section id="features" eyebrow="Features" title="Everything in one app" intro="The features below are in the ChitChat app now.">
        <FeatureGrid features={features} />
      </Section>

      <Section eyebrow="Two apps" title="Pick the app that fits" intro="Both use the same account system and talk to each other. A Business account is for talking to customers.">
        <div className="grid gap-5 md:grid-cols-2">
          <Reveal>
            <Card className="h-full">
              <Logo variant="messenger" size={44} />
              <p className="mt-4 text-muted">For friends, family and groups: chats, calls, status updates, meetings and reminders.</p>
              <ul className="mt-5 space-y-2 text-sm text-mist">
                <li className="flex gap-2"><Users className="size-4 text-accent-300" aria-hidden /> Groups with invite links and admins</li>
                <li className="flex gap-2"><Images className="size-4 text-accent-300" aria-hidden /> Media saved for quick replay</li>
              </ul>
            </Card>
          </Reveal>
          <Reveal delay={0.06}>
            <Card className="h-full ring-accent/30">
              <Logo variant="business" size={44} />
              <p className="mt-4 text-muted">For shops and service businesses: a product catalog, orders in chat, broadcasts, labels and a team of agents.</p>
              <Link href="/business" className="mt-5 inline-flex items-center gap-2 text-sm font-medium text-accent-300 hover:text-fg">
                <Building2 className="size-4" aria-hidden /> See ChitChat Business
              </Link>
            </Card>
          </Reveal>
        </div>
      </Section>

      <Section eyebrow="Meetings" title="Meetings anyone can join from a browser" intro="Invite ChitChat contacts, or share a link and an access code with people who do not have the app. You decide who comes in.">
        <div className="grid gap-5 md:grid-cols-3">
          {[
            ["Waiting room", "Guests wait until a host lets them in. Hosts can remove people and lock the meeting."],
            ["Access code", "A meeting link alone is not enough: guests also need the meeting's code."],
            ["Works with the app", "Meetings scheduled in the ChitChat app use the same link, so invitees can join from their phone or a browser."],
          ].map(([t, b], i) => (
            <Reveal key={t} delay={i * 0.06}>
              <Card className="h-full">
                <h3 className="font-semibold text-fg">{t}</h3>
                <p className="mt-2 text-sm text-muted">{b}</p>
              </Card>
            </Reveal>
          ))}
        </div>
        <div className="mt-10 text-center">
          <ButtonLink href={urls.meetings}>Go to ChitChat Meetings</ButtonLink>
        </div>
      </Section>
    </>
  );
}
