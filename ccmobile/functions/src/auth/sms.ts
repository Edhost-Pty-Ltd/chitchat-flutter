// ─── SMS delivery ────────────────────────────────────────────────────────────
// BulkSMS in production (bulksms.com, billed per message in credits). The provider is chosen with the
// SMS_PROVIDER parameter; credentials are Secret Manager secrets. `console`
// prints the code to the function log; outside the emulator it needs
// ALLOW_CONSOLE_OTP=true as well, so codes never land in the logs by accident.
import { HttpsError } from 'firebase-functions/v2/https';
import {
  BULKSMS_TOKEN_ID,
  BULKSMS_TOKEN_SECRET,
  BULKSMS_SENDER_ID,
  SMS_PROVIDER,
  ALLOW_CONSOLE_OTP,
  isEmulator,
} from '../config/environment';
import { log, maskPhone } from '../utils/logger';

export interface SmsProvider {
  readonly name: string;
  send(to: string, body: string): Promise<void>;
}

/** BulkSMS (bulksms.com), widely used for South African numbers. */
class BulkSmsProvider implements SmsProvider {
  readonly name = 'bulksms';
  async send(to: string, body: string): Promise<void> {
    const id = BULKSMS_TOKEN_ID.value();
    const secret = BULKSMS_TOKEN_SECRET.value();
    if (!id || !secret) throw new Error('BulkSMS credentials are not configured');
    // Without a sender, BulkSMS no longer routes to South African numbers:
    // the API answers 201 and the message then fails as NOT_SENT (every OTP
    // from 15 Dec 2026). The shared two-way number ("REPLIABLE", shows as
    // 2781160020088009) delivers. A custom sender ID needs BulkSMS approval
    // first (none is approved on this account); set BULKSMS_SENDER_ID to it
    // once it is.
    const configured = BULKSMS_SENDER_ID.value().trim();
    const senderId = configured && configured.toLowerCase() !== 'none' ? configured : '';
    const payload: Record<string, unknown> = {
      to,
      body,
      encoding: 'TEXT',
      from: senderId || { type: 'REPLIABLE' },
    };
    log.info('BulkSMS sending', { from: senderId || 'shared number', to: maskPhone(to) });
    const res = await fetch('https://api.bulksms.com/v1/messages', {
      method: 'POST',
      headers: {
        Authorization: `Basic ${Buffer.from(`${id}:${secret}`).toString('base64')}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify(payload),
      signal: AbortSignal.timeout(10_000),
    });
    if (!res.ok) {
      const text = await res.text().catch(() => '');
      throw new Error(`BulkSMS responded ${res.status}: ${text.slice(0, 300)}`);
    }
  }
}

/**
 * Writes the code to the function log instead of sending an SMS. Always on
 * in the emulator. In a real project only while ALLOW_CONSOLE_OTP=true
 * (temporary testing before BulkSMS is set up); the code then shows in
 * Google Cloud Logging, visible to project members only.
 */
class ConsoleProvider implements SmsProvider {
  readonly name = 'console';
  async send(to: string, body: string): Promise<void> {
    if (!isEmulator() && !ALLOW_CONSOLE_OTP.value()) {
      throw new Error('The console SMS provider is off outside the emulator (ALLOW_CONSOLE_OTP=false)');
    }
    if (isEmulator()) log.info(`[console-sms] to ${maskPhone(to)}: ${body}`);
    else log.warn(`[console-sms] TESTING ONLY - codes are not sent by SMS. to ${maskPhone(to)}: ${body}`);
  }
}

export function smsProvider(): SmsProvider {
  const name = SMS_PROVIDER.value();
  switch (name) {
    case 'bulksms':
      return new BulkSmsProvider();
    case 'console':
      return new ConsoleProvider();
    default:
      throw new HttpsError('failed-precondition', `Unknown SMS_PROVIDER "${name}"`);
  }
}

export function otpMessage(code: string, appName: string): string {
  // The "@domain #code" suffix lets Android's SMS Retriever / iOS autofill pick it up.
  // BulkSMS's South African routes drop texts containing "code" (every OTP
  // failed as NOT_SENT with the old "verification code" wording). This exact
  // wording was tested and delivers; check delivery before changing it.
  return `Your ${appName} PIN is ${code}. Valid for 5 minutes.`;
}
