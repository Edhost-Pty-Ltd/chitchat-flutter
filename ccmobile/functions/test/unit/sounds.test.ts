import { describe, expect, it } from 'vitest';
import { apnsSound, soundFor } from '../../src/notifications/sounds';

describe('soundFor', () => {
  it('prefers the chat sound, then group / message defaults', () => {
    const n = { messageSound: 'pop', groupSound: 'bell', chatSounds: { c1: 'glass' } };
    expect(soundFor(n, 'c1', false)).toBe('glass');
    expect(soundFor(n, 'c2', false)).toBe('pop');
    expect(soundFor(n, 'c2', true)).toBe('bell');
  });

  it('ignores ids that are not bundled sounds', () => {
    expect(soundFor({ messageSound: '../../etc', chatSounds: { c1: 42 } }, 'c1', false)).toBeUndefined();
    expect(soundFor({ messageSound: 'ring_classic' }, 'c1', false)).toBeUndefined();
    expect(soundFor({}, 'c1', true)).toBeUndefined();
  });

  it('maps ids to APNs file names', () => {
    expect(apnsSound('chime')).toBe('cc_chime.wav');
    expect(apnsSound(undefined)).toBe('default');
  });
});
