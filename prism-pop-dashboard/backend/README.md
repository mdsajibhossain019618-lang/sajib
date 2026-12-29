# Dashboard backend
## more_games 403 fix (2026-12-28)
- `firestore.rules`: `more_games` public read (games' More Games page),
  write only verified owner `mdsajibhossain01916@gmail.com`.
  `prism_pop_events` read/create stays open for game events.
- Dashboard v2.3.1: Add/update page-e owner Firebase password dile
  Firebase Auth sign-in kore Bearer token diye direct `more_games`-e
  lekhe. Password save hoy na.
- Owner-ke ekbar korte hobe (Firebase Console, owner login):
  1. Authentication > Sign-in method > Email/Password enable.
  2. Authentication > Users > Add user: owner Gmail + password,
     email verified thakte hobe.
  3. Rules deploy: `cd backend && firebase login && firebase deploy --only firestore:rules --project bangla-golpo-studio`
     (Blaze lage na rules-er jonno.)
- Test: deploy-er por unauthenticated GET more_games = 200,
  dashboard theke password diye save = "More Games-e save hoyeche".

## Notification push
- Queue: dashboard writes `prism_pop_events` type=notification_queue.
- Sender: `functions/index.js` Cloud Function (Blaze + owner login):
  `cd backend && firebase deploy --only functions,firestore:rules`
- No admin secret is in the dashboard APK.

## Remote Config (2026-12-28, dashboard v2.3.2)
- Dashboard Remote Config tab: load/save connected via Firebase.
  Value is stored on `more_games/{packageId}.interstitialEvery`
  (public read, verified-owner write — rules already live) and
  mirrored to `remote_config/{tag}`.
- Deploy updated rules once (owner login) so the dedicated
  `remote_config` collection also works:
  `cd backend && firebase deploy --only firestore:rules --project bangla-golpo-studio`
- Games should read `remote_config/{tag}` first, else
  `more_games/{packageId}.interstitialEvery`, else default 10.
