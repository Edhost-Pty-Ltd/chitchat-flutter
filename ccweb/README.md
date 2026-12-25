# ChitChat web

npm workspaces monorepo for the ChitChat websites. The Flutter apps and the
Firebase backend live in `../ccmobile`.

| App | Domain | Path |
| --- | --- | --- |
| Marketing site | mychitchat.co.za (www redirects to it) | `apps/website` |
| Meetings | meet.mychitchat.co.za | `apps/meetings` |
| ChitChat Web (Flutter, not in this repo) | web.mychitchat.co.za | `../ccmobile` |

Shared packages (TypeScript source, compiled by each Next.js app):

- `packages/config`: brand, domains, and owner content. Unconfirmed content is a labelled placeholder.
- `packages/ui`: design tokens (`theme.css`) and shared components.
- `packages/firebase`: Firebase client for the same project, the `chitchat-za` Firestore database, and region `africa-south1`.
- `packages/auth`: browser QR sign-in (linked device) and guest sessions.
- `packages/meetings`: meeting callables, live Firestore reads and helpers.

## Commands

```sh
npm install
npm run dev:website     # http://localhost:3000
npm run dev:meetings    # http://localhost:3001 (needs apps/meetings/.env.local)
npm run build           # both apps
npm run lint
npm run typecheck
npm test                # vitest unit tests
```

The backend tests are in `../ccmobile/functions`. Run them with `npm run test:emulator`, which needs JDK 25+ (`brew install openjdk`).

## Environment

- `apps/meetings/.env.example` lists the public Firebase web config. Copy it to `.env.local` for local dev. The same values are already in `apps/meetings/netlify.toml` for Netlify builds.
- The website needs no secrets.
- LiveKit and Firebase Admin credentials are not needed by either app. LiveKit tokens come from the `joinMeetingRoom` Cloud Function, which already holds the LiveKit secrets.

## How meeting access works

Backend code: `../ccmobile/functions/src/meetings/meetings.service.ts`. Rules: `../ccmobile/firestore.rules`.

- **Invited ChitChat users** sign in by QR. The browser shows `chitchat://link/<id>` and the phone approves it with Settings → Linked devices. The browser gets a one-time sign-in token, and invited users go straight in.
- **Everyone else** joins as a guest with an anonymous session. Guests need guest access turned on, the access code and an unlocked meeting. They then wait until a host admits them. The meeting id alone never lets anyone in.
- **Hosts** can admit, deny and remove participants, lock the meeting, turn guest access on or off, and issue a new access code. The organizer can choose other hosts and can end or cancel the meeting.

## Deploying

1. **Firebase**, from `../ccmobile`:
   `firebase deploy --only functions,firestore:rules,firestore:indexes --project chitchatbusiness-880ce`
2. **Firebase Console**:
   - Under Authentication → Settings → Authorized domains, add `meet.mychitchat.co.za`.
   - If the web API key has HTTP referrer restrictions, allow `https://meet.mychitchat.co.za/*`.
3. **Netlify**: create two sites from this repo. Each app has its own `netlify.toml` with the build command, publish directory and env vars.

   | Site | Base directory | Package directory | Domain |
   | --- | --- | --- | --- |
   | Website | `ccweb` | `ccweb/apps/website` | `mychitchat.co.za`, alias `www.mychitchat.co.za` |
   | Meetings | `ccweb` | `ccweb/apps/meetings` | `meet.mychitchat.co.za` |

   The package directory can only be set in the Netlify UI, under Project configuration → Build settings.
4. **DNS**: add the records Netlify shows for each domain. Leave `web.mychitchat.co.za` pointing at the Flutter Web hosting.

## Placeholders to replace

These are in `packages/config/src/index.ts` (`content`): App Store URL, Google Play URL, support email, company details, pricing, Privacy Policy and Terms. Each one shows a "PLACEHOLDER" label on the site until you set a real value.
