import type { Metadata } from "next";
import { content, isPlaceholder } from "@chitchat/config";
import { PlaceholderPage } from "@/components/blocks";

export const metadata: Metadata = { title: "Pricing" };

export default function PricingPage() {
  const p = content.pricing;
  if (isPlaceholder(p)) {
    return <PlaceholderPage title="Pricing" label={p.label} intro="Plans and prices for ChitChat Business have not been published yet." />;
  }
  return <section className="mx-auto max-w-3xl px-5 py-20 whitespace-pre-line">{p}</section>;
}
