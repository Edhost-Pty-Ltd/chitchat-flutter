import type { Metadata } from "next";
import { BarChart3, Megaphone, ShoppingBag, Store, Tags, UserCog, Video } from "lucide-react";
import { urls } from "@chitchat/config";
import { ButtonLink } from "@chitchat/ui";
import { FeatureGrid, PageHero, Section, StoreButtons, type Feature } from "@/components/blocks";

export const metadata: Metadata = {
  title: "ChitChat Business",
  description: "Talk to customers on ChitChat: catalog, orders in chat, broadcasts, labels, a team of agents and meetings.",
};

// From ccmobile/lib/features/business (dashboard, catalog, checkout, broadcasts, labels, team).
const features: Feature[] = [
  { icon: Store, title: "Product catalog", body: "List your products with photos and prices. Customers browse the catalog from your profile." },
  { icon: ShoppingBag, title: "Orders in chat", body: "Customers check out from the catalog and the order lands in your chat with them, with order tracking." },
  { icon: Megaphone, title: "Broadcasts", body: "Send one message to many customers at once." },
  { icon: Tags, title: "Chat labels", body: "Sort conversations with labels so nothing gets lost." },
  { icon: UserCog, title: "Team of agents", body: "Add agents to your business account and see who is available on the team dashboard." },
  { icon: BarChart3, title: "Business dashboard", body: "Your conversations, orders and team in one place." },
  { icon: Video, title: "Meetings with customers", body: "Schedule a meeting and share a link. Customers without ChitChat join as guests through the waiting room." },
];

export default function BusinessPage() {
  return (
    <>
      <PageHero eyebrow="ChitChat Business" title="Serve customers where they already chat" intro="ChitChat Business is a separate app for businesses. It keeps everything in ChitChat and adds tools for selling and support.">
        <ButtonLink href={urls.webApp}>Open ChitChat Web</ButtonLink>
        <ButtonLink tone="secondary" href={urls.meetings}>Start a meeting</ButtonLink>
      </PageHero>
      <Section title="Built for talking to customers">
        <FeatureGrid features={features} />
      </Section>
      <Section title="Get ChitChat Business">
        <div className="flex justify-center"><StoreButtons /></div>
      </Section>
    </>
  );
}
