import type { Metadata, Viewport } from "next";
import { Geist, Geist_Mono } from "next/font/google";
import { urls } from "@chitchat/config";
import { ErrorBoundary } from "@/components/error-boundary";
import "./globals.css";

const geistSans = Geist({ variable: "--font-geist-sans", subsets: ["latin"] });
const geistMono = Geist_Mono({ variable: "--font-geist-mono", subsets: ["latin"] });

export const metadata: Metadata = {
  metadataBase: new URL(urls.meetings),
  title: { default: "ChitChat Meetings", template: "%s · ChitChat Meetings" },
  description: "Video meetings for ChitChat users and guests.",
  icons: { icon: "/brand/chitchat-logo.png" },
  // Meeting pages are private: keep them out of search results.
  robots: { index: false, follow: false },
};

export const viewport: Viewport = {
  colorScheme: "light dark",
  themeColor: [
    { media: "(prefers-color-scheme: light)", color: "#f3f6fb" },
    { media: "(prefers-color-scheme: dark)", color: "#030817" },
  ],
};

export default function RootLayout({ children }: LayoutProps<"/">) {
  return (
    <html lang="en" className={`${geistSans.variable} ${geistMono.variable} h-full antialiased`}>
      <body className="min-h-full font-sans"><ErrorBoundary>{children}</ErrorBoundary></body>
    </html>
  );
}
