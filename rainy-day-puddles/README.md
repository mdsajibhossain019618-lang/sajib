# Rainy Day Puddles

Premium rainy-day ripple-splash puzzle (app #38).
Package: `com.sajib.rainy_day_puddles`, version 1.0.0+1.

- Tap a puddle to add a ripple ring; at 4 rings it splashes empty and
  sends a ring to each neighbour, chaining across the board. Reach the
  splash target before taps run out.
- Unlimited deterministic levels (4x4 -> 5x5 -> 6x6); the splash target
  is set from a greedy simulation, so every level is winnable. Level
  select with stars + locks, Undo, score, coins, best score, idle hint
  glow after 5s.
- Ring count is drawn as ripples + number (colour-blind friendly).
- Separate Music/Sound toggles; backgrounding stops music and SFX.
- Power-ups via rewarded TEST ad: Hint, +3 Taps, Second Chance.
  Fixed reserved banner (no tap block), interstitial every 10 levels.
- AdMob Google TEST ads only (swap unit ids in `lib/ads.dart` and the
  app id in `AndroidManifest.xml` for real ads).
- Launch crash safety: the game UI starts first; Firebase, AdMob,
  push and audio init afterwards, each guarded with graceful fallback.
- Firebase events tagged `app=rainy_day_puddles` in the shared
  `prism_pop_events` collection (offline queue), FCM token/profile.
- More Games page: 50 games with real logo + name, remote Firestore
  `more_games` list with bundled offline fallback, Play Store links.
- No dashboard inside the app. Original synthesized rain music + splash
  sounds in `assets/audio/` (no licensed audio).

Firebase config (`assets/firebase_config.json`) and binaries/APK are
intentionally not committed; the shared temporary config is reused
until this app is registered in the Firebase console.
