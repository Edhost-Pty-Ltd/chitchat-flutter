// ─── ChitChat web: brand, domains and content placeholders ──────────────────
// One source for both Next.js apps. Values marked PLACEHOLDER are not
// confirmed by the owner yet: the UI shows them as "coming soon" and never
// presents them as real.

export const brand = {
  name: 'ChitChat',
  /** Same as the Flutter apps (ccmobile/lib/app/brand_config.dart). */
  colors: { primary: '#0A2463', accent: '#3E92CC' },
} as const;

export type AppVariant = 'messenger' | 'business';

export const variants: Record<AppVariant, { name: string; logo: string; short: string }> = {
  messenger: { name: 'ChitChat', short: 'Messenger', logo: '/brand/chitchat-logo.png' },
  business: { name: 'ChitChat Business', short: 'Business', logo: '/brand/chitchat-business-logo.png' },
};

/** Public URLs. Override per environment (preview deployments, local dev). */
export const urls = {
  website: process.env.NEXT_PUBLIC_WEBSITE_URL ?? 'https://mychitchat.co.za',
  meetings: process.env.NEXT_PUBLIC_MEETINGS_URL ?? 'https://meet.mychitchat.co.za',
  /** Existing Flutter Web app (not rebuilt here). */
  webApp: process.env.NEXT_PUBLIC_WEB_APP_URL ?? 'https://web.mychitchat.co.za',
} as const;

export function meetingUrl(meetingId: string, base: string = urls.meetings): string {
  return `${base.replace(/\/$/, '')}/meeting/${encodeURIComponent(meetingId)}`;
}

/** A placeholder value: shown as unavailable until the owner supplies it. */
export interface Placeholder {
  readonly placeholder: true;
  readonly label: string;
}
const placeholder = (label: string): Placeholder => ({ placeholder: true, label });
export function isPlaceholder(v: unknown): v is Placeholder {
  return typeof v === 'object' && v !== null && (v as Placeholder).placeholder === true;
}

/**
 * Owner-supplied content. Replace a placeholder with the real string (URL,
 * email, text) once it is confirmed.
 */
export const content: {
  appStoreUrl: string | Placeholder;
  playStoreUrl: string | Placeholder;
  supportEmail: string | Placeholder;
  companyDetails: string | Placeholder;
  pricing: string | Placeholder;
  privacyPolicy: string | Placeholder;
  terms: string | Placeholder;
} = {
  appStoreUrl: placeholder('Apple App Store link (PLACEHOLDER)'),
  playStoreUrl: placeholder('Google Play link (PLACEHOLDER)'),
  supportEmail: placeholder('Support email (PLACEHOLDER)'),
  companyDetails: placeholder('Company details (PLACEHOLDER)'),
  pricing: placeholder('Pricing and plans (PLACEHOLDER)'),
  privacyPolicy: placeholder('Privacy Policy (PLACEHOLDER – awaiting approved text)'),
  terms: placeholder('Terms and Conditions (PLACEHOLDER – awaiting approved text)'),
};
