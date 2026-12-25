import Link from "next/link";
import { Menu, X } from "lucide-react";
import { content, isPlaceholder, urls } from "@chitchat/config";
import { ButtonLink, Logo, PlaceholderNote } from "@chitchat/ui";

const nav = [
  { href: "/#features", label: "Features" },
  { href: "/business", label: "Business" },
  { href: "/meetings", label: "Meetings" },
  { href: "/download", label: "Download" },
  { href: "/support", label: "Support" },
];

export function SiteHeader() {
  return (
    <header className="sticky top-0 z-40 border-b border-white/6 bg-ink-950/75 backdrop-blur-xl">
      <div className="mx-auto flex h-16 max-w-6xl items-center justify-between gap-3 px-4 sm:gap-6 sm:px-5">
        <Link href="/" aria-label="ChitChat home">
          <Logo size={32} />
        </Link>
        <nav className="hidden items-center gap-1 md:flex" aria-label="Main">
          {nav.map((n) => (
            <Link key={n.href} href={n.href} className="rounded-full px-3 py-2 text-sm text-mist transition hover:bg-white/6 hover:text-white">
              {n.label}
            </Link>
          ))}
        </nav>
        <div className="flex items-center gap-2">
          <ButtonLink tone="ghost" href={urls.webApp} className="max-sm:hidden">
            Open web app
          </ButtonLink>
          <ButtonLink href={urls.meetings}>
            <span className="sm:hidden">Meet</span>
            <span className="hidden sm:inline">Start a meeting</span>
          </ButtonLink>
          {/* Phones: the same links in a menu (no JavaScript needed). */}
          <details className="group relative md:hidden">
            <summary className="flex size-10 cursor-pointer list-none items-center justify-center rounded-full text-mist hover:bg-white/8 [&::-webkit-details-marker]:hidden" aria-label="Menu">
              <Menu className="size-5 group-open:hidden" aria-hidden />
              <X className="hidden size-5 group-open:block" aria-hidden />
            </summary>
            <nav aria-label="Mobile" className="absolute right-0 top-12 w-56 rounded-card bg-ink-900 p-2 shadow-glow ring-1 ring-white/10">
              {nav.map((n) => (
                <Link key={n.href} href={n.href} className="block rounded-xl px-3 py-2.5 text-sm text-mist hover:bg-white/6 hover:text-white">
                  {n.label}
                </Link>
              ))}
              <a href={urls.webApp} className="block rounded-xl px-3 py-2.5 text-sm text-mist hover:bg-white/6 hover:text-white">Open web app</a>
            </nav>
          </details>
        </div>
      </div>
    </header>
  );
}

export function SiteFooter() {
  const company = content.companyDetails;
  return (
    <footer className="border-t border-white/6 bg-ink-950">
      <div className="mx-auto grid max-w-6xl gap-10 px-5 py-12 md:grid-cols-4">
        <div className="space-y-3">
          <Logo size={30} />
          <p className="text-sm text-muted">Messaging, calls and meetings for people and businesses.</p>
        </div>
        <FooterCol title="Product" links={[["/#features", "Features"], ["/business", "ChitChat Business"], ["/meetings", "Meetings"], ["/download", "Download"], ["/pricing", "Pricing"]]} />
        <FooterCol title="Use it now" links={[[urls.webApp, "ChitChat Web"], [urls.meetings, "ChitChat Meetings"]]} />
        <FooterCol title="Company" links={[["/support", "Support"], ["/privacy", "Privacy Policy"], ["/terms", "Terms and Conditions"]]} />
      </div>
      <div className="mx-auto flex max-w-6xl flex-wrap items-center justify-between gap-3 border-t border-white/6 px-5 py-6 text-xs text-muted">
        <span>© ChitChat</span>
        {isPlaceholder(company) ? <PlaceholderNote label={company.label} /> : <span>{company}</span>}
      </div>
    </footer>
  );
}

function FooterCol({ title, links }: { title: string; links: [string, string][] }) {
  return (
    <div>
      <h3 className="mb-3 text-sm font-semibold text-white">{title}</h3>
      <ul className="space-y-2 text-sm">
        {links.map(([href, label]) => (
          <li key={label}>
            <Link href={href} className="text-muted transition hover:text-white">
              {label}
            </Link>
          </li>
        ))}
      </ul>
    </div>
  );
}
