// Privacy Policy and Terms of Use, written from how the ChitChat apps and
// backend work today (ccmobile/). Short by design: one line per topic, the
// details folded away. Have them reviewed before treating them as final legal
// text; LEGAL_STATUS shows a "draft" note on the pages until then.
import type { LucideIcon } from "lucide-react";
import {
  Ban, BellRing, Building2, Clock, Contact, Database, Flag, Globe2, HeartHandshake, KeyRound, Laptop, MapPin,
  MessageCircle, Phone, ScanFace, ShieldAlert, ShoppingBag, Trash2, UserCog, Users, Video,
} from "lucide-react";

/** Set to "final" once the owner has approved the wording. */
export const LEGAL_STATUS: "draft" | "final" = "draft";
export const LEGAL_UPDATED = "December 2025";

export interface LegalItem {
  icon: LucideIcon;
  title: string;
  /** The one line most people read. */
  short: string;
  /** For people who open it. */
  details: string[];
}

export const privacyHighlights: { icon: LucideIcon; label: string }[] = [
  { icon: Ban, label: "We never sell your data" },
  { icon: Clock, label: "Messages delete after 72 h" },
  { icon: ScanFace, label: "Face data only proves it's you" },
  { icon: Trash2, label: "Delete your account any time" },
];

export const privacy: LegalItem[] = [
  {
    icon: Phone,
    title: "Your phone number",
    short: "Your account is your number. We text you a code to sign in.",
    details: [
      "We use your number to create your account and send sign-in codes by SMS.",
      "Codes are stored scrambled (hashed) and expire after a few minutes.",
      "Other ChitChat users who have your number can find you.",
    ],
  },
  {
    icon: ScanFace,
    title: "Face check",
    short: "Used only to confirm it's really you when you sign in on a new phone.",
    details: [
      "A liveness check runs on your phone, then our face service compares you with the face you registered.",
      "This stops someone who steals your SMS code (for example in a SIM swap) from taking over your account.",
      "Face data is never used for ads and never shared with other users.",
    ],
  },
  {
    icon: MessageCircle,
    title: "Messages and media",
    short: "Stored only to deliver them, then deleted automatically after 72 hours.",
    details: [
      "Messages, photos, videos, voice notes and files are kept on our servers so they reach the other person.",
      "Messages older than 72 hours, and their media, are deleted every night.",
      "Status updates disappear after 24 hours and stay in your own archive for 30 days.",
    ],
  },
  {
    icon: Contact,
    title: "Contacts",
    short: "Used to show which of your contacts are on ChitChat.",
    details: [
      "Your phone's contact numbers are checked against ChitChat accounts.",
      "If you link a computer, your contact names are copied to it so chats show names.",
    ],
  },
  {
    icon: Video,
    title: "Calls and meetings",
    short: "Live audio and video only. We do not record calls or meetings.",
    details: [
      "Calls and meetings are carried by our media provider, LiveKit, while they happen.",
      "We keep call history (who, when, how long) so it shows in your Calls list.",
      "Meeting guests give only a display name. Meeting chat is visible to people in the meeting.",
    ],
  },
  {
    icon: MapPin,
    title: "Location",
    short: "Only when you choose to share it, and live location only while the app is open.",
    details: [
      "A shared place or live location is visible to the chat you shared it with.",
      "You can stop live location at any time.",
    ],
  },
  {
    icon: Laptop,
    title: "Devices",
    short: "We note the devices you use so we can sign out old ones and send notifications.",
    details: [
      "Signing in on a new phone signs the old one out (one phone, one login).",
      "Linked computers and browsers are listed in your Linked devices, where you can remove them.",
    ],
  },
  {
    icon: Database,
    title: "Where it's stored",
    short: "On Google Firebase, mostly in Johannesburg, South Africa.",
    details: [
      "Our main database and server functions run in Google Cloud's Johannesburg region.",
      "Some background jobs and the online-status service run in Google Cloud in Europe.",
      "Service providers we use: Google Firebase (storage and sign-in), LiveKit (calls), BulkSMS (sign-in codes).",
    ],
  },
  {
    icon: UserCog,
    title: "Your choices",
    short: "Control who sees your last seen, photo and read receipts, or delete your account.",
    details: [
      "Privacy settings: last seen and online, profile photo, about and read receipts.",
      "Block or report anyone from their chat or profile.",
      "Deleting your account removes your profile, statuses, photos and sign-in, and takes you out of all chats.",
      "To ask what we hold about you, use the contact form.",
    ],
  },
];

export const termsHighlights: { icon: LucideIcon; label: string }[] = [
  { icon: ShieldAlert, label: "No scams or fraud" },
  { icon: HeartHandshake, label: "Respect other people" },
  { icon: KeyRound, label: "Keep your account yours" },
  { icon: Flag, label: "Report abuse in the app" },
];

export const terms: LegalItem[] = [
  {
    icon: KeyRound,
    title: "Your account",
    short: "One account per phone number. You are responsible for what happens on it.",
    details: [
      "Keep your phone and SIM safe. Never share your sign-in code with anyone, including people who say they are ChitChat.",
      "Remove linked devices you no longer use.",
    ],
  },
  {
    icon: ShieldAlert,
    title: "No scams",
    short: "Pretending to be someone else, phishing or fraud gets your account blocked.",
    details: [
      "Do not ask people for codes, passwords, banking details or money under false pretences.",
      "Do not impersonate people, businesses or ChitChat.",
    ],
  },
  {
    icon: Users,
    title: "Respect people",
    short: "No harassment, threats, hate or illegal content.",
    details: [
      "No spam or unwanted bulk messages.",
      "Only share content you have the right to share.",
    ],
  },
  {
    icon: Building2,
    title: "Business accounts",
    short: "Businesses must describe products honestly and handle their orders.",
    details: [
      "Send broadcasts only to people who expect to hear from you.",
      "You are responsible for your catalog, prices and agents.",
    ],
  },
  {
    icon: ShoppingBag,
    title: "Orders",
    short: "An order is between the customer and the business.",
    details: ["ChitChat carries the order and its updates in the chat; the business fulfils it."],
  },
  {
    icon: Video,
    title: "Meetings",
    short: "Hosts decide who joins and are responsible for their meetings.",
    details: [
      "Share access codes only with people you want in the meeting.",
      "Hosts can remove people and lock a meeting.",
    ],
  },
  {
    icon: Flag,
    title: "Reports and blocks",
    short: "Reported accounts are reviewed. We may limit or remove accounts that break these rules.",
    details: ["Report from the chat or profile. Block anyone at any time."],
  },
  {
    icon: BellRing,
    title: "Changes",
    short: "If these terms change, we update this page and the date at the top.",
    details: ["Using ChitChat after a change means you accept the updated terms."],
  },
  {
    icon: Globe2,
    title: "The service",
    short: "We work to keep ChitChat running, but cannot promise it is never interrupted.",
    details: ["Features can change as the apps improve."],
  },
];

