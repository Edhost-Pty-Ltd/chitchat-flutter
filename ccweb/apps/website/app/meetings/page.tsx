import type { Metadata } from "next";
import { DoorOpen, KeyRound, Lock, MessageSquareText, MonitorUp, UserMinus } from "lucide-react";
import { urls } from "@chitchat/config";
import { ButtonLink } from "@chitchat/ui";
import { FeatureGrid, PageHero, Section, type Feature } from "@/components/blocks";

export const metadata: Metadata = {
  title: "Meetings",
  description: "Video meetings in the browser for ChitChat users and guests, with a waiting room, access codes and host controls.",
};

const features: Feature[] = [
  { icon: KeyRound, title: "Link and access code", body: "Each meeting has its own code. The link alone does not let anyone in." },
  { icon: DoorOpen, title: "Waiting room", body: "Guests and people you did not invite wait until a host admits them or declines." },
  { icon: UserMinus, title: "Host controls", body: "Remove a participant, lock the meeting so nobody new can ask to join, or turn guest access off." },
  { icon: MessageSquareText, title: "Meeting chat", body: "Everyone who is let in can chat during the meeting." },
  { icon: MonitorUp, title: "Screen sharing", body: "Share your screen from the browser." },
  { icon: Lock, title: "Sign in with your phone", body: "ChitChat users sign in by scanning a QR code with the ChitChat app. No password." },
];

export default function MeetingsPage() {
  return (
    <>
      <PageHero eyebrow="ChitChat Meetings" title="Meet in the browser, with or without the app" intro="Invited ChitChat contacts go straight in. Everyone else joins as a guest with the access code, and a host lets them in.">
        <ButtonLink href={urls.meetings}>Open ChitChat Meetings</ButtonLink>
      </PageHero>
      <Section title="How it works">
        <FeatureGrid features={features} />
      </Section>
    </>
  );
}
