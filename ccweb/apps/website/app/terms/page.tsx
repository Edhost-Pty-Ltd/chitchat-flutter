import type { Metadata } from "next";
import { LegalPage } from "@/components/legal-page";

export const metadata: Metadata = { title: "Terms of Use", description: "The rules for using ChitChat and ChitChat Business." };

export default function Page() {
  return <LegalPage kind="terms" />;
}
