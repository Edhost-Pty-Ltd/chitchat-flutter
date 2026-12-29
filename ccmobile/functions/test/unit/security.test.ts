import { describe, expect, it } from 'vitest';
import { FREE_ATTEMPTS, PIN_PATTERN, hashPin, lockoutSeconds, maskEmail, verifyPinHash } from '../../src/security/pin';
import { MASS_RECIPIENTS, MASS_WINDOW_MS, advanceBurst, messageHash, normaliseForHash } from '../../src/security/scam';
import { mayStartChat, parseMessagePolicy } from '../../src/chats/message_privacy';
import { placeFromHeaders } from '../../src/security/events';

describe('two-step PIN hashing', () => {
  it('verifies the right PIN and refuses a wrong one', () => {
    const stored = hashPin('123456', 'pepper');
    expect(verifyPinHash('123456', 'pepper', stored)).toBe(true);
    expect(verifyPinHash('123457', 'pepper', stored)).toBe(false);
  });
  it('uses a new salt each time and depends on the pepper', () => {
    const a = hashPin('123456', 'pepper');
    const b = hashPin('123456', 'pepper');
    expect(a.salt).not.toBe(b.salt);
    expect(a.hash).not.toBe(b.hash);
    expect(verifyPinHash('123456', 'other pepper', a)).toBe(false);
  });
  it('accepts exactly six digits', () => {
    expect(PIN_PATTERN.test('012345')).toBe(true);
    for (const bad of ['12345', '1234567', 'abcdef', '12 456', '']) expect(PIN_PATTERN.test(bad)).toBe(false);
  });
});

describe('PIN lockout', () => {
  it('is free for the first five wrong tries, then 5 min doubling, capped at 24 h', () => {
    for (let i = 1; i < FREE_ATTEMPTS; i++) expect(lockoutSeconds(i)).toBe(0);
    expect(lockoutSeconds(5)).toBe(300);
    expect(lockoutSeconds(6)).toBe(600);
    expect(lockoutSeconds(7)).toBe(1200);
    expect(lockoutSeconds(40)).toBe(24 * 3600);
  });
  it('masks the recovery email', () => {
    expect(maskEmail('thandi@example.com')).toBe('t***@example.com');
  });
});

describe('who can message me', () => {
  it('Everyone and unknown values accept; Nobody refuses; Contacts needs a contact', () => {
    expect(parseMessagePolicy(undefined)).toBe('Everyone');
    expect(parseMessagePolicy('junk')).toBe('Everyone');
    expect(mayStartChat('Everyone', false)).toBe(true);
    expect(mayStartChat('Nobody', true)).toBe(false);
    expect(mayStartChat('Contacts', false)).toBe(false);
    expect(mayStartChat('Contacts', true)).toBe(true);
  });
});

describe('repeated scam message detection', () => {
  it('treats small edits of the same text as the same message', () => {
    const a = messageHash('Send R500 to account 12345678 NOW!!! Win a prize');
    const b = messageHash('send r500 to account 12345678 now   win a prize');
    expect(a).not.toBeNull();
    expect(a).toBe(b);
    expect(normaliseForHash('Hi,   THERE')).toBe('hi there');
  });
  it('ignores short texts', () => {
    expect(messageHash('ok thanks')).toBeNull();
  });
  it('flags only after more than the allowed number of different chats in the window', () => {
    let s = advanceBurst(undefined, 'c0', 'c0/m', 0);
    for (let i = 1; i < MASS_RECIPIENTS; i++) s = advanceBurst(s, `c${i}`, `c${i}/m`, i);
    expect(s.chats).toHaveLength(MASS_RECIPIENTS);
    expect(s.flagged).toBe(false);
    s = advanceBurst(s, 'extra', 'extra/m', 100);
    expect(s.flagged).toBe(true);
  });
  it('does not count the same chat twice, and starts over after the window', () => {
    let s = advanceBurst(undefined, 'a', 'a/1', 0);
    s = advanceBurst(s, 'a', 'a/2', 1);
    expect(s.chats).toEqual(['a']);
    s = advanceBurst(s, 'b', 'b/1', MASS_WINDOW_MS + 5);
    expect(s.chats).toEqual(['b']);
  });
});

describe('sign-in place', () => {
  it('uses the city and country headers when present', () => {
    expect(placeFromHeaders({ 'x-appengine-city': 'Johannesburg', 'x-appengine-country': 'ZA' })).toBe('Johannesburg, ZA');
    expect(placeFromHeaders({})).toBeNull();
    expect(placeFromHeaders(undefined)).toBeNull();
  });
});
