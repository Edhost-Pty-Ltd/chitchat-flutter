import type { Metadata } from "next";
import { Suspense } from "react";
import { Loader2 } from "lucide-react";
import { MeetingFlow } from "@/components/meeting/flow";

export const metadata: Metadata = { title: "Meeting" };

export default function Page({ params }: PageProps<"/meeting/[id]">) {
  return (
    <Suspense fallback={<div className="flex min-h-dvh items-center justify-center"><Loader2 className="size-8 animate-spin text-accent" aria-label="Loading" /></div>}>
      <MeetingFlow params={params} />
    </Suspense>
  );
}
