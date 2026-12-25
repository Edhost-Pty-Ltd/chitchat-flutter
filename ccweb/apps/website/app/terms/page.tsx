import type { Metadata } from "next";
import { content, isPlaceholder } from "@chitchat/config";
import { PlaceholderPage } from "@/components/blocks";

export const metadata: Metadata = { title: "Terms and Conditions" };

export default function Page() {
  const doc = content.terms;
  if (isPlaceholder(doc)) {
    return <PlaceholderPage title="Terms and Conditions" label={doc.label} intro="The approved Terms and Conditions for ChitChat will be published here." />;
  }
  return <article className="mx-auto max-w-3xl px-5 py-20 whitespace-pre-line text-mist">{doc}</article>;
}
