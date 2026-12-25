import type { Metadata } from "next";
import { content, isPlaceholder, urls } from "@chitchat/config";
import { ButtonLink, Card, PlaceholderNote } from "@chitchat/ui";
import { PageHero } from "@/components/blocks";

export const metadata: Metadata = { title: "Support" };

const faqs: [string, string][] = [
  ["How do I use ChitChat on my computer?", "Open ChitChat Web and scan the QR code with the ChitChat app on your phone, from Linked devices. Your phone approves the sign-in."],
  ["Can someone join my meeting without ChitChat?", "Yes, if you turn on guest access. They need the meeting link and the access code, and a host must admit them from the waiting room."],
  ["Why does signing in on another phone sign me out?", "A ChitChat account is active on one phone at a time. Signing in on a new phone signs the old one out. Linked computers keep working."],
];

export default function SupportPage() {
  const email = content.supportEmail;
  return (
    <>
      <PageHero eyebrow="Support" title="How can we help?" intro="Answers to common questions about ChitChat." />
      <div className="mx-auto max-w-3xl space-y-4 px-5 pb-10">
        {faqs.map(([q, a]) => (
          <Card key={q}>
            <h2 className="font-semibold text-white">{q}</h2>
            <p className="mt-2 text-sm text-muted">{a}</p>
          </Card>
        ))}
        <Card>
          <h2 className="font-semibold text-white">Contact us</h2>
          <div className="mt-3">
            {isPlaceholder(email) ? <PlaceholderNote label={email.label} /> : <ButtonLink href={`mailto:${email}`}>{email}</ButtonLink>}
          </div>
        </Card>
        <p className="pt-4 text-center text-sm text-muted">
          Looking for meetings? <a className="text-accent-300 hover:text-white" href={urls.meetings}>Open ChitChat Meetings</a>
        </p>
      </div>
    </>
  );
}
