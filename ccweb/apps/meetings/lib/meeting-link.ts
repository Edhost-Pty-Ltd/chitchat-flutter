/**
 * The meeting id from what someone pasted: the id itself, a
 * meetings-site /meeting/<id> link (Firebase or the old Netlify address), or the app's
 * chitchat://meet/<id> and chitchat.app/meet/<id> links.
 */
export function parseMeetingInput(raw: string): string | null {
  const text = raw.trim();
  if (!text) return null;
  const idPattern = /^[A-Za-z0-9_-]{6,128}$/;
  if (idPattern.test(text)) return text;
  const m = text.match(/(?:\/meeting\/|\/meet\/|chitchat:\/\/meet\/)([A-Za-z0-9_-]{6,128})/);
  return m ? m[1] : null;
}
