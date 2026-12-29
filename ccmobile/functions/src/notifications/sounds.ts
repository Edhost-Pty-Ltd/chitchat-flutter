/**
 * Notification sounds a user can pick (Settings > Notifications > Sounds).
 * The files are bundled in the apps as cc_<id>.wav (Android res/raw, iOS
 * bundle); keep in step with lib/features/personalisation/domain/notification_sound.dart.
 */
export const MESSAGE_SOUNDS = ['chime', 'pop', 'bell', 'droplet', 'glass', 'spark'] as const;

export interface SoundPrefs {
  messageSound?: unknown;
  groupSound?: unknown;
  chatSounds?: unknown;
}

function valid(id: unknown): string | undefined {
  return typeof id === 'string' && (MESSAGE_SOUNDS as readonly string[]).includes(id) ? id : undefined;
}

/** The sound id for a chat: its own, else the group / message default. Unknown ids are ignored. */
export function soundFor(n: SoundPrefs, chatId: string, isGroup: boolean): string | undefined {
  const per = n.chatSounds && typeof n.chatSounds === 'object' ? (n.chatSounds as Record<string, unknown>)[chatId] : undefined;
  return valid(per) ?? valid(isGroup ? n.groupSound : n.messageSound);
}

/** APNs `sound` value for a sound id. */
export function apnsSound(id: string | undefined): string {
  return id ? `cc_${id}.wav` : 'default';
}
