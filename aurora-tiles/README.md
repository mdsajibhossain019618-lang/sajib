# Aurora Tiles

Premium Japanese conveyor-belt sushi serving game (app #40).
Package: `com.sajib.aurora_tiles`, version 1.0.0+1.

- Two belts carry sushi plates in opposite directions. Tap the
  plates the customer ordered to serve them; wrong plates cost a
  heart. Serve the goal number of orders to win stars and coins.
- Unlimited levels: more orders, more sushi kinds (3 -> 8), faster
  belt. Spawn logic guarantees needed plates keep arriving
  (unit-tested), so every level is winnable.
- Splash -> home -> how-to -> level map (stars + locks) -> game ->
  win/lose/pause popups, idle hint glow after 5s, combo score.
- Power-ups via rewarded TEST ad: Slow Belt, +Heart, Second
  Chance. Fixed reserved banner (no tap block), interstitial
  every 10 levels.
- AdMob Google TEST ads only (swap unit ids in `lib/ads.dart` and
  the app id in `AndroidManifest.xml` for real ads).
- Launch crash safety: MainActivity package matches the manifest
  (`com.sajib.aurora_tiles`); game UI opens first, Firebase/AdMob/
  push/audio init guarded in background.
- Firebase events tagged `app=aurora_tiles` in the shared
  `prism_pop_events` collection (dashboard), FCM token saved.
  Shared temporary Firebase config; register own app in Firebase
  Console before release.
- More Games page: 50 games, real logos + names, Play Store
  links, remote Firestore `more_games` list + offline fallback.
- Separate Music/Sound toggles; backgrounding stops all audio
  and pauses the belt. No dashboard inside the app.
