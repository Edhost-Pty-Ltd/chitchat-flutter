import type { Metadata } from "next";
import { LegalPage } from "@/components/legal-page";

export const metadata: Metadata = { title: "Privacy Policy", description: "What ChitChat collects, why, and how long we keep it." };

export default function Page() {
  return <LegalPage kind="privacy" />;
}
