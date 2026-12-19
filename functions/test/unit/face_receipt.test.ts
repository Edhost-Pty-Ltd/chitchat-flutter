import { describe, expect, it } from 'vitest';
import { verifyFaceReceipt } from '../../src/auth/face.service';
import { isFaceVerified } from '../../src/auth/session_gate';

// Minted with the same code as react-native/face_recognition_feat/accounts/receipts.py
// (json.dumps(sort_keys=True, separators=(",", ":")) + HMAC-SHA256, base64url).
const SECRET = 'test-secret-that-is-at-least-32-bytes-long!!';
const DJANGO_RECEIPT =
  'eyJhdXRoVGltZSI6MTcwMDAwMDAwMCwiZXhwIjoxNzAwMDAwMTMwLCJpYXQiOjE3MDAwMDAwMTAsImp0aSI6IjdkN2MxYzU1LTNjMWUtNGIwYi04ZjVlLTFhMmIzYzRkNWU2ZiIsInB1cnBvc2UiOiJsb2dpbl9mYWNlX3ZlcmlmaWNhdGlvbiIsInN1YiI6InVpZF8xMjMiLCJ2IjoxfQ.q00Utw44a4yWt00Q6fa3hWvxgtF9nmT-221zCB8Sp44';
const NOW = 1_700_000_020;

describe('verifyFaceReceipt', () => {
  it('accepts a receipt signed by the Django face service', () => {
    const p = verifyFaceReceipt(DJANGO_RECEIPT, SECRET, NOW);
    expect(p.sub).toBe('uid_123');
    expect(p.purpose).toBe('login_face_verification');
    expect(p.authTime).toBe(1_700_000_000);
  });
  it('rejects a wrong secret, a tampered payload and an expired receipt', () => {
    expect(() => verifyFaceReceipt(DJANGO_RECEIPT, `${SECRET}x`, NOW)).toThrow(/could not be confirmed/);
    const [body, sig] = DJANGO_RECEIPT.split('.');
    const forged = Buffer.from(Buffer.from(body, 'base64url').toString().replace('uid_123', 'uid_999')).toString('base64url');
    const tampered = `${forged}.${sig}`;
    expect(() => verifyFaceReceipt(tampered, SECRET, NOW)).toThrow(/could not be confirmed/);
    expect(() => verifyFaceReceipt(DJANGO_RECEIPT, SECRET, 1_700_000_131)).toThrow(/could not be confirmed/);
    expect(() => verifyFaceReceipt('nonsense', SECRET, NOW)).toThrow(/could not be confirmed/);
  });
  it('refuses to run without a 32-byte secret', () => {
    expect(() => verifyFaceReceipt(DJANGO_RECEIPT, 'short', NOW)).toThrow(/not configured/);
  });
});

describe('isFaceVerified', () => {
  it('matches the sign-in auth_time against faceSessions', () => {
    expect(isFaceVerified({ auth_time: 10, faceSessions: [5, 10] })).toBe(true);
    expect(isFaceVerified({ auth_time: 11, faceSessions: [5, 10] })).toBe(false);
    expect(isFaceVerified({ auth_time: 11 })).toBe(false);
    expect(isFaceVerified({ auth_time: 11, faceOk: true })).toBe(true);
  });
});
