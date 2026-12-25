import type { Metadata } from "next";
import { Suspense } from "react";
import { NewMeeting } from "@/components/new-meeting";

export const metadata: Metadata = { title: "New meeting" };

export default function Page() {
  return (
    <Suspense>
      <NewMeeting />
    </Suspense>
  );
}
