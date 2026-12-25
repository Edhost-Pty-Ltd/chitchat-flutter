import type { Metadata, Viewport } from "next";
import { Geist, Geist_Mono } from "next/font/google";
import { urls } from "@chitchat/config";
import { SiteFooter, SiteHeader } from "@/components/site-chrome";
import "./globals.css";

const geistSans = Geist({ variable: "--font-geist-sans", subsets: ["latin"] });
const geistMono = Geist_Mono({ variable: "--font-geist-mono", subsets: ["latin"] });

export const metadata: Metadata = {
  metadataBase: new URL(urls.website),
  title: { default: "ChitChat – chat, call and meet", template: "%s · ChitChat" },
  description:
    "ChitChat and ChitChat Business: messaging, voice and video calls, meetings you can join from a browser, and tools for talking to customers.",
  icons: { icon: "/brand/chitchat-logo.png" },
  openGraph: { type: "website", siteName: "ChitChat", images: ["/brand/chitchat-logo.png"] },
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
      <body className="glow-bg flex min-h-full flex-col font-sans">
        <SiteHeader />
        <main className="flex-1">{children}</main>
        <SiteFooter />
      </body>
    </html>
  );
}
