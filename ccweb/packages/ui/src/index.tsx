// ─── Shared ChitChat UI ─────────────────────────────────────────────────────
import Image from 'next/image';
import type { AnchorHTMLAttributes, ButtonHTMLAttributes, ReactNode } from 'react';
import { variants, type AppVariant } from '@chitchat/config';

export function cn(...parts: Array<string | false | null | undefined>): string {
  return parts.filter(Boolean).join(' ');
}

export function Logo({ variant = 'messenger', size = 36, withName = true, className }: {
  variant?: AppVariant; size?: number; withName?: boolean; className?: string;
}) {
  const v = variants[variant];
  return (
    <span className={cn('inline-flex items-center gap-2.5', className)}>
      <Image src={v.logo} alt={withName ? '' : v.name} width={size} height={size} className="rounded-[22%] shadow-glow" priority />
      {withName && (
        <span className="font-semibold tracking-tight text-white">
          ChitChat{variant === 'business' && <span className="ml-1 text-accent-300">Business</span>}
        </span>
      )}
    </span>
  );
}

type Tone = 'primary' | 'secondary' | 'ghost' | 'danger';
const tones: Record<Tone, string> = {
  primary: 'bg-accent text-white hover:bg-accent-400 shadow-glow',
  secondary: 'bg-white/8 text-white ring-1 ring-white/12 hover:bg-white/14',
  ghost: 'text-mist hover:bg-white/8 hover:text-white',
  danger: 'bg-danger text-white hover:brightness-110',
};
const base = 'inline-flex items-center justify-center gap-2 rounded-full px-5 py-2.5 text-sm font-medium transition disabled:cursor-not-allowed disabled:opacity-50';

export function Button({ tone = 'primary', className, ...props }: ButtonHTMLAttributes<HTMLButtonElement> & { tone?: Tone }) {
  return <button type="button" className={cn(base, tones[tone], className)} {...props} />;
}

export function ButtonLink({ tone = 'primary', className, ...props }: AnchorHTMLAttributes<HTMLAnchorElement> & { tone?: Tone }) {
  return <a className={cn(base, tones[tone], className)} {...props} />;
}

export function Badge({ children, className }: { children: ReactNode; className?: string }) {
  return (
    <span className={cn('inline-flex items-center gap-1.5 rounded-full bg-accent/15 px-3 py-1 text-xs font-medium text-accent-300 ring-1 ring-accent/30', className)}>
      {children}
    </span>
  );
}

export function Card({ children, className }: { children: ReactNode; className?: string }) {
  return <div className={cn('rounded-card bg-ink-850/80 p-6 ring-1 ring-white/8 backdrop-blur', className)}>{children}</div>;
}

/** Clearly marked owner content that is not available yet. */
export function PlaceholderNote({ label, className }: { label: string; className?: string }) {
  return (
    <span className={cn('inline-flex items-center rounded-md border border-dashed border-warning/60 bg-warning/10 px-2 py-1 text-xs text-warning', className)}>
      {label}
    </span>
  );
}
