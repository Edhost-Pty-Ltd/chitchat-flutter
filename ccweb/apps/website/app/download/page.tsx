import type { Metadata } from "next";
import { urls } from "@chitchat/config";
import { ButtonLink, Card, Logo } from "@chitchat/ui";
import { PageHero, StoreButtons } from "@/components/blocks";

export const metadata: Metadata = { title: "Download" };

export default function DownloadPage() {
  return (
    <>
      <PageHero eyebrow="Download" title="Get ChitChat" intro="ChitChat and ChitChat Business are apps for iPhone and Android. On a computer, use ChitChat Web and link it to your phone." />
      <div className="mx-auto grid max-w-4xl gap-5 px-5 pb-20 md:grid-cols-2">
        {(["messenger", "business"] as const).map((v) => (
          <Card key={v}>
            <Logo variant={v} size={48} />
            <StoreButtons className="mt-6" />
          </Card>
        ))}
        <Card className="md:col-span-2">
          <h2 className="text-lg font-semibold text-white">On a computer</h2>
          <p className="mt-2 text-sm text-muted">Open ChitChat Web, then scan the QR code with ChitChat on your phone (Linked devices).</p>
          <ButtonLink className="mt-4" href={urls.webApp}>Open ChitChat Web</ButtonLink>
        </Card>
      </div>
    </>
  );
}
