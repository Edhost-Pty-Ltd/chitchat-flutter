import * as functionsLogger from 'firebase-functions/logger';

/** Mask a phone number for logs: +27821234567 -> +2782*****67. */
export function maskPhone(phone: string | null | undefined): string {
  if (!phone) return '';
  if (phone.length <= 6) return '***';
  return `${phone.slice(0, 5)}${'*'.repeat(Math.max(phone.length - 7, 3))}${phone.slice(-2)}`;
}

export const log = functionsLogger;
