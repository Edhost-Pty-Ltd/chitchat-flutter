import { describe, expect, it } from 'vitest';
import { CODE_ALPHABET, LINK_QR_PATTERN, describeBrowser, displayCode, prettyCode, qrPayload, randomHex } from './link';

describe('QR link helpers', () => {
  it('makes a QR payload the phone scanner accepts', () => {
    const id = randomHex(32);
    expect(id).toMatch(/^[0-9a-f]{64}$/);
    expect(LINK_QR_PATTERN.test(qrPayload(id))).toBe(true);
    expect(LINK_QR_PATTERN.test(qrPayload(id.slice(1)))).toBe(false);
  });
  it('makes 10-character codes from the readable alphabet, accepted by createDeviceLink', () => {
    for (let i = 0; i < 200; i++) {
      const code = displayCode();
      expect(code).toHaveLength(10);
      for (const ch of code) expect(CODE_ALPHABET).toContain(ch);
    }
    expect(prettyCode('ABCDE12345')).toBe('ABCDE-12345');
  });
  it('uses every byte value fairly (no modulo bias)', () => {
    expect(256 % CODE_ALPHABET.length).toBe(0);
  });
  it('names the browser', () => {
    expect(describeBrowser('Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0 Safari/537.36').name).toBe('Chrome on macOS');
    expect(describeBrowser('Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0 Safari/537.36 Edg/140.0').name).toBe('Edge on Windows');
    expect(describeBrowser('Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1').name).toBe('Safari on iOS');
  });
});
