# Bubble Tea Sort

Premium peach-cream cafe pour-sort puzzle (app #36).
Package: `com.sajib.bubble_tea_sort`, version 1.0.0+1.

- Tap a cup, tap another: the top flavour pours into an empty cup or
  onto the same flavour. Fill a cup with 4 layers of one flavour to
  seal it; seal every flavour to win.
- 90 bundled levels, each BFS solver-verified solvable before shipping
  (3 flavours -> 6 flavours); levels past 90 recycle with a flavour
  rotation, so play is unlimited. Level select with stars + locks.
- Move limit per level, Undo, score, coins, best score.
- Power-ups via rewarded TEST ad: Hint (solver pour), Extra Cup,
  Second Chance (+15 moves). Fixed reserved banner (no tap block),
  interstitial every 10 levels.
- AdMob Google TEST ads only (swap unit ids in `lib/ads.dart` and the
  app id in `AndroidManifest.xml` for real ads).
- Firebase events tagged `app=bubble_tea_sort` go to the shared
  `prism_pop_events` collection with an offline queue; FCM token/profile
  stored for the owner dashboard. No dashboard inside the app.
- More Games: exactly 50 logo+name boxes, remote Firestore `more_games`
  list merged over the bundled offline fallback, tap opens Play Store.
- Separate Music / Sound toggles; background-e gele music ar sfx
  bondho hoy, resume shudhu toggle on thakle.
- Original synthesized cafe music + pour/pop/win sounds in
  `assets/audio/` (no licensed audio).

Firebase config (`assets/firebase_config.json`) and binaries/APK are
intentionally not committed; the shared temporary config is reused
until this app is registered in the Firebase console.
