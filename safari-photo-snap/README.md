# Safari Photo Snap

Premium savanna photo-hunt puzzle (app #39).
Package: `com.sajib.safari_photo_snap`, version 1.0.0+1.

- A photo list card shows which animals to snap and how many of
  each. Tap an animal in the viewfinder grid to snap it; wrong
  animals waste film. Collect every target before the film runs
  out to win stars and coins.
- Unlimited levels: grid grows 4x5 -> 6x7, target kinds 1 -> 4,
  film gets tighter every 60-level cycle. Generation places exact
  target counts, so every level is winnable (unit-tested 1-240).
- Splash -> home -> how-to -> level map (stars + locks) -> game ->
  win/lose/pause popups, idle hint glow after 6s.
- Power-ups via rewarded TEST ad: Hint, +3 Film, Second Chance
  (+5 film). Fixed reserved banner (no tap block), interstitial
  every 10 levels.
- AdMob Google TEST ads only (swap unit ids in `lib/ads.dart` and
  the app id in `AndroidManifest.xml` for real ads).
- Launch crash safety: MainActivity package matches the manifest
  exactly (`com.sajib.safari_photo_snap`); the game UI starts
  first, Firebase/AdMob/push/audio init afterwards, each guarded,
  so the app opens even offline / without Play Services.
- Firebase events tagged `app=safari_photo_snap` go to the shared
  `prism_pop_events` collection with an offline queue; FCM token
  stored for the owner dashboard. No dashboard in app.
- More Games: exactly 50 logo+name boxes, remote Firestore
  `more_games` list merged over the bundled offline fallback, tap
  opens Play Store.
- Separate Music / Sound toggles; background-e gele music ar sfx
  bondho hoy, resume shudhu toggle on thakle.
- Original synthesized marimba savanna music + camera shutter and
  chime sounds in `assets/audio/`.
