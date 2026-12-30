import type { Metadata } from "next";
import { Suspense } from "react";
import { PhoneCall } from "lucide-react";
import { ButtonLink, Card, Logo } from "@chitchat/ui";
import { StoreButtons } from "@/components/blocks";

// A call link: https://mychitchat.co.za/call/<code>. With ChitChat installed
// the phone opens the app (universal links / app links); this page shows when
// ChitChat is not installed or the link was opened in an in-app browser.
export const metadata: Metadata = {
  title: "Join a call on ChitChat",
  description: "You were invited to join a call on ChitChat.",
  openGraph: {
    title: "Join a call on ChitChat",
    description: "Tap to join with the app.",
  },
  robots: { index: false },
};

async function CallLinkContent({ params }: { params: Promise<{ code: string }> }) {
  const { code } = await params;
  const safe = /^[A-Za-z0-9_-]{8,64}$/.test(code) ? code : null;
  return (
    <Card className="w-full max-w-md text-center">
      <div className="mx-auto flex size-16 items-center justify-center rounded-full bg-accent/15">
        <PhoneCall className="size-8 text-accent" aria-hidden />
      </div>
      <h1 className="mt-5 text-2xl font-bold text-fg">You are invited to a call</h1>
      <p className="mt-2 text-sm text-muted">
        {safe
          ? "Open it in ChitChat to join the call."
          : "This call link looks incomplete. Ask for a new one."}
      </p>
      {safe && (
        <ButtonLink className="mt-6 w-full justify-center" href={`chitchat://call/${safe}`}>
          Open in ChitChat
        </ButtonLink>
      )}
      <p className="mt-6 text-xs text-muted">No ChitChat yet? Get it, sign in, then tap the link again.</p>
      <StoreButtons className="mt-3 flex justify-center" />
    </Card>
  );
}

export default function CallPage({ params }: { params: Promise<{ code: string }> }) {
  return (
    <main className="flex min-h-[70dvh] flex-col items-center justify-center gap-8 px-5 py-16">
      <Logo size={44} />
      <Suspense fallback={<div className="h-72 w-full max-w-md animate-pulse rounded-3xl bg-fg/6" />}>
        <CallLinkContent params={params} />
      </Suspense>
    </main>
  );
}
