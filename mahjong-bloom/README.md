# Mahjong Bloom

Premium garden mahjong pair-matching game (ivory / jade / rose-gold),
package `com.sajib.mahjong_bloom`, version 1.0.0+1. Game #1 of the
50-game list.

## Play
Tap two identical FREE tiles (nothing on top, left or right side open)
to clear them. Blocked tiles are dimmed. Wrong matches cost a heart
(3 hearts). Combo streaks multiply score. Timer per level, unlimited
levels (more tiles/pairs, more face kinds, tighter clock). Every
board is guaranteed solvable (reverse pair placement).

Power-ups (rewarded TEST ad): Hint, Shuffle, Undo, +30s.
Lose = one rewarded second chance. Banner fixed at the bottom,
interstitial every 10 levels.

## Ads (TEST)
Google official TEST app/unit IDs are in `AndroidManifest.xml` and
`lib/ads.dart`. Test ads never earn money. Replace with the owner's
real AdMob app/unit IDs after AdMob payment + app registration.

## Firebase / dashboard
Events (install, app_open, game_start, game_end, level_up, ad views,
push_token) go to the shared Firestore collection `prism_pop_events`
in project `bangla-golpo-studio`, tagged `app=mahjong_bloom`, with an
offline queue. The one multi-app dashboard reads that collection:
add/filter the `mahjong_bloom` app tag there to see this game.
FCM token is stored via the same event + `prism_pop_users` doc.

PENDING (needs Firebase Console): register Android app
`com.sajib.mahjong_bloom` in project `bangla-golpo-studio`, download
its `google-services.json` into `android/app/`, re-add the
`com.google.gms.google-services` Gradle plugin (removed until then
because the Prism Pop file's package mismatches), and replace
`assets/firebase_config.json` with the new app's config. Until then
the bundled config is the shared project config so dashboard events
flow; it is NOT this app's own registration, and FCM delivery needs
the real registration. `firebase_config.json` / `google-services.json`
are never committed to GitHub.

## More Games
50 research-list app boxes, glossy logo + name, tap opens
`https://play.google.com/store/apps/details?id=com.sajib.<slug>`.
Remote Firestore collection `more_games` merges over the bundled
fallback (cached on device).

## Assets / build
`python3 tools/generate_assets.py` regenerates icon/logo PNGs and
synthesized WAV music/SFX (binaries are not in GitHub).
Music and Sound have separate toggles; both pause in background.

```
flutter analyze && flutter test && flutter build apk --release
```
