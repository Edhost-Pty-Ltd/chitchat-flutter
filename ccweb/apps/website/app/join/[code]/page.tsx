import type { Metadata } from "next";
import { Suspense } from "react";
import { Users } from "lucide-react";
import { ButtonLink, Card, Logo } from "@chitchat/ui";
import { StoreButtons } from "@/components/blocks";

// A group invite link: https://mychitchat.co.za/join/<code>. With ChitChat
// installed the phone opens the app straight away (universal links / app
// links, public/.well-known); this page shows when it is not installed, or
// when an app's own browser kept the link (Instagram, TikTok).
export const metadata: Metadata = {
  title: "Join a group on ChitChat",
  description: "You were invited to a group on ChitChat. Open the link in the app to see who is in it and join.",
  openGraph: {
    title: "Join a group on ChitChat",
    description: "Tap to see who is in it and join.",
  },
  robots: { index: false },
};

async function Invite({ params }: { params: Promise<{ code: string }> }) {
  const { code } = await params;
  const safe = /^[A-Za-z0-9_-]{8,64}$/.test(code) ? code : null;
  return (
    <Card className="w-full max-w-md text-center">
      <div className="mx-auto flex size-16 items-center justify-center rounded-full bg-accent/15">
        <Users className="size-8 text-accent" aria-hidden />
      </div>
      <h1 className="mt-5 text-2xl font-bold text-fg">You are invited to a group</h1>
      <p className="mt-2 text-sm text-muted">
        {safe
          ? "Open it in ChitChat to see who is in the group, the friends you know there, and join."
          : "This invite link looks incomplete. Ask for the link again."}
      </p>
      {safe && (
        <ButtonLink className="mt-6 w-full justify-center" href={`chitchat://join/${safe}`}>
          Open in ChitChat
        </ButtonLink>
      )}
      <p className="mt-6 text-xs text-muted">No ChitChat yet? Get it, sign in, then tap the link again.</p>
      <StoreButtons className="mt-3 flex justify-center" />
    </Card>
  );
}

export default function JoinPage({ params }: { params: Promise<{ code: string }> }) {
  return (
    <main className="flex min-h-[70dvh] flex-col items-center justify-center gap-8 px-5 py-16">
      <Logo size={44} />
      <Suspense fallback={<div className="h-72 w-full max-w-md animate-pulse rounded-3xl bg-fg/6" />}>
        <Invite params={params} />
      </Suspense>
    </main>
  );
}
