// Pure helpers for browser QR sign-in, kept in step with the Flutter app
// (ccmobile/lib/features/devices/data/linked_devices_repository.dart) so the
// phone's scanner accepts the code.

/** RN CODE_ALPHABET: no I, L, O or U. */
export const CODE_ALPHABET = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';
/** The phone's scanner pattern (linkQrPattern). */
export const LINK_QR_PATTERN = /^chitchat:\/\/link\/([0-9a-f]{64})$/i;
/** functions LINK_TOKEN_TTL_MS. */
export const LINK_TTL_MS = 10 * 60 * 1000;

type RandomBytes = (n: number) => Uint8Array;
const defaultRandom: RandomBytes = (n) => crypto.getRandomValues(new Uint8Array(n));

export function randomHex(bytes: number, random: RandomBytes = defaultRandom): string {
  return Array.from(random(bytes), (b) => b.toString(16).padStart(2, '0')).join('');
}

/** Uniform over the alphabet (rejection sampling, 32 divides 256 so none is rejected). */
export function displayCode(length = 10, random: RandomBytes = defaultRandom): string {
  return Array.from(random(length), (b) => CODE_ALPHABET[b % CODE_ALPHABET.length]).join('');
}

export function qrPayload(requestId: string): string {
  return `chitchat://link/${requestId}`;
}

export function prettyCode(code: string): string {
  return `${code.slice(0, 5)}-${code.slice(5)}`;
}

/** "Chrome on macOS" for the phone's linked devices list. */
export function describeBrowser(ua: string): { name: string; os: string } {
  const browser = /Edg\//.test(ua) ? 'Edge'
    : /OPR\//.test(ua) ? 'Opera'
    : /Firefox\//.test(ua) ? 'Firefox'
    : /Chrome\//.test(ua) ? 'Chrome'
    : /Safari\//.test(ua) ? 'Safari'
    : 'Browser';
  const os = /Windows/.test(ua) ? 'Windows'
    : /iPhone|iPad/.test(ua) ? 'iOS'
    : /Mac OS X|Macintosh/.test(ua) ? 'macOS'
    : /Android/.test(ua) ? 'Android'
    : /Linux/.test(ua) ? 'Linux'
    : 'Web';
  return { name: `${browser} on ${os}`, os };
}
