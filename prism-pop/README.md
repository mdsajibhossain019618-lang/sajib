# Prism Pop

Colorful block puzzle game (Flutter, Android).

- v1.0.7: home Medal/Coins/Settings, daily victories+reward, bottom other-games strip, logo gloss fix, no dashboard button in app.
- v1.0.6: premium home (big glossy PRISM POP logo) -> Adventure
  (level journey: pop the target lines to finish the level, progress
  saved, +50 points bonus) or Classic (original endless) -> end
  screen. Same board and rules in both modes.
- More Games button opens its own page: scrollable grid + search of
  glossy squircle app-icon boxes (gradient, gloss, shadow, bold
  symbol) for Snake Escape + all 50 research-list games (Mahjong
  Bloom .. Firework Finale); tapping a box opens its Play Store
  listing (com.sajib.<slug_underscore>) via url_launcher, toast
  fallback. The list is remote-driven: Firestore collection
  `more_games` (name, packageId, iconEmoji, color, order, enabled)
  is fetched on page open and merged over the bundled 51 (new game
  from the dashboard appears with no app update; enabled:false
  hides one), last list cached on the phone, bundled fallback
  offline/empty. Dashboard add-game UI + Firestore rules allowing
  public read of more_games are still needed on that side.
- Leaving the app (paused/inactive/hidden/detached) pauses music
  and SFX; returning resumes music only if the toggle is on.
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
- Push notifications (FCM, lib/push.dart): permission request, FCM
  token stored as a `push_token` event in prism_pop_events and in a
  prism_pop_users doc (device id, app tag, best/last score, level,
  mode) for dashboard targeting; foreground pushes toast in-app,
  background pushes are shown by Android. Sending is NOT in the app:
  the dashboard needs a trusted backend (Cloud Function / server
  with FCM credentials) plus Firestore rules allowing
  prism_pop_users create/update for the user docs.
- Firebase backend: events (install, app_open, game_start, game_end,
  level_up, ad views) go to Firestore collection `prism_pop_events` in the
  existing Firebase project for the owner dashboard. Offline events queue
  on the phone and retry. Android app com.sajib.prism_pop is registered in
  that project. `android/app/google-services.json` and
  `assets/firebase_config.json` are not in GitHub; download google-services.json
  from the Firebase console and recreate firebase_config.json from it locally
  before building.

Build: flutter build apk --release --target-platform android-arm64
