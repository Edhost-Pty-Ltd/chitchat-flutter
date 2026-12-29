import { describe, expect, it } from 'vitest';
import { isOutsideWorkingHours, toMinutes } from '../../src/business/business.service';
import { openedByAllOthers, previewBody } from '../../src/messages/messages.service';

describe('toMinutes', () => {
  it('parses 12-hour and 24-hour times', () => {
    expect(toMinutes('9:00 AM')).toBe(540);
    expect(toMinutes('12:00 AM')).toBe(0);
    expect(toMinutes('12:30 PM')).toBe(750);
    expect(toMinutes('5:15 PM')).toBe(1035);
    expect(toMinutes('17:15')).toBe(1035);
    expect(toMinutes('nonsense')).toBeNull();
  });
});

describe('isOutsideWorkingHours (RN auto-responder rules)', () => {
  const schedule = {
    Monday: { open: '9:00 AM', close: '5:00 PM' },
    Tuesday: { open: '9:00 AM', close: '5:00 PM' },
    Sunday: { open: 'Closed', close: 'Closed' },
  };
  // 2026-12-14 is a Monday.
  it('is inside hours on Monday 10:00 in Johannesburg', () => {
    expect(isOutsideWorkingHours(schedule, 'Africa/Johannesburg', new Date('2026-12-14T08:00:00Z'))).toBe(false);
  });
  it('is outside after closing', () => {
    expect(isOutsideWorkingHours(schedule, 'Africa/Johannesburg', new Date('2026-12-14T15:30:00Z'))).toBe(true);
  });
  it('treats closed days and missing days as outside', () => {
    expect(isOutsideWorkingHours(schedule, 'Africa/Johannesburg', new Date('2026-12-13T10:00:00Z'))).toBe(true);
    expect(isOutsideWorkingHours(schedule, 'Africa/Johannesburg', new Date('2026-12-16T10:00:00Z'))).toBe(true);
  });
  it('treats no schedule as always outside', () => {
    expect(isOutsideWorkingHours(null)).toBe(true);
    expect(isOutsideWorkingHours({})).toBe(true);
  });
});

describe('previewBody', () => {
  it('matches the RN labels', () => {
    expect(previewBody({ senderId: 'a', type: 'image' })).toBe('📷 Photo');
    expect(previewBody({ senderId: 'a', type: 'voice' })).toBe('🎤 Voice message');
    expect(previewBody({ senderId: 'a', type: 'file', media: { fileName: 'cv.pdf' } })).toBe('📎 cv.pdf');
    expect(previewBody({ senderId: 'a', type: 'sticker' })).toBe('Sticker');
    expect(previewBody({ senderId: 'a', type: 'text', text: 'hi' })).toBe('hi');
    expect(previewBody({ senderId: 'a', type: 'text', text: 'hi', deletedForEveryone: true })).toBe('This message was deleted');
  });
});

describe('view once media', () => {
  it('previews say view once', () => {
    expect(previewBody({ senderId: 'a', type: 'image', viewOnce: true })).toBe('📷 View once photo');
    expect(previewBody({ senderId: 'a', type: 'video', viewOnce: true })).toBe('🎥 View once video');
  });
  it('is opened by all only when every other member has opened it', () => {
    expect(openedByAllOthers(['a', 'b'], 'a', { b: 1 })).toBe(true);
    expect(openedByAllOthers(['a', 'b'], 'a', {})).toBe(false);
    expect(openedByAllOthers(['a', 'b', 'c'], 'a', { b: 1 })).toBe(false);
    expect(openedByAllOthers(['a'], 'a', { a: 1 })).toBe(false);
  });
});
