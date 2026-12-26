# Rose Garden Pairs

Premium rose-garden memory pairs game (app #43).
Package: `com.sajib.rose_garden_pairs`, version 1.0.0+1.

- Cards preview face-up, then flip two at a time to match rose
  pairs. Combo matches score more. Match all pairs before moves
  run out to win stars and coins.
- Unlimited levels: board grows 4 -> 12 pairs, preview shrinks,
  move allowance tightens; perfect memory always finishes well
  inside the limit, so every level is winnable (unit-tested).
- Splash -> home -> how-to -> level map (stars + locks) -> game ->
  win/lose/pause popups, idle hint glow after 6s.
- Power-ups via rewarded TEST ad: Peek, Hint, +5 Moves, Second
  Chance. Fixed reserved banner (no tap block), interstitial
  every 10 levels.
- AdMob Google TEST ads only (swap unit ids in `lib/ads.dart` and
  the app id in `AndroidManifest.xml` for real ads).
- Launch crash safety: MainActivity package matches the manifest
  (`com.sajib.rose_garden_pairs`); game UI opens first, Firebase/AdMob/
  push/audio init guarded in background.
- Firebase events tagged `app=rose_garden_pairs` in the shared
  `prism_pop_events` collection (dashboard), FCM token saved.
  Shared temporary Firebase config; register own app in Firebase
  Console before release.
- More Games page: 50 games, real logos + names, Play Store
  links, remote Firestore `more_games` list + offline fallback.
- Separate Music/Sound toggles; backgrounding stops all audio.
  No dashboard inside the app.
