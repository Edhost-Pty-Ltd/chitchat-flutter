import { describe, expect, it } from 'vitest';
import { parseMeetingInput } from './meeting-link';

describe('parseMeetingInput', () => {
  it('accepts ids and every kind of meeting link', () => {
    expect(parseMeetingInput('AbC123xyz')).toBe('AbC123xyz');
    expect(parseMeetingInput(' https://chitchat-meetings.netlify.app/meeting/AbC123xyz ')).toBe('AbC123xyz');
    expect(parseMeetingInput('https://chitchat-meetings.netlify.app/meeting/AbC123xyz?x=1')).toBe('AbC123xyz');
    expect(parseMeetingInput('chitchat://meet/AbC123xyz')).toBe('AbC123xyz');
    expect(parseMeetingInput('https://chitchat.app/meet/AbC123xyz')).toBe('AbC123xyz');
  });
  it('rejects anything else', () => {
    expect(parseMeetingInput('')).toBeNull();
    expect(parseMeetingInput('hello world')).toBeNull();
    expect(parseMeetingInput('https://example.com/other/AbC123xyz')).toBeNull();
  });
});
