import { describe, expect, it } from 'vitest';
import { content, isPlaceholder, meetingUrl } from './index';

describe('config', () => {
  it('builds meeting links on meet.mychitchat.co.za', () => {
    expect(meetingUrl('abc123')).toBe('https://chitchat-meetings--chitchatbusiness-880ce.europe-west4.hosted.app/meeting/abc123');
    expect(meetingUrl('a b', 'http://localhost:3001/')).toBe('http://localhost:3001/meeting/a%20b');
  });
  it('keeps unconfirmed owner content as placeholders', () => {
    for (const v of Object.values(content)) expect(isPlaceholder(v)).toBe(true);
  });
});
