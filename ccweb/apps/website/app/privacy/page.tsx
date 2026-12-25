import type { Metadata } from "next";
import { content, isPlaceholder } from "@chitchat/config";
import { PlaceholderPage } from "@/components/blocks";

export const metadata: Metadata = { title: "Privacy Policy" };

export default function Page() {
  const doc = content.privacyPolicy;
  if (isPlaceholder(doc)) {
    return <PlaceholderPage title="Privacy Policy" label={doc.label} intro="The approved Privacy Policy for ChitChat will be published here." />;
  }
  return <article className="mx-auto max-w-3xl px-5 py-20 whitespace-pre-line text-mist">{doc}</article>;
}
