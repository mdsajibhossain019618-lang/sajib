# Neon Brick Breaker

Premium black / hot-pink / lime neon arcade game (app #22).
Package: `com.sajib.neon_brick_breaker`, version 1.0.0+1.

- Drag paddle, tap to launch, ball breaks glossy neon bricks;
  multi-hit bricks (up to 4 HP), combo x5 score after break animation,
  3 hearts, timer + brick progress.
- Unlimited levels: rows 4 -> 8, ball speed and brick HP rise (capped).
- Power-ups via rewarded TEST ad: Wide Paddle, Multi Ball, Laser,
  Extra Life, Second Chance once. Fixed banner, interstitial every
  10 levels.
- AdMob Google TEST ads only (swap unit ids in `lib/ads.dart` and the
  app id in `AndroidManifest.xml` for real ads).
- Firebase events tagged `app=neon_brick_breaker` go to the shared
  `prism_pop_events` collection with an offline queue; FCM token/profile
  stored for the owner dashboard. No dashboard inside the app.
- More Games: exactly 50 real logo+name boxes, remote Firestore
  `more_games` list merged over the bundled offline fallback,
  tap opens Play Store.
- Separate Music / Sound toggles; background-e gele music, sfx ar
  timer pause hoy, resume shudhu toggle on thakle.

Firebase config (`assets/firebase_config.json`) and binaries/APK are
intentionally not committed; the shared temporary config is reused
until this app is registered in the Firebase console.
