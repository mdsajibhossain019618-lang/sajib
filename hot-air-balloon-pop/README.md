# Hot Air Balloon Pop

Premium undersea coral-gem match game (app #47).
Package: `com.sajib.hot_air_balloon_pop`, version 1.0.0+1.

- Tap a group of 3+ matching coral gems to collect castle bricks;
  bigger groups score much more. Fill the Castle bar before moves
  run out to finish the castle and earn stars/coins.
- Unlimited levels (4 -> 6 gem colours), every board guaranteed a
  playable move (unit-tested), idle hint glow.
- Splash -> home -> how-to -> level select -> game -> win/lose/
  pause popups. Separate Music/Sound toggles; backgrounding stops
  music and SFX.
- Power-ups via rewarded TEST ad: Hint, Shuffle, +5 Moves, Second
  Chance. Fixed reserved banner (no tap block), interstitial every
  10 levels. AdMob Google TEST ads only.
- More Games page: exactly 50 games with real logo + name, remote
  Firestore list with offline bundled fallback, tap opens Play Store.
- Firebase events tagged `app=hot_air_balloon_pop` in the shared
  dashboard collection; FCM token code included. No dashboard in app.
  Shared temporary Firebase config; register own app in Firebase
  Console before release.
- Launch crash safety: MainActivity package matches the manifest;
  game UI opens first, Firebase/AdMob/push/audio init guarded in
  background, so offline/init failure does not crash launch.
