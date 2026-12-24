# Prism Pop

Colorful block puzzle game (Flutter, Android).

- Home screen -> game -> end screen
- 8x8 board, drag or tap to place, line pop, combo, level
- Bomb / Shuffle / Undo power-ups, Second Chance. Every power-up
  costs one rewarded ad: tapping shows a loading overlay while the
  ad loads/retries (it never fails silently). After the ad, Bomb
  aiming shows a banner; tapping the board blasts exactly 5 cells
  in a plus shape (centre + up/down/left/right, edge taps included).
- Background music and sound effects (assets/audio, generated)
- Game over only when no tray piece fits AND the board is almost full;
  while room remains, an unplayable tray is swapped for fitting pieces.
  Difficulty ramps over 10 levels.
- AdMob test ads: banner, interstitial (every 10 levels), rewarded
  (power-ups, spin wheel, Second Chance).
  Replace the test unit ids in lib/ads.dart and the test app id in
  AndroidManifest.xml with real ids after AdMob payment setup.
- Firebase backend: events (install, app_open, game_start, game_end,
  level_up, ad views) go to Firestore collection `prism_pop_events` in the
  existing Firebase project for the owner dashboard. Offline events queue
  on the phone and retry. Android app com.sajib.prism_pop is registered in
  that project. `android/app/google-services.json` and
  `assets/firebase_config.json` are not in GitHub; download google-services.json
  from the Firebase console and recreate firebase_config.json from it locally
  before building.

Build: flutter build apk --release --target-platform android-arm64
