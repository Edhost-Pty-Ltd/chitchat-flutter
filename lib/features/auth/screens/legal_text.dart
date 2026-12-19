// Ported verbatim from react-native/src/config/legalText.ts (TERMS_SECTIONS).
// {APP} becomes the app name. Review section 3 before release: face
// verification is not yet available in the Flutter app.

List<(String, String)> termsSections(String app) => [
      ("1. Using $app", "By tapping \"Agree and continue\" you accept these terms. You must be old enough to enter a binding agreement where you live and you must use $app lawfully. Your account is for you only: keep your phone number, verification codes and face verification private."),
      ("2. Your account and number", "Your account is tied to your phone number. A number can be signed in on one device at a time: when you sign in on another device or in the other ChitChat app, the earlier sign-in is ended. You are responsible for activity on your account."),
      ("3. Identity verification", "To protect people from impersonation and abuse we verify that the person signing in is the account owner, using your phone number and a live face check. If an account is reported, we may ask for verification again before it can be used."),
      ("4. Messages, calls and content", "You own what you send, and you are responsible for it. Do not send unlawful, harmful, harassing, deceptive or infringing content, and do not use $app for spam or scams. Calls and media are delivered through our servers and directly between devices. We may remove content or suspend accounts that break these rules."),
      ("5. Privacy", "We collect the information needed to run $app: your phone number, name, photo, contacts you choose to sync, messages and call records, and device information. How we use it is explained in our Privacy Policy."),
      ("6. Blocking and reporting", "You can block or report anyone from their contact info. Reported accounts may be restricted while we review them."),
      ("7. Availability and changes", "$app is provided as available. We may change or stop features and we may update these terms; if the changes are important we will ask you to agree again."),
      ("8. Ending your use", "You can stop using $app and delete your account at any time from Settings. We may suspend or end accounts that break these terms or the law."),
      ("9. Liability", "To the extent the law allows, $app is not liable for indirect or consequential losses, or for content sent by other people. Nothing here limits rights you have by law."),
      ("10. Contact", "Questions about these terms: use Help & Support in Settings."),
    ];
