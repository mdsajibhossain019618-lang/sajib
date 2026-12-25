# Bamboo Panda Merge

Premium amethyst / sapphire / ice match-3 game (app #18).
Package: `com.sajib.bamboo_panda_merge`, version 1.0.0+1.

- 8x8 swap match-3 (tap-tap + swipe), cascades with combo score,
  match-4 line blast, match-5 rainbow bomb, moves + timer + target.
- Guaranteed playable board: no initial matches, dead board auto-reshuffles.
- Unlimited levels, colours 4 -> 7, target/moves scale up.
- Power-ups via rewarded TEST ad: Hammer, Rainbow, Shuffle, +5 Moves,
  Second Chance once. Fixed banner, interstitial every 10 levels.
- AdMob Google TEST ads only (swap unit ids in `lib/ads.dart` and the
  app id in `AndroidManifest.xml` for real ads).
- Firebase events tagged `app=bamboo_panda_merge` go to the shared
  `prism_pop_events` collection with an offline queue; FCM token/profile
  stored for the owner dashboard. No dashboard inside the app.
- More Games: exactly 50 logo+name boxes, remote Firestore `more_games`
  list merged over the bundled offline fallback, tap opens Play Store.
- Separate Music / Sound toggles; background-e gele music, sfx ar
  timer pause hoy, resume shudhu toggle on thakle.

Firebase config (`assets/firebase_config.json`) and binaries/APK are
intentionally not committed; the shared temporary config is reused
until this app is registered in the Firebase console.
